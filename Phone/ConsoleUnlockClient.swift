import Combine
import Foundation
import Observation
import RFBProtocol
import RFBTransport
import rootshellVNC

/// The companion has already opened the fixed Screen Sharing connection. One
/// library connection gets one pipe, including when a retry races with teardown.
@MainActor
private final class PairedScreenSharingConnection: RFBConnection {
    private let pipe: UnlockPipe
    private var opened = false
    private var closed = false
    private var holding = false
    private var reachedEOF = false
    private var parkedRead: CheckedContinuation<Void, Error>?
    private var onDisconnect: (@Sendable (VNCProtocolError) -> Void)?

    init(pipe: UnlockPipe) {
        self.pipe = pipe
        pipe.onFailure = { [weak self] error in
            guard let self, !self.closed else { return }
            // The result of an unsuccessful sign-in can arrive just before FIN.
            // An active reader must consume it before the orderly EOF.
            if error as? UnlockPipeError == .serviceClosed {
                self.reachedEOF = true
                if !self.holding { return }
            }
            self.reportDisconnect()
        }
    }

    func connect() async throws {
        guard !opened, !closed else { throw VNCProtocolError.connectionClosed }
        opened = true
    }

    func read(exactly count: Int) async throws -> Data {
        guard opened, !closed else { throw VNCProtocolError.connectionClosed }
        guard (0...64 * 1024 * 1024).contains(count) else {
            throw VNCProtocolError.protocolViolation("Screen Sharing requested an oversized read.")
        }
        var result = Data()
        while result.count < count {
            result.append(try await read(upTo: count - result.count))
        }
        return result
    }

    func read(upTo maxCount: Int) async throws -> Data {
        guard opened, !closed, maxCount > 0 else { throw VNCProtocolError.connectionClosed }
        do {
            if holding {
                try await withTaskCancellationHandler {
                    try Task.checkCancellation()
                    try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, Error>) in
                        if closed || parkedRead != nil { waiter.resume(throwing: VNCProtocolError.connectionClosed) }
                        else { parkedRead = waiter }
                    }
                } onCancel: { Task { @MainActor in self.finish() } }
            }
            let chunk = try await pipe.read(maximum: maxCount)
            guard !chunk.isEmpty else { throw VNCProtocolError.connectionClosed }
            return chunk
        } catch {
            throw VNCProtocolError.connectionClosed
        }
    }

    func send(_ data: Data) async throws {
        guard opened, !closed else { throw VNCProtocolError.connectionClosed }
        do { try await pipe.write(data) }
        catch { throw VNCProtocolError.connectionClosed }
    }

    func close() async { finish() }

    /// Leave the authenticated console connected. Withhold receive credit, so
    /// the companion stops reading duplicate screen data while Duo streams H.264.
    func hold() {
        holding = true
        if reachedEOF, !closed { reportDisconnect() }
    }

    private func reportDisconnect() {
        closed = true
        releaseParkedRead()
        onDisconnect?(.connectionClosed)
    }

    private func releaseParkedRead() {
        let waiter = parkedRead
        parkedRead = nil
        waiter?.resume(throwing: VNCProtocolError.connectionClosed)
    }

    func finish() {
        guard !closed else { return }
        closed = true
        releaseParkedRead()
        pipe.onFailure = nil
        onDisconnect = nil
        pipe.close()
    }

    func setDisconnectHandler(_ handler: (@Sendable (VNCProtocolError) -> Void)?) async {
        onDisconnect = handler
    }
}

@MainActor
final class ConsoleUnlockClient: ObservableObject {
    enum Phase { case form, connecting, loginScreen, held }

    @Published private(set) var phase = Phase.form
    @Published private(set) var message: String?
    private(set) var session: VNCSession?
    var onAuthenticated: (() -> Void)?
    var onFailure: ((String) -> Void)?

    private var connection: PairedScreenSharingConnection?
    private var handshake: Task<Void, Never>?
    private var deadline: Task<Void, Never>?

