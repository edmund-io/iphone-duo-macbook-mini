import AppKit
import Combine
import CoreGraphics
import SystemConfiguration

@MainActor
final class CompanionModel: NSObject, ObservableObject {
    @Published private(set) var sharingEnabled = UserDefaults.standard.object(forKey: "sharingEnabled") as? Bool ?? true
    @Published private(set) var listening = false
    @Published private var availability = DesktopAvailability()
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
    private var unlockRelay: ConsoleUnlockRelay?
    private var key: Data?
    private var wantsVideo = false
    private var lastHostNotice: ControlMessage?
    private var systemSleeping = false
    private var displaysSleeping = false
    private var locked = false
    private var switchedAway = false
    private var displayWake = DisplayWake()
    private var wakeDeadline: TimeInterval?
    private var lastWakeStatus: RemoteWakeState?
    private var watching = false
    private var timer: Timer?

    var status: String {
        guard sharingEnabled else { return "Sharing is off" }
        guard availability.canListen else { return systemSleeping ? "The Mac is sleeping" : "Paused while this Mac user is inactive" }
        guard listening else { return "Sharing is unavailable" }
        switch availability.displayNotice {
        case .locked: return "Mac locked · Unlock it to resume sharing"
        case .displayAsleep: return "Display asleep · Your paired Duo can wake it"
        case .noDisplay: return "Waiting for a Mac display"
        case nil: break
        }
        guard let peer else { return "Waiting for your Duo" }
        if streaming { return "Sharing with \(peer)" }
        return wantsVideo ? "Connected to \(peer)" : "\(peer) connected · lid closed"
    }

