import Foundation
import Network

/// A slot starts at encoder submission and ends at the matching phone ACK.
/// The capture queue and the main-actor connection share this small ledger.
final class VideoFrameWindow: @unchecked Sendable {
    static let capacity = 4

    struct Reservation: Equatable {
        let sequence: UInt32
        let forceKeyframe: Bool
    }

    private let lock = NSLock()
    private var generation: UInt64 = 0
    private var active = false
    private var next: UInt32 = 0
    private var encoding = Set<UInt32>()
    private var unacknowledged = Set<UInt32>()
    private var needsKeyframe = true
    private var keyframeBeingEncoded: UInt32?

    func beginStream() -> UInt64 {
        lock.withLock {
            generation &+= 1
            active = true
            encoding.removeAll()
            needsKeyframe = true
            keyframeBeingEncoded = nil
            // Sent data still occupies this connection even if the display was paused.
            return generation
        }
    }

    func endStream(_ stream: UInt64) {
        lock.withLock {
            guard generation == stream else { return }
            active = false
            encoding.removeAll()
            keyframeBeingEncoded = nil
        }
    }

    func disconnect() {
        lock.withLock {
            active = false
            encoding.removeAll()
            unacknowledged.removeAll()
            keyframeBeingEncoded = nil
        }
    }

    /// When only the network is congested the last encoded frame remains a
    /// valid reference. Skip raw images here and continue with a delta on ACK.
    func reserve(stream: UInt64, newPixels: Bool) -> Reservation? {
        lock.withLock {
            guard active, generation == stream, newPixels || needsKeyframe,
                  keyframeBeingEncoded == nil,
                  encoding.count + unacknowledged.count < Self.capacity else { return nil }
            next &+= 1
            encoding.insert(next)
            if needsKeyframe { keyframeBeingEncoded = next }
            return Reservation(sequence: next, forceKeyframe: needsKeyframe)
        }
    }

    func requestKeyframe() -> Bool {
        lock.withLock {
            guard active, !needsKeyframe else { return false }
            needsKeyframe = true
            return true
        }
    }

    /// Deltas submitted before a genuine resync request are retired without
    /// scheduling additional keyframes. A dropped VT frame never consumes a network slot.
    func finish(_ frame: Reservation, packet: Data?) -> Bool {
        lock.withLock {
            guard encoding.remove(frame.sequence) != nil else { return false }
            if keyframeBeingEncoded == frame.sequence { keyframeBeingEncoded = nil }
            guard let packet, !needsKeyframe || (frame.forceKeyframe && H264Packet.isKeyframe(packet)) else { return false }
            if H264Packet.isKeyframe(packet) { needsKeyframe = false }
            unacknowledged.insert(frame.sequence)
            return true
        }
    }

    func acknowledge(_ sequence: UInt32) -> Bool {
        lock.withLock { unacknowledged.remove(sequence) != nil }
    }
}

@MainActor
final class HostTransport {
    var onMessage: ((ControlMessage) -> Void)?
    var onDisconnect: (() -> Void)?
    var onError: ((String) -> Void)?
    var onUnlockRequest: ((UnlockPipe) -> Void)?
    let video = VideoFrameWindow()
    var onVideoOpportunity: (() -> Void)?

    private var listener: NWListener?
    private var peer: PeerChannel?
    private var candidates: [ObjectIdentifier: PeerChannel] = [:]
    func start(key: Data, listenerOverride: NWListener? = nil) throws {
        guard listener == nil else { return }
        let newListener = try listenerOverride ?? NWListener(using: DuoNetwork.parameters(key: key), on: DuoNetwork.port)
        listener = newListener
        if listenerOverride == nil {
            newListener.service = NWListener.Service(name: Host.current().localizedName ?? "MacBook", type: DuoNetwork.serviceType)
        }
        newListener.stateUpdateHandler = { [weak self, weak newListener] state in
            MainActor.assumeIsolated {
                guard let self, let newListener, self.listener === newListener else { return }
                if case .failed(let error) = state {
                    self.stop()
                    self.onError?(error.localizedDescription)
                }
            }
        }
        newListener.newConnectionHandler = { [weak self, weak newListener] connection in
            MainActor.assumeIsolated {
                guard let self, let newListener, self.listener === newListener,
                      self.peer == nil, self.candidates.count < 4 else { connection.cancel(); return }
                self.accept(connection)
            }
        }
        newListener.start(queue: .main)
    }

    private func accept(_ connection: NWConnection) {
        let channel = PeerChannel(connection)
        let id = ObjectIdentifier(channel)
        candidates[id] = channel
        channel.onControl = { [weak self, weak channel] message in
            guard let self, let channel else { return }
            if self.peer !== channel {
                guard self.peer == nil, case let .hello(device) = message,
                      !device.isEmpty, device.utf8.count <= 256 else { channel.close(); return }
                self.candidates.removeValue(forKey: id)
                self.peer = channel
                channel.onUnlockRequest = self.onUnlockRequest
            } else {
                switch message {
                case .input, .setViewing, .wakeDisplay: break
                case .requestKeyframe:
                    if self.video.requestKeyframe() { self.onVideoOpportunity?() }
                    return
                default: channel.close("Unexpected control."); return
                }
            }
            self.onMessage?(message)
        }
        channel.onAcknowledgement = { [weak self, weak channel] sequence in
            guard let self, self.peer === channel, self.video.acknowledge(sequence) else { return }
            self.onVideoOpportunity?()
        }
        channel.onClose = { [weak self, weak channel] _ in
            guard let self else { return }
            self.candidates.removeValue(forKey: id)
            if self.peer === channel {
                self.peer = nil
                self.video.disconnect()
                self.onDisconnect?()
            }
        }
        channel.start()
        // An authenticated connection still has to introduce itself before owning the Mac.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self, weak channel] in
            if let channel, self?.candidates[id] === channel { channel.close() }
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        let pending = Array(candidates.values)
        pending.forEach { $0.close() }
        disconnect()
    }

    func disconnect() { peer?.close() }
    func send(_ message: ControlMessage) { peer?.send(message) }

    @discardableResult
    func sendEncoded(_ data: Data?, reserved frame: VideoFrameWindow.Reservation) -> Bool {
        let admitted = video.finish(frame, packet: data)
        if admitted, let data { peer?.sendFrame(data, sequence: frame.sequence) }
        // The first usable IDR opens the gate for deltas. Discarded frames also
        // return their slot; a fresh raw image can now be submitted.
        if data == nil {
            // A hardware drop can be the last update on an idle desktop. Give the
            // encoder one capture interval before retrying from a returned slot.
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(17)) { [weak self] in
                self?.onVideoOpportunity?()
            }
        } else if frame.forceKeyframe || !admitted {
            onVideoOpportunity?()
        }
        return admitted
    }
}
