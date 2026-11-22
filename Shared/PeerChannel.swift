import Foundation
import Network

/// On the authenticated stream, each packet has a one-byte type and a four-byte
/// big-endian body length. Video stays binary; only small controls use JSON.
@MainActor
final class PeerChannel {
    private enum Kind: UInt8 { case control = 1, video, acknowledgement }
    var onReady: (() -> Void)?
    var onWaiting: ((String) -> Void)?
    var onControl: ((ControlMessage) -> Void)?
    var onFrame: ((UInt32, Data) -> Void)?
    var onAcknowledgement: ((UInt32) -> Void)?
    var onClose: ((String?) -> Void)?

    private let connection: NWConnection
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var timer: DispatchSourceTimer?
    private var lastRead = ProcessInfo.processInfo.systemUptime
    private var pendingWrites = 0
    private var ready = false
    private var closed = false
    private static let maxVideoBytes = 8 * 1024 * 1024

    init(_ connection: NWConnection) { self.connection = connection }

    func start() {
        let watchdog = DispatchSource.makeTimerSource(queue: .main)
        watchdog.schedule(deadline: .now() + 4, repeating: 4)
        watchdog.setEventHandler { [weak self] in
            guard let self else { return }
            if ProcessInfo.processInfo.systemUptime - self.lastRead > (self.ready ? 16 : 32) {
                self.close("The connection timed out.")
            } else if self.ready { self.send(.ping) }
        }
        timer = watchdog
        watchdog.resume()
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self, !self.closed else { return }
                switch state {
                case .ready:
                    self.ready = true
                    self.lastRead = ProcessInfo.processInfo.systemUptime
                    self.onReady?()
                    self.receiveHeader()
                case .waiting(let error):
                    // iOS can hold a first connection here until Local Network consent.
                    // Authentication and refused sockets need an immediate visible failure.
                    switch error {
                    case .posix(.ENETDOWN), .posix(.ENETUNREACH), .posix(.EHOSTUNREACH):
                        self.onWaiting?(error.localizedDescription)
                    default:
                        self.close(error.localizedDescription)
                    }
                case .failed(let error):
                    self.close(error.localizedDescription)
                case .cancelled: self.close(nil)
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    func close(_ reason: String? = nil) {
        guard !closed else { return }
        closed = true
        timer?.cancel()
        timer = nil
        connection.stateUpdateHandler = nil
        connection.cancel()
        onClose?(reason)
    }

    func send(_ control: ControlMessage) {
        guard let data = try? encoder.encode(control), data.count <= 65_536 else { return }
        send(.control, payload: data)
    }

    func sendFrame(_ data: Data, sequence: UInt32) {
        guard data.count + 4 <= Self.maxVideoBytes else {
            close("The encoded frame exceeded the stream limit.")
            return
        }
        var payload = Self.bytes(sequence)
        payload.append(data)
        send(.video, payload: payload)
    }

    func acknowledge(_ sequence: UInt32) {
        send(.acknowledgement, payload: Self.bytes(sequence))
    }

    private static func bytes(_ number: UInt32) -> Data {
        var big = number.bigEndian
        return withUnsafeBytes(of: &big) { Data($0) }
    }

    private static func integer(_ bytes: Data.SubSequence) -> UInt32 {
        bytes.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }

    private func send(_ kind: Kind, payload: Data) {
        guard ready, !closed else { return }
        guard pendingWrites < 256 else {
            close("Network too slow. Reconnect to resume.")
            return
        }
        var packet = Data([kind.rawValue])
        packet.append(Self.bytes(UInt32(payload.count)))
        packet.append(payload)
        pendingWrites += 1
        connection.send(content: packet, completion: .contentProcessed { [weak self] error in
            MainActor.assumeIsolated {
                guard let self, !self.closed else { return }
                self.pendingWrites -= 1
                if let error { self.close(error.localizedDescription) }
            }
        })
    }

    private func read(_ count: Int, then consume: @escaping (Data) -> Void) {
        connection.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self] data, _, ended, error in
            MainActor.assumeIsolated {
                guard let self, !self.closed else { return }
                guard let data, data.count == count else {
                    self.close(error?.localizedDescription ?? "The other device disconnected.")
                    return
                }
                self.lastRead = ProcessInfo.processInfo.systemUptime
                consume(data)
                if ended || error != nil { self.close(error?.localizedDescription) }
            }
        }
    }

    private func receiveHeader() {
        guard !closed else { return }
        read(5) { [weak self] header in
            guard let self, let tag = header.first, let kind = Kind(rawValue: tag) else {
                self?.close("Unknown packet type.")
                return
            }
            let count = Int(Self.integer(header.dropFirst()))
            let valid: Bool
            switch kind {
            case .video: valid = self.onFrame != nil && (5...Self.maxVideoBytes).contains(count)
            case .acknowledgement: valid = self.onAcknowledgement != nil && count == 4
            case .control: valid = (1...65_536).contains(count)
            }
            guard valid else { self.close("Invalid packet for this session."); return }
            self.read(count) { [weak self] body in
                guard let self else { return }
                switch kind {
                case .video: self.onFrame?(Self.integer(body.prefix(4)), Data(body.dropFirst(4)))
                case .acknowledgement: self.onAcknowledgement?(Self.integer(body))
                case .control:
                    guard let msg = try? self.decoder.decode(ControlMessage.self, from: body) else {
                        self.close("Incompatible protocol message.")
                        return
                    }
                    if msg == .ping { self.send(.pong) }
                    else if msg != .pong { self.onControl?(msg) }
                }
                self.receiveHeader()
            }
        }
    }
}
