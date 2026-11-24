import Foundation
import Network

/// On the authenticated stream, each packet has a one-byte type and a four-byte
/// big-endian body length. Video stays binary; only small controls use JSON.
@MainActor
final class PeerChannel {
    private enum Kind: UInt8 { case control = 1, video, acknowledgement, unlockBytes, unlockCredit }
    var onReady: (() -> Void)?
    var onWaiting: ((String) -> Void)?
    var onControl: ((ControlMessage) -> Void)?
    var onFrame: ((UInt32, Data) -> Void)?
    var onAcknowledgement: ((UInt32) -> Void)?
    var onClose: ((String?) -> Void)?
    var onUnlockRequest: ((UnlockPipe) -> Void)?
    private var unlockPipe: UnlockPipe?
    private var nextUnlockID: UInt32 = 0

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
        let pipe = unlockPipe
        unlockPipe = nil
        pipe?.terminate(.disconnected, notify: true)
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

    func openUnlockPipe() async throws -> UnlockPipe {
        guard ready, !closed else { throw UnlockPipeError.disconnected }
        guard unlockPipe == nil else { throw UnlockPipeError.busy }
        nextUnlockID &+= 1
        let pipe = UnlockPipe(id: nextUnlockID, channel: self)
        unlockPipe = pipe
        send(.openUnlock(id: pipe.id))
        let deadline = Task { @MainActor [weak pipe] in
            try await Task.sleep(for: .seconds(12))
            pipe?.close(.timedOut)
        }
        defer { deadline.cancel() }
        do {
            try await pipe.waitForOpen()
            try Task.checkCancellation()
            return pipe
        } catch {
            pipe.close()
            throw error
        }
    }

    func finishUnlockPipe(_ pipe: UnlockPipe, reason: UnlockPipeError) {
        guard unlockPipe === pipe else { return }
        unlockPipe = nil
        send(.unlockClosed(id: pipe.id, reason: reason))
    }

    func sendUnlockBytes(id: UInt32, data: Data) {
        guard unlockPipe?.id == id else { return }
        send(.unlockBytes, payload: Self.bytes(id) + data)
    }

    func grantUnlockCredit(id: UInt32, bytes: Int) {
        guard unlockPipe?.id == id else { return }
        send(.unlockCredit, payload: Self.bytes(id) + Self.bytes(UInt32(bytes)))
    }

    private func handle(_ message: ControlMessage) {
        switch message {
        case .openUnlock(let id):
            guard let onUnlockRequest else { close("Unexpected Screen Sharing request."); return }
            guard unlockPipe == nil else { send(.unlockClosed(id: id, reason: .busy)); return }
            let pipe = UnlockPipe(id: id, channel: self)
            unlockPipe = pipe
            onUnlockRequest(pipe)
        case .unlockOpened(let id):
            if onUnlockRequest == nil, unlockPipe?.id == id { unlockPipe?.opened() }
        case .unlockClosed(let id, let reason):
            if let pipe = unlockPipe, pipe.id == id {
                unlockPipe = nil
                pipe.terminate(reason, notify: true)
            }
        case .ping: send(.pong)
        case .pong: break
        default: onControl?(message)
        }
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
            case .unlockBytes: valid = (5...(UnlockPipe.chunkSize + 4)).contains(count)
            case .unlockCredit: valid = count == 8
            }
            guard valid else { self.close("Invalid packet for this session."); return }
            self.read(count) { [weak self] body in
                guard let self else { return }
                switch kind {
                case .video: self.onFrame?(Self.integer(body.prefix(4)), Data(body.dropFirst(4)))
                case .acknowledgement: self.onAcknowledgement?(Self.integer(body))
                case .unlockBytes, .unlockCredit:
                    // Bytes queued before a cancellation can arrive during the next attempt.
                    if let pipe = self.unlockPipe, pipe.id == Self.integer(body.prefix(4)) {
                        if kind == .unlockBytes { pipe.receive(Data(body.dropFirst(4))) }
                        else { pipe.credit(Int(Self.integer(body.suffix(4)))) }
                    }
                case .control:
                    guard let msg = try? self.decoder.decode(ControlMessage.self, from: body) else {
                        self.close("Incompatible protocol message.")
                        return
                    }
                    self.handle(msg)
                }
                self.receiveHeader()
            }
        }
    }
}
