import CoreVideo
import Foundation
import Network

/// Runs the app's actual transport and codecs on loopback. Synthetic controls
/// end at the host's message callback, so this never controls the test Mac.
@main
@MainActor
struct SessionCheck {
    static func main() async throws {
        try checkWakeCompatibility()
        try await checkUnlockPipes()
        try checkDisplayAvailability()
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
        let welcome = ControlMessage.welcome(mac: "Loopback", directTouch: true, wakeDisplay: true, navigation: true)
        host.onMessage = { message in
            hostMessages.append(message)
            switch message {
            case .hello: host.send(welcome)
            case .wakeDisplay:
                // Stand in for power management. The real TLS channel carries both replies.
                host.send(.wakeStatus(state: .waking))
                host.send(.wakeStatus(state: .ready))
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
        bad.onReady = {
            badAuthenticated = true
            bad.send(.hello(device: "Wrong key"))
            bad.send(.wakeDisplay)
        }
        bad.onClose = { _ in badClosed = true }
        bad.start()
        try await wait("wrong key rejection") { badClosed }
        guard !badAuthenticated, hostMessages.isEmpty else { throw DesktopVideoError("Wrong key reached the host.") }

        let unintroduced = peer(key)
        var prematureWakeClosed = false
        unintroduced.onReady = { unintroduced.send(.wakeDisplay) }
        unintroduced.onClose = { _ in prematureWakeClosed = true }
        unintroduced.start()
        try await wait("wake before hello rejected") { prematureWakeClosed }
        guard hostMessages.isEmpty else { throw DesktopVideoError("Host received wake before hello.") }

        var controls: [ControlMessage] = []
        var received: [(sequence: UInt32, payload: Data)] = []
        let client = peer(key)
        client.onReady = { client.send(.hello(device: "Test Duo")) }
        client.onControl = { controls.append($0) }
        client.onFrame = { received.append(($0, $1)) }
        client.start()
        defer { client.close() }
        try await wait("Mac welcome with wake and navigation support") { controls == [welcome] }
        let actions: [ControlMessage] = [
            .wakeDisplay, .setViewing(true), .input(.dragBegin), .input(.move(dx: 4, dy: 6)),
            .input(.dragEnd), .input(.key(code: 0, modifiers: .command)),
            .input(.desktop(.click(count: 1), at: DesktopPoint(x: 0.3, y: 0.7))),
            .input(.desktop(.dragBegin, at: DesktopPoint(x: 0.3, y: 0.7))),
            .input(.desktop(.dragMove, at: DesktopPoint(x: 0.6, y: 0.2))),
            .input(.desktop(.dragEnd, at: DesktopPoint(x: 0.6, y: 0.2))), .input(.releaseAll)
        ] + MacNavigation.allCases.map { .input(.navigation($0)) }
        actions.forEach(client.send)
        try await wait("ordered input including release") { hostMessages == [.hello(device: "Test Duo")] + actions }
        try await wait("paired wake replies in order") {
            controls == [welcome, .wakeStatus(state: .waking), .wakeStatus(state: .ready)]
        }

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
        var restoredControls: [ControlMessage] = []
        var fresh: Data?
        replacement.onReady = { replacement.send(.hello(device: "Reconnected Duo")) }
        replacement.onControl = { restoredControls.append($0) }
        replacement.onFrame = { sequence, data in fresh = data; replacement.acknowledge(sequence) }
        replacement.start()
        defer { replacement.close() }
        try await wait("second authenticated session") { restoredControls == [welcome] }
        replacement.send(.setViewing(true))
        try await wait("new capture") { capture != nil }
        offer(red)
        try await wait("new connection starts with a keyframe") { fresh != nil }
        guard let fresh, H264Packet.isKeyframe(fresh) else { throw DesktopVideoError("New session started on a delta.") }
        try SyntheticVideoVerifier().verify(fresh)
        // Old clients only request viewing. They must be able to finish an entire
        // request/response cycle using the controls they already recognize.
        replacement.send(.setViewing(false))
        try await wait("legacy viewer pauses without wake messages") { restoredControls.last == .streamPaused }
        guard restoredControls == [welcome, .streamPaused] else { throw DesktopVideoError("Unexpected control for a legacy viewer.") }
        print("Loopback session passed: pairing, wake negotiation and replies, ordered input, video backpressure, pause/resume, reconnect.")
    }

    /// Mirrors the pre-wake wire format. Its strict enum decoder explains why
    /// wake status can only be sent after a client has opted in with a request.
    private enum LegacyMessage: Codable, Equatable {
        case welcome(mac: String, directTouch: Bool?)
        case notice(String?)
        case streamPaused
    }

    private static func checkWakeCompatibility() throws {
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        let oldWelcome = try encoder.encode(LegacyMessage.welcome(mac: "Old Mac", directTouch: true))
        guard try decoder.decode(ControlMessage.self, from: oldWelcome) == .welcome(mac: "Old Mac", directTouch: true) else {
            throw DesktopVideoError("A legacy welcome incorrectly advertised display wake.")
        }
        let firstWelcome = Data(#"{"welcome":{"mac":"First Mac"}}"#.utf8)
        guard try decoder.decode(ControlMessage.self, from: firstWelcome) == .welcome(mac: "First Mac") else {
            throw DesktopVideoError("Original welcome is no longer supported.")
        }
        let wakeOnly = Data(#"{"welcome":{"mac":"Wake Mac","directTouch":true,"wakeDisplay":true}}"#.utf8)
        guard try decoder.decode(ControlMessage.self, from: wakeOnly) == .welcome(mac: "Wake Mac", directTouch: true, wakeDisplay: true) else {
            throw DesktopVideoError("A pre-navigation companion incorrectly advertised navigation.")
        }
        let newWelcome = try encoder.encode(ControlMessage.welcome(mac: "New Mac", directTouch: true, wakeDisplay: true, navigation: true,
                                                                  consoleUnlock: true))
        guard try decoder.decode(LegacyMessage.self, from: newWelcome) == .welcome(mac: "New Mac", directTouch: true) else {
            throw DesktopVideoError("Legacy client cannot read the new welcome.")
        }
        for reason in DesktopNoticeReason.allCases {
            let text = reason.legacyMessage
            let tagged = ControlMessage.notice(text, reason: reason)
            let data = try encoder.encode(tagged)
            let old = try encoder.encode(LegacyMessage.notice(text))
            guard try decoder.decode(ControlMessage.self, from: data) == tagged,
                  try decoder.decode(LegacyMessage.self, from: data) == .notice(text),
                  try decoder.decode(ControlMessage.self, from: old) == .notice(text),
                  DesktopNoticeReason(legacyMessage: text) == reason else {
                throw DesktopVideoError("Desktop notice compatibility failed for \(reason).")
            }
        }
        let clear = try encoder.encode(ControlMessage.notice(nil))
        guard try decoder.decode(LegacyMessage.self, from: clear) == .notice(nil),
              DesktopNoticeReason(legacyMessage: "Allow Screen Recording.") == nil else {
            throw DesktopVideoError("Clearing a notice or reporting a permission issue changed the display state.")
        }
        let unknown = Data(#"{"futureControl":{}}"#.utf8)
        do {
            _ = try decoder.decode(ControlMessage.self, from: unknown)
            throw DesktopVideoError("An unknown control decoded as a current command.")
        } catch is DecodingError {}
        for state in [RemoteWakeState.waking, .ready, .locked, .unavailable] {
            let message = ControlMessage.wakeStatus(state: state)
            let data = try encoder.encode(message)
            guard try decoder.decode(ControlMessage.self, from: data) == message else {
                throw DesktopVideoError("Wake status did not round trip.")
            }
            do {
                _ = try decoder.decode(LegacyMessage.self, from: data)
                throw DesktopVideoError("Legacy decoder unexpectedly accepted an unnegotiated control.")
            } catch is DecodingError {}
        }
    }

    private static func checkDisplayAvailability() throws {
        var mac = DesktopAvailability(onConsole: true, hasDisplay: true)
        guard mac.canListen, mac.canStream, mac.wakeStatus(pending: true) == .ready else {
            throw DesktopVideoError("An active console did not report ready.")
        }
        mac.displaySleeping = true
        guard mac.displayNotice == .displayAsleep, mac.canListen, !mac.canStream, mac.wakeStatus(pending: true) == .waking,
              mac.wakeStatus(pending: false) == .unavailable else {
            throw DesktopVideoError("Sleeping display lost wake connectivity or allowed streaming.")
        }
        mac.locked = true
        guard mac.displayNotice == .locked, mac.canListen, !mac.canStream, mac.wakeStatus(pending: true) == .locked else {
            throw DesktopVideoError("Waking a locked display did not require local unlock.")
        }
        mac.displaySleeping = false
        guard !mac.canStream, mac.wakeStatus(pending: false) == .locked else {
            throw DesktopVideoError("Screen wake alone unlocked streaming.")
        }
        mac.systemSleeping = true
        guard !mac.canListen, !mac.canStream, mac.wakeStatus(pending: true) == .unavailable else {
            throw DesktopVideoError("System sleep left wake control or capture available.")
        }
        mac = DesktopAvailability(onConsole: false, hasDisplay: true)
        guard !mac.canListen, !mac.canStream, mac.wakeStatus(pending: true) == .unavailable else {
            throw DesktopVideoError("An inactive console accepted remote access.")
        }
        mac = DesktopAvailability(onConsole: true, hasDisplay: false)
        guard mac.displayNotice == .noDisplay, mac.canListen, !mac.canStream, mac.wakeStatus(pending: true) == .unavailable else {
            throw DesktopVideoError("A missing display was reported ready.")
        }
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

    static func wait(_ step: String, until ready: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while !ready() {
            guard ContinuousClock.now < deadline else { throw DesktopVideoError("Timed out at \(step).") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}
