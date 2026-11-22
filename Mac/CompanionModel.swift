import AppKit
import Combine
import CoreGraphics
import SystemConfiguration

@MainActor
final class CompanionModel: NSObject, ObservableObject {
    @Published private(set) var sharingEnabled = UserDefaults.standard.object(forKey: "sharingEnabled") as? Bool ?? true
    @Published private(set) var listening = false
    @Published private(set) var sessionAvailable = false
    @Published private(set) var peer: String?
    @Published private(set) var pairingKey = ""
    @Published private(set) var screenAccess = false
    @Published private(set) var inputAccess = false
    @Published private(set) var streaming = false
    @Published private(set) var problem: String?
    @Published private(set) var addresses: [String] = []

    private let transport = HostTransport()
    private let input = MacInput()
    private var capture: DesktopCapture?
    private var key: Data?
    private var wantsVideo = false
    private var lastHostNotice: String?
    private var sleeping = false
    private var locked = false
    private var switchedAway = false
    private var watching = false
    private var timer: Timer?

    var status: String {
        guard sharingEnabled else { return "Sharing is off" }
        guard sessionAvailable else { return "Paused while the Mac is locked or asleep" }
        guard let peer else { return listening ? "Waiting for your Duo" : "Sharing is unavailable" }
        if streaming { return "Sharing with \(peer)" }
        return wantsVideo ? "Connected to \(peer)" : "\(peer) connected · lid closed"
    }