    func preparingConnection() {
        stop()
        phase = .connecting
    }

    func begin(username: String, password: String, transport: UnlockPipe) {
        guard phase == .connecting, session == nil else { transport.close(); return }
        // This upstream diagnostics override takes precedence over explicit
        // policies. Refuse it even in development and keep authentication fixed.
        guard ProcessInfo.processInfo.environment["ROOTSHELL_VNC_SECURITY_TYPE"] == nil else {
            transport.close()
            fail("Remove the VNC security override from the app’s launch settings and try again.")
            return
        }
        let connection = PairedScreenSharingConnection(pipe: transport)
        // Apple's type 33 uses two 64-byte, NUL-terminated fields. SRP
        // authenticates longer credentials without truncating their UTF-8.
        let method: VNCSecurityPolicy = username.utf8.count < 64 && password.utf8.count < 64
            ? .macAuthentication : .appleSRP
        let configuration = VNCConfiguration(
            enableHighPerformanceMode: false, videoQualityMode: .standard,
            displaySizingMode: .remoteDisplay, displayMode: .oneDisplay,
            enableRemoteAudio: false, promptForLoginPasswordAtLoginWindow: false,
            cursorRendering: .server, remoteSystem: .mac, targetFrameRate: 5,
            enableProtocolTrace: false, reconnectionPolicy: .init(isEnabled: false),
            transportProvider: { _, _ in connection }, securityPolicy: method
        )
        let session = VNCSession(configuration: configuration)
        self.connection = connection
        self.session = session
        deadline = Task { [weak self, weak session] in
            do { try await Task.sleep(for: .seconds(35)) } catch { return }
            guard let self, let session, self.session === session, self.phase == .connecting else { return }
            self.fail("Screen Sharing took too long to sign in. Check your connection and try again.")
        }
        handshake = Task { [weak self, weak session] in
            guard let session else { return }
            do {
                // The provider above is the only transport. The label here is
                // not an address supplied by the user or dialled by this app.
                try await session.connect(credentials: .init(host: "paired-mac", password: password, username: username))
                guard let self, self.session === session, !Task.isCancelled else { return }
                self.watchState(of: session)
            } catch {
                guard let self, self.session === session, !Task.isCancelled else { return }
                self.fail(Self.explanation(for: error))
            }
        }
    }

    private func watchState(of session: VNCSession) {
        guard self.session === session else { return }
        let state = withObservationTracking {
            session.connectionState
        } onChange: { [weak self, weak session] in
            Task { @MainActor in
                if let self, let session { self.watchState(of: session) }
            }
        }
        switch state {
        case .connected where phase == .connecting:
            deadline?.cancel()
            deadline = nil
            handshake = nil
            phase = .loginScreen
            onAuthenticated?()
        case .failed, .disconnected, .reconnecting:
            fail("Screen Sharing disconnected. Check the Mac connection and sign in again.")
        default: break
        }
    }

    func holdForDesktop() {
        guard phase == .loginScreen, let session else { return }
        session.suspendsDisplayPresentation = true
        connection?.hold()
        phase = .held
    }

    func stop() {
        let oldSession = session
        session = nil
        handshake?.cancel()
        handshake = nil
        deadline?.cancel()
        deadline = nil
        connection?.finish()
        connection = nil
        oldSession?.disconnect()
        phase = .form
        message = nil
    }

    func showFailure(_ text: String) {
        stop()
        message = text
    }

    private func fail(_ text: String) {
        showFailure(text)
        onFailure?(text)
    }

    private static func explanation(for error: Error) -> String {
        if case let VNCError.authenticationFailed(reason) = error {
            if reason.contains("security method") || reason.contains("security types") {
                return "This Mac did not offer Mac user authentication. Check Screen Sharing in System Settings."
            }
            return "The Mac declined sign-in. Check the account name, password, and users allowed in Screen Sharing."
        }
        return "Screen Sharing could not open the console. Check that your Mac is awake and your account has Screen Sharing access."
    }
}
