import Foundation
import Network

/// Runs the app's actual transport and codecs on loopback. Synthetic controls
/// end at the host's message callback, so this never controls the test Mac.
@main
@MainActor
struct SessionCheck {
    static func main() async throws {
        let frames = try SyntheticVideo.packets(count: 7, keyframes: [0, 6])
        guard frames.count == 7 else { throw DesktopVideoError("Incomplete video fixture.") }
        let key = try DuoNetwork.newKey()
        let parameters = DuoNetwork.parameters(key: key)
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        let host = HostTransport()
        var hostMessages: [ControlMessage] = []
        var pressure: [Bool] = []
        var requests = 0
        var disconnections = 0
        host.onMessage = { message in
            hostMessages.append(message)
            switch message {
            case .hello: host.send(.welcome(mac: "Loopback"))
            case .setViewing(false): host.send(.streamPaused)
            default: break
            }
        }
        host.onVideoBackpressure = { pressure.append($0) }
        host.onNeedsKeyframe = { requests += 1 }
        host.onDisconnect = { disconnections += 1 }
        try host.start(key: key, listenerOverride: listener)
        defer { host.stop() }
        try await wait("listener readiness") { if case .ready = listener.state { true } else { false } }
        guard let port = listener.port else { throw DesktopVideoError("Missing loopback port.") }
        func peer(_ secret: Data) -> PeerChannel {
            PeerChannel(NWConnection(host: "127.0.0.1", port: port, using: DuoNetwork.parameters(key: secret)))
        }

        let bad = peer(try DuoNetwork.newKey())
        var badAuthenticated = false
        var badClosed = false
        bad.onReady = { badAuthenticated = true; bad.send(.hello(device: "Wrong key")) }
        bad.onClose = { _ in badClosed = true }
        bad.start()
        try await wait("wrong key rejection") { badClosed }
        guard !badAuthenticated, hostMessages.isEmpty else { throw DesktopVideoError("Wrong key reached the host.") }

        var controls: [ControlMessage] = []
        var received: [(sequence: UInt32, payload: Data)] = []
        let client = peer(key)
        client.onReady = { client.send(.hello(device: "Test Duo")) }
        client.onControl = { controls.append($0) }
        client.onFrame = { received.append(($0, $1)) }
        client.start()
        defer { client.close() }
        try await wait("Mac welcome") { controls == [.welcome(mac: "Loopback")] }
        let actions: [ControlMessage] = [
            .setViewing(true), .input(.dragBegin), .input(.move(dx: 4, dy: 6)),
            .input(.dragEnd), .input(.key(code: 0, modifiers: .command)), .input(.releaseAll)
        ]
        actions.forEach(client.send)
        try await wait("ordered input including release") { hostMessages == [.hello(device: "Test Duo")] + actions }

        // Hold the four ACKs to force the production sender to discard a delta;
        // it must ask for a sync frame and suppress subsequent dependent frames.
        for frame in frames.prefix(5) { host.sendFrame(frame) }
        try await wait("four frame limit") { received.count == 4 }
        guard pressure == [true], received.map(\.payload) == Array(frames.prefix(4)) else {
            throw DesktopVideoError("Frame contents or window limit mismatch.")
        }
        let viewer = SyntheticVideoVerifier()
        for frame in received {
            try viewer.verify(frame.payload)
            client.acknowledge(frame.sequence)
        }
        try await wait("backpressure recovery keyframe request") { pressure == [true, false] && requests > 0 }
        host.sendFrame(frames[5])
        host.sendFrame(frames[6])
        try await wait("fresh IDR") { received.count == 5 }
        guard received[4].payload == frames[6] else { throw DesktopVideoError("Forwarded a broken dependent frame.") }
        try SyntheticVideoVerifier().verify(received[4].payload)
        client.acknowledge(received[4].sequence)

        client.send(.setViewing(false))
        try await wait("pause acknowledgement") { controls.last == .streamPaused }
        client.send(.setViewing(true))
        let requestsBeforeResume = requests
        client.send(.requestKeyframe)
        try await wait("view resume") { hostMessages.last == .setViewing(true) && requests > requestsBeforeResume }
        host.sendFrame(frames[0])
        try await wait("resume frame") { received.count == 6 }
        try SyntheticVideoVerifier().verify(received[5].payload)
        client.acknowledge(received[5].sequence)
        client.close()
        try await wait("disconnect cleanup") { disconnections == 1 }

        let replacement = peer(key)
        var restored = false
        var fresh: Data?
        replacement.onReady = { replacement.send(.hello(device: "Reconnected Duo")) }
        replacement.onControl = { restored = $0 == .welcome(mac: "Loopback") }
        replacement.onFrame = { sequence, data in fresh = data; replacement.acknowledge(sequence) }
        replacement.start()
        defer { replacement.close() }
        try await wait("second authenticated session") { restored }
        host.sendFrame(frames[1])
        host.sendFrame(frames[0])
        try await wait("new connection starts with a keyframe") { fresh != nil }
        guard let fresh, H264Packet.isKeyframe(fresh) else { throw DesktopVideoError("New session started on a delta.") }
        try SyntheticVideoVerifier().verify(fresh)
        print("Loopback session passed: wrong-key rejection, handshake, ordered controls, decoded video, ACK backpressure, pause/resume, reconnect.")
    }

    private static func wait(_ step: String, until ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !ready() {
            guard ContinuousClock.now < deadline else { throw DesktopVideoError("Timed out at \(step).") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