    var canRetryListener: Bool { sharingEnabled && sessionAvailable && !listening }
    var canRetryCapture: Bool { wantsVideo && capture == nil && screenAccess && sessionAvailable }
    static var computerName: String { SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Mac" }

    func start() {
        guard !watching else { return }
        watching = true
        transport.onMessage = { [weak self] in self?.receive($0) }
        transport.onDisconnect = { [weak self] in self?.endSession() }
        transport.onError = { [weak self] error in
            self?.listening = false
            self?.problem = "Could not listen for the Duo. \(error)"
        }
        transport.onNeedsKeyframe = { [weak self] in self?.capture?.requestKeyframe() }
        transport.onVideoBackpressure = { [weak self] in self?.capture?.setBackpressured($0) }

        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(systemChanged(_:)), name: name, object: nil)
        }
        let distributed = DistributedNotificationCenter.default()
        for name in ["com.apple.screenIsLocked", "com.apple.screenIsUnlocked"] {
            distributed.addObserver(self, selector: #selector(systemChanged(_:)),
                                    name: Notification.Name(name), object: nil, suspensionBehavior: .deliverImmediately)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(displayChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        refreshPermissions()
        refreshAddresses()
        updateConsole()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.updateConsole()
                self?.refreshPermissions()
            }
        }
    }

    func shutdown() {
        watching = false
        timer?.invalidate()
        timer = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DistributedNotificationCenter.default().removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        stopListener()
    }

    func setSharing(_ enabled: Bool) {
        sharingEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: "sharingEnabled")
        problem = nil
        if enabled { startListener() } else { stopListener() }
    }

    func resetPairing() {
        do {
            let replacement = try DuoNetwork.newKey()
            try PairingStore.save(replacement)
            stopListener()
            key = replacement
            pairingKey = DuoNetwork.displayKey(replacement)
            problem = nil
            startListener()
        } catch {
            problem = "Could not change the pairing key. \(error.localizedDescription)"
        }
    }

    func refreshPermissions() {
        let canCapture = CGPreflightScreenCaptureAccess()
        let canControl = CGPreflightPostEventAccess()
        let captureChanged = screenAccess != canCapture
        let controlChanged = inputAccess != canControl
        if captureChanged { screenAccess = canCapture }
        if controlChanged { inputAccess = canControl }
        guard wantsVideo, captureChanged || controlChanged else { return }
        if captureChanged {
            if canCapture {
                problem = nil
                startCaptureIfNeeded()
            } else {
                pauseVideo()
            }
        }
        if controlChanged && !canControl { input.releaseAll() }
        sendPermissionNotice()
    }

    func requestPermission(screen: Bool) {
        let allowed = screen ? CGRequestScreenCaptureAccess() : CGRequestPostEventAccess()
        if !allowed {
            let pane = screen ? "Privacy_ScreenCapture" : "Privacy_Accessibility"
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
                NSWorkspace.shared.open(url)
            }
        }
        refreshPermissions()
    }

    func refreshAddresses() {
        // Include VPN IPv4 addresses so the Duo can dial by address outside Bonjour.
        var found: [String] = []
        if let local = SCDynamicStoreCopyLocalHostName(nil) as String? { found.append("\(local).local") }
        var head: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&head) == 0 {
            defer { freeifaddrs(head) }
            var cursor = head
            while let node = cursor {
                let interface = node.pointee
                cursor = interface.ifa_next
                guard let addr = interface.ifa_addr,
                      Int32(interface.ifa_flags) & IFF_UP != 0,
                      Int32(interface.ifa_flags) & IFF_LOOPBACK == 0,
                      addr.pointee.sa_family == UInt8(AF_INET) else { continue }
                var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &buffer, socklen_t(buffer.count),
                               nil, 0, NI_NUMERICHOST) == 0 {
                    let value = String(cString: buffer)
                    if !found.contains(value) { found.append(value) }
                }
            }
        }
        addresses = found
    }

    @objc private func systemChanged(_ notification: Notification) {
        switch notification.name {
        case NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification: sleeping = true
        case NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification: sleeping = false
        case NSWorkspace.sessionDidResignActiveNotification: switchedAway = true
        case NSWorkspace.sessionDidBecomeActiveNotification: switchedAway = false
        case Notification.Name("com.apple.screenIsLocked"): locked = true
        case Notification.Name("com.apple.screenIsUnlocked"): locked = false
        default: break
        }
        updateConsole()
    }

    private func updateConsole() {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let onConsole = session?["kCGSSessionOnConsoleKey"] as? Bool == true
        let isLocked = session?["CGSSessionScreenIsLocked"] as? Bool == true
        let available = onConsole && !isLocked && !locked && !sleeping && !switchedAway
            && CGDisplayIsAsleep(CGMainDisplayID()) == 0
        guard sessionAvailable != available else { return }
        sessionAvailable = available
        if available { startListener() } else { stopListener() }
    }

    @objc private func displayChanged() {
        input.updateDisplay()
        guard wantsVideo else { return }
        pauseVideo()
        startCaptureIfNeeded()
    }

    private func startListener() {
        guard watching, sharingEnabled, sessionAvailable, !listening else { return }
        do {
            let saved: Data
            if let key { saved = key }
            else if let existing = try PairingStore.load() { saved = existing }
            else {
                saved = try DuoNetwork.newKey()
                try PairingStore.save(saved)
            }
            key = saved
            pairingKey = DuoNetwork.displayKey(saved)
            try transport.start(key: saved)
            listening = true
            problem = nil
        } catch {
            problem = "Could not start sharing. \(error.localizedDescription)"
        }
    }

    private func stopListener() {
        listening = false
        endSession()
        transport.stop()
    }

    private func endSession() {
        peer = nil
        lastHostNotice = nil
        wantsVideo = false
        stopCapture()
    }

    private func stopCapture() {
        let old = capture
        capture = nil
        streaming = false
        input.releaseAll()
        old?.stop()
    }

    private func pauseVideo() {
        stopCapture()
        if peer != nil { transport.send(.streamPaused) }
    }

    private func receive(_ message: ControlMessage) {
        guard sharingEnabled, listening, sessionAvailable else { return }
        switch message {
        case let .hello(device):
            if peer != nil { endSession() }
            let name = String(device.prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines)
            peer = name.isEmpty ? "iPhone Duo" : name
            problem = nil
            transport.send(.welcome(mac: Self.computerName))
        case let .setViewing(viewing):
            guard peer != nil else { return }
            if viewing && !wantsVideo { input.updateDisplay() }
            wantsVideo = viewing
            if viewing {
                refreshPermissions()
                sendPermissionNotice()
                startCaptureIfNeeded()
            } else {
                pauseVideo()
            }
        case let .input(action):
            guard peer != nil else { return }
            if action == .releaseAll { input.releaseAll(); return }
            guard wantsVideo, streaming, inputAccess else { return }
            input.handle(action)
        case .requestKeyframe:
            capture?.requestKeyframe()
        default: break
        }
    }

    private func sendPermissionNotice() {
        guard wantsVideo, peer != nil else { return }
        if !screenAccess {
            transport.send(.streamPaused)
            updateHostNotice("On your Mac, allow Screen Recording for Mac Companion. Reopen it if macOS asks.")
        } else if !inputAccess {
            updateHostNotice("Allow Accessibility for Mac Companion to use the keyboard and trackpad.")
        } else {
            updateHostNotice(nil)
        }
    }

    private func updateHostNotice(_ message: String?) {
        guard lastHostNotice != message else { return }
        lastHostNotice = message
        transport.send(.notice(message))
    }

    func startCaptureIfNeeded() {
        guard capture == nil, wantsVideo, screenAccess, sessionAvailable, peer != nil else { return }
        let next = DesktopCapture()
        capture = next
        problem = nil
        Task { [self, next] in
            do {
                try await next.start { [weak self, weak next] data in
                    guard let self, let next, self.capture === next else { return }
                    if !self.streaming {
                        self.streaming = true
                        self.sendPermissionNotice()
                    }
                    self.transport.sendFrame(data)
                } onError: { [weak self, weak next] error in
                    guard let self, let next, self.capture === next else { return }
                    self.captureFailed(error)
                }
                if capture !== next { next.stop() }
            } catch {
                guard capture === next else { return }
                captureFailed(error.localizedDescription)
            }
        }
    }

    private func captureFailed(_ error: String) {
        let message = "Screen sharing stopped. \(error)"
        pauseVideo()
        problem = message
        updateHostNotice(message)
    }
}
