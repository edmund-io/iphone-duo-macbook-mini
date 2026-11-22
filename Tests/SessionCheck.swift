import CoreVideo
import Foundation
import Network

/// Runs the app's actual transport and codecs on loopback. Synthetic controls
/// end at the host's message callback, so this never controls the test Mac.
@main
@MainActor
struct SessionCheck {
    static func main() async throws {
        try checkFrameReservations()
        try await checkDroppedFrameWakeup()
        let red = try SyntheticVideo.colorFrame()
        let blue = try SyntheticVideo.colorFrame(blue: true)
        let key = try DuoNetwork.newKey()
        let parameters = DuoNetwork.parameters(key: key)
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        let host = HostTransport()
        var hostMessages: [ControlMessage] = []
        var capture: DesktopStreamOutput?
        var stream: UInt64?
        var captureError: Error?
        func stopCapture() {
            if let stream { host.video.endStream(stream) }
            stream = nil
            capture?.invalidate()
            capture = nil
        }
        func startCapture() throws {
            stopCapture()
            let id = host.video.beginStream()
            stream = id
            capture = try DesktopStreamOutput(width: SyntheticVideo.width, height: SyntheticVideo.height,
                                              window: host.video, streamID: id) { result in
                DispatchQueue.main.async {
                    switch result {
                    case let .success((frame, data)): host.sendEncoded(data, reserved: frame)
                    case .failure(let error): captureError = error
                    }
                }
            }
        }
        func offer(_ raw: CVPixelBuffer) {
            if let capture { capture.queue.sync { capture.offer(raw) } }
        }
        var disconnections = 0
        host.onMessage = { message in
            hostMessages.append(message)
            switch message {
            case .hello: host.send(.welcome(mac: "Loopback"))
            case .setViewing(false): stopCapture(); host.send(.streamPaused)
            case .setViewing(true): do { try startCapture() } catch { captureError = error }
            default: break
            }
        }
        host.onVideoOpportunity = { capture?.submitLatestIfPossible() }
        host.onDisconnect = { disconnections += 1; stopCapture() }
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
            .input(.dragEnd), .input(.key(code: 0, modifiers: .command)),
            .input(.desktop(.click(count: 1), at: DesktopPoint(x: 0.3, y: 0.7))),
            .input(.desktop(.dragBegin, at: DesktopPoint(x: 0.3, y: 0.7))),
            .input(.desktop(.dragMove, at: DesktopPoint(x: 0.6, y: 0.2))),
            .input(.desktop(.dragEnd, at: DesktopPoint(x: 0.6, y: 0.2))), .input(.releaseAll)
        ]
        actions.forEach(client.send)
        try await wait("ordered input including release") { hostMessages == [.hello(device: "Test Duo")] + actions }

        // The real capture stage encodes only four units until the phone grants
        // credit. Of the 100 raw replacements while full, only the last (blue) survives.
        let viewer = SyntheticVideoVerifier()
        for i in 1...4 {
            offer(red)
            try await wait("four occupied slots") { received.count == i || captureError != nil }
            if let captureError { throw captureError }
            try viewer.verify(received[i - 1].payload)
        }
        for _ in 0..<99 { offer(red) }
        offer(blue)
        client.acknowledge(received[0].sequence)
        try await wait("newest raw desktop after ACK") { received.count == 5 }
        try viewer.verify(received[4].payload, blue: true)
        for frame in received.dropFirst() { client.acknowledge(frame.sequence) }

        // A phone decoder reset must work even when no new screen update arrives.
        client.send(.requestKeyframe)
        try await wait("static screen refresh") { received.count == 6 }
        guard H264Packet.isKeyframe(received[5].payload) else { throw DesktopVideoError("Missing recovery IDR.") }
        try SyntheticVideoVerifier().verify(received[5].payload, blue: true)
        client.acknowledge(received[5].sequence)