    var canRetryListener: Bool { sharingEnabled && availability.canListen && !listening }
    var canRetryCapture: Bool { wantsVideo && capture == nil && screenAccess && availability.canStream }
    static var computerName: String { SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Mac" }

    func start() {
        guard !watching else { return }
        watching = true
        transport.onMessage = { [weak self] in self?.receive($0) }
        transport.onDisconnect = { [weak self] in self?.endSession() }
        transport.onUnlockRequest = { [weak self] pipe in
            guard let self else { pipe.close(); return }
            self.startUnlock(pipe)
        }
        transport.onError = { [weak self] error in
            self?.listening = false
            self?.problem = "Could not listen for the Duo. \(error)"
        }
        transport.onVideoOpportunity = { [weak self] in self?.capture?.submitLatestIfPossible() }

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
        sendSessionNotice()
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
        case NSWorkspace.willSleepNotification: systemSleeping = true
        case NSWorkspace.didWakeNotification:
            systemSleeping = false
            displaysSleeping = false // Recheck the physical display after system wake.
        case NSWorkspace.screensDidSleepNotification: displaysSleeping = true
        case NSWorkspace.screensDidWakeNotification: displaysSleeping = false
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
        let isLocked = locked || session?["CGSSessionScreenIsLocked"] as? Bool == true
        let onConsole = session?["kCGSSessionOnConsoleKey"] as? Bool == true && !switchedAway
        // loginwindow can briefly own the foreground while this user's lock
        // screen is shown. A switched-out user's listener must stay closed.
        var consoleUID = uid_t.max
        let ownsLockScreen = isLocked && !onConsole && !switchedAway
            && SCDynamicStoreCopyConsoleUser(nil, &consoleUID, nil) != nil && consoleUID == getuid()
        let display = CompanionDisplay.preferredID()
        let hasDisplay = display != kCGNullDirectDisplay && CGDisplayIsOnline(display) != 0
        let next = DesktopAvailability(
            onConsole: onConsole || ownsLockScreen,
            locked: isLocked,
            systemSleeping: systemSleeping,
            displaySleeping: displaysSleeping || (hasDisplay && CGDisplayIsAsleep(display) != 0),
            hasDisplay: hasDisplay)
        let old = availability
        if next != old {
            availability = next
            if !old.locked && next.locked { unlockRelay?.stop() }
            if !next.canListen {
                if listening || peer != nil { stopListener() }
            } else {
                if !listening { startListener() }
                if old.canStream && !next.canStream { pauseVideo() }
                if next.canStream && !old.canStream { startCaptureIfNeeded() }
                sendSessionNotice()
            }
        }
        // The timeout also expires if the display never generates a wake notification.
        if lastWakeStatus != nil && (next != old || wakeDeadline != nil) { reportWakeStatus() }
    }

    @objc private func displayChanged() {
        input.updateDisplay()
        let previous = capture
        updateConsole()
        guard wantsVideo, availability.canStream else { return }
        if let previous, capture === previous { pauseVideo() }
        startCaptureIfNeeded()
    }

    private func startListener() {
        guard watching, sharingEnabled, availability.canListen, !listening else { return }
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
        unlockRelay?.stop()
        peer = nil
        lastHostNotice = nil
        lastWakeStatus = nil
        wakeDeadline = nil
        displayWake.release()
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
        guard sharingEnabled, listening, availability.canListen else { return }
        switch message {
        case let .hello(device):
            if peer != nil { endSession() }
            let name = String(device.prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines)
            peer = name.isEmpty ? "iPhone Duo" : name
            problem = nil
            transport.send(.welcome(mac: Self.computerName, directTouch: true, wakeDisplay: true, navigation: true,
                                    consoleUnlock: true))
        case .wakeDisplay:
            requestDisplayWake()
        case let .setViewing(viewing):
            guard peer != nil else { return }
            if viewing {
                if !wantsVideo {
                    // The Mac may have been unlocked in another app while the Duo was away.
                    updateConsole()
                    guard peer != nil else { return }
                    input.updateDisplay()
                    lastHostNotice = nil
                    wantsVideo = true
                }
                refreshPermissions()
                sendSessionNotice()
                startCaptureIfNeeded()
            } else {
                wantsVideo = false
                unlockRelay?.stop()
                pauseVideo()
            }
        case let .input(action):
            guard peer != nil else { return }
            if action == .releaseAll { input.releaseAll(); return }
            guard availability.canStream, wantsVideo, streaming, inputAccess else { return }
            // A lock notification can be queued behind input received from the
            // network. Check the console before posting into the user session.
            let console = CGSessionCopyCurrentDictionary() as? [String: Any]
            guard console?["kCGSSessionOnConsoleKey"] as? Bool == true,
                  console?["CGSSessionScreenIsLocked"] as? Bool != true else { updateConsole(); return }
            input.handle(action)
        default: break
        }
    }

    private func startUnlock(_ pipe: UnlockPipe) {
        updateConsole()
        guard peer != nil, sharingEnabled, listening, wantsVideo,
              availability.canListen, availability.locked else {
            pipe.close(.notLocked)
            return
        }
        guard unlockRelay == nil else { pipe.close(.busy); return }
        let relay = ConsoleUnlockRelay(pipe: pipe)
        unlockRelay = relay
        relay.onStop = { [weak self, weak relay] in
            if self?.unlockRelay === relay { self?.unlockRelay = nil }
        }
        relay.start()
    }

    private func requestDisplayWake() {
        updateConsole()
        guard peer != nil, sharingEnabled, listening, availability.canListen else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if availability.displayNotice == .displayAsleep && (wakeDeadline ?? 0) <= now {
            wakeDeadline = displayWake.request() ? now + 10 : nil
        }
        reportWakeStatus(force: true)
    }

    private func reportWakeStatus(force: Bool = false) {
        guard peer != nil else { return }
        let pending = (wakeDeadline ?? 0) > ProcessInfo.processInfo.systemUptime
        let state = availability.wakeStatus(pending: pending)
        if !pending || availability.displayNotice != .displayAsleep { wakeDeadline = nil }
        guard force || lastWakeStatus != state else { return }
        lastWakeStatus = state
        transport.send(.wakeStatus(state: state))
    }

    private func sendSessionNotice() {
        guard wantsVideo, peer != nil else { return }
        if let reason = availability.displayNotice {
            updateHostNotice(reason.legacyMessage, reason: reason)
        } else if !screenAccess {
            transport.send(.streamPaused)
            updateHostNotice("On your Mac, allow Screen Recording for Mac Companion. Reopen it if macOS asks.")
        } else if !inputAccess {
            updateHostNotice("Allow Accessibility for Mac Companion to use the keyboard and trackpad.")
        } else {
            updateHostNotice(nil)
        }
    }

    private func updateHostNotice(_ message: String?, reason: DesktopNoticeReason? = nil) {
        let notice = ControlMessage.notice(message, reason: reason)
        guard lastHostNotice != notice else { return }
        lastHostNotice = notice
        transport.send(notice)
    }

    func startCaptureIfNeeded() {
        guard capture == nil, wantsVideo, screenAccess, availability.canStream, peer != nil else { return }
        let next = DesktopCapture(window: transport.video)
        capture = next
        problem = nil
        Task { [self, next] in
            guard capture === next else { return }
            do {
                try await next.start { [weak self, weak next] frame, data in
                    guard let self, let next, self.capture === next else { return }
                    if self.transport.sendEncoded(data, reserved: frame), !self.streaming {
                        self.streaming = true
                        self.sendSessionNotice()
                    }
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
        // Capture can suspend before the screen-lock or display-sleep notification arrives.
        updateConsole()
        guard availability.canStream, capture != nil else { return }
        let message = "Screen sharing stopped. \(error)"
        pauseVideo()
        problem = message
        updateHostNotice(message)
    }
}
