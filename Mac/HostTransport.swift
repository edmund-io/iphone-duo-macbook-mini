import Foundation
import Network

@MainActor
final class HostTransport {
    var onMessage: ((ControlMessage) -> Void)?
    var onDisconnect: (() -> Void)?
    var onError: ((String) -> Void)?
    var onNeedsKeyframe: (() -> Void)?
    var onVideoBackpressure: ((Bool) -> Void)?

    private var listener: NWListener?
    private var peer: PeerChannel?
    private var candidates: [ObjectIdentifier: PeerChannel] = [:]
    private var nextSequence: UInt32 = 0
    private var inFlight = Set<UInt32>()
    private var needsIDR = true
    private var blocked = false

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
            } else {
                switch message {
                case .input, .setViewing: break
                case .requestKeyframe:
                    self.needsIDR = true
                    self.onNeedsKeyframe?()
                    return
                default: channel.close("Unexpected control."); return
                }
            }
            self.onMessage?(message)
        }
        channel.onAcknowledgement = { [weak self, weak channel] sequence in
            guard let self, self.peer === channel, self.inFlight.remove(sequence) != nil else { return }
            self.updateBackpressure()
        }
        channel.onClose = { [weak self, weak channel] _ in
            guard let self else { return }
            self.candidates.removeValue(forKey: id)
            if self.peer === channel {
                self.peer = nil
                self.inFlight.removeAll()
                self.needsIDR = true
                self.updateBackpressure()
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

    func sendFrame(_ data: Data) {
        guard let peer else { return }
        guard !blocked else { needsIDR = true; return }
        guard !needsIDR || H264Packet.isKeyframe(data) else { onNeedsKeyframe?(); return }
        needsIDR = false
        nextSequence &+= 1
        inFlight.insert(nextSequence)
        peer.sendFrame(data, sequence: nextSequence)
        updateBackpressure()
    }

    private func updateBackpressure() {
        let newValue = inFlight.count >= 4
        guard newValue != blocked else { return }
        blocked = newValue
        onVideoBackpressure?(blocked)
        if !blocked && needsIDR { onNeedsKeyframe?() }
    }
}