        client.send(.setViewing(false))
        try await wait("pause acknowledgement") { controls.last == .streamPaused }
        client.send(.setViewing(true))
        try await wait("view resume") { capture != nil }
        offer(red)
        try await wait("resume frame") { received.count == 7 }
        try SyntheticVideoVerifier().verify(received[6].payload)
        client.acknowledge(received[6].sequence)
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
        replacement.send(.setViewing(true))
        try await wait("new capture") { capture != nil }
        offer(red)
        try await wait("new connection starts with a keyframe") { fresh != nil }
        guard let fresh, H264Packet.isKeyframe(fresh) else { throw DesktopVideoError("New session started on a delta.") }
        try SyntheticVideoVerifier().verify(fresh)
        print("Loopback session passed: wrong-key rejection, handshake, ordered controls, decoded video, ACK backpressure, pause/resume, reconnect.")
    }

    private static func checkDroppedFrameWakeup() async throws {
        let host = HostTransport()
        let stream = host.video.beginStream()
        guard let first = host.video.reserve(stream: stream, newPixels: true) else {
            throw DesktopVideoError("Missing initial reservation.")
        }
        var replacement: VideoFrameWindow.Reservation?
        host.onVideoOpportunity = {
            replacement = host.video.reserve(stream: stream, newPixels: false)
        }
        host.sendEncoded(nil, reserved: first)
        try await wait("dropped initial image retried without another capture or ACK") { replacement != nil }
        guard replacement?.forceKeyframe == true else { throw DesktopVideoError("A dropped IDR resumed on a delta.") }
        host.video.endStream(stream)
    }

    private static func checkFrameReservations() throws {
        let window = VideoFrameWindow()
        var stream = window.beginStream()
        let idr = Data([1]), delta = Data([0])
        func reserve(_ newPixels: Bool = true) throws -> VideoFrameWindow.Reservation {
            guard let frame = window.reserve(stream: stream, newPixels: newPixels) else {
                throw DesktopVideoError("No expected encoder credit.")
            }
            return frame
        }
        let first = try reserve(false)
        guard first.forceKeyframe, window.reserve(stream: stream, newPixels: true) == nil,
              !window.finish(first, packet: nil) else { throw DesktopVideoError("Dropped initial IDR did not release its slot.") }
        let initial = try reserve(false)
        guard initial.forceKeyframe, window.finish(initial, packet: idr) else { throw DesktopVideoError("Initial sync failed.") }
        let pending = try (0..<3).map { _ in try reserve() }
        guard pending.allSatisfy({ !$0.forceKeyframe }), window.reserve(stream: stream, newPixels: true) == nil,
              window.requestKeyframe(), !window.requestKeyframe() else { throw DesktopVideoError("Admission or recovery count failed.") }
        for frame in pending {
            guard !window.finish(frame, packet: delta) else { throw DesktopVideoError("Sent an obsolete reference chain.") }
        }
        let recovery = try reserve(false)
        guard recovery.forceKeyframe, !window.requestKeyframe(),
              window.reserve(stream: stream, newPixels: true) == nil,
              window.finish(recovery, packet: idr) else { throw DesktopVideoError("A recovery encoded multiple IDRs.") }
        let stale = try reserve()
        let previous = stream
        window.endStream(previous)
        stream = window.beginStream()
        guard window.reserve(stream: previous, newPixels: true) == nil, !window.finish(stale, packet: delta),
              window.acknowledge(initial.sequence), !window.acknowledge(initial.sequence) else {
            throw DesktopVideoError("Stale output or duplicate ACK consumed credit.")
        }
        let resumed = try reserve(false)
        guard window.finish(resumed, packet: idr), window.acknowledge(recovery.sequence),
              window.reserve(stream: stream, newPixels: false) == nil else { throw DesktopVideoError("Stream restart credit leaked.") }
    }

    private static func wait(_ step: String, until ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !ready() {
            guard ContinuousClock.now < deadline else { throw DesktopVideoError("Timed out at \(step).") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
