import Combine
import Foundation
import Network
import UIKit

struct NearbyMac: Identifiable {
    let name: String
    let endpoint: NWEndpoint
    var id: String { name }
}

private struct SavedMac: Codable {
    var name: String
    var serviceName: String?
    var address: String?
    var unlockUsername: String?
}

@MainActor
final class PhoneSession: ObservableObject {
    @Published private(set) var connected = false
    @Published private(set) var connecting = false
    @Published private(set) var status = "Choose your Mac to pair."
    @Published private(set) var streamReady = false
    @Published private(set) var supportsDirectTouch = false
    @Published private(set) var supportsDisplayWake = false
    @Published private(set) var supportsNavigation = false
    @Published private(set) var supportsConsoleUnlock = false
    @Published private(set) var showingUnlock = false
    let unlockClient = ConsoleUnlockClient()
    @Published private var wakeState: RemoteWakeState?
    @Published private var noticeReason: DesktopNoticeReason?
    @Published private(set) var nearby: [NearbyMac] = []
    @Published private(set) var discoveryNote: String?
    @Published private(set) var savedName: String?
    @Published private(set) var savedAddress: String?
    let video = DesktopVideo()

    private let defaults = UserDefaults.standard
    private let profileKey = "pairedMacProfile"
    private var saved: SavedMac?
    private var browser: NWBrowser?
    private var link: PeerChannel?
    private var retry: Task<Void, Never>?
    private var tries = 0
    private var viewing = false
    private var endedByUser = false
    private var openingUnlock: Task<Void, Never>?
    private var unlockAttempt: UUID?
    private var unlockPipe: UnlockPipe?
    private var connectionIsAutomatic = false
    @Published private var hostMessage: String?
    @Published private var pairingWarning: String?
    var connectionNotice: String? { hostMessage ?? pairingWarning }
    var pairingManually: Bool { connecting && !connectionIsAutomatic }

    var macIsLocked: Bool { connected && (noticeReason == .locked || wakeState == .locked) }
    var canUnlock: Bool { viewing && macIsLocked && supportsConsoleUnlock }
    var rememberedUsername: String { saved?.unlockUsername ?? "" }

    var desktopPlaceholderTitle: String {
        guard connected else { return "Connect to your Mac" }
        return macIsLocked ? "Mac is locked" : "Waiting for desktop"
    }

    var displayStatus: String {
        if macIsLocked {
            if canUnlock { return "Sign in with the Mac account that owns this desktop." }
            if !supportsConsoleUnlock { return "Update Mac Companion to unlock here, or unlock the Mac and return." }
            return "Unlock the Mac in person or with a separate screen-sharing app, then return here."
        }
        return switch wakeState {
        case .waking: "Waking the Mac’s display…"
        case .unavailable where noticeReason == .displayAsleep: "The display didn’t wake. Check the monitor and try again."
        default: status
        }
    }

    var canRequestDisplayWake: Bool {
        viewing && connected && supportsDisplayWake && !streamReady && noticeReason == .displayAsleep
            && !macIsLocked && wakeState != .waking
    }

    func wakeDisplay() {
        guard canRequestDisplayWake else { return }
        wakeState = .waking
        link?.send(.wakeDisplay)
    }

    func presentUnlock() {
        guard canUnlock, !showingUnlock else { return }
        unlockClient.stop()
        showingUnlock = true
    }

    func signIn(username: String, password: String) {
        guard canUnlock, showingUnlock, let link, unlockAttempt == nil else { return }
        let attempt = UUID()
        unlockAttempt = attempt
        unlockClient.preparingConnection()
        unlockClient.onAuthenticated = { [weak self] in
            guard let self, self.unlockAttempt == attempt else { return }
            if var profile = self.saved, profile.unlockUsername != username {
                profile.unlockUsername = username
                self.saveProfile(profile)
            }
            self.finishHandoffIfReady()
        }
        unlockClient.onFailure = { [weak self] _ in
            guard let self, self.unlockAttempt == attempt else { return }
            self.clearUnlockAttempt()
            self.finishHandoffIfReady()
        }
        openingUnlock = Task { [weak self] in
            do {
                let pipe = try await link.openUnlockPipe()
                guard let self, self.unlockAttempt == attempt, !Task.isCancelled else {
                    pipe.close()
                    return
                }
                self.unlockPipe = pipe
                self.openingUnlock = nil
                self.unlockClient.begin(username: username, password: password, transport: pipe)
            } catch {
                guard let self, self.unlockAttempt == attempt else { return }
                self.clearUnlockAttempt()
                self.unlockClient.showFailure(error.localizedDescription)
                self.finishHandoffIfReady()
            }
        }
    }

    private func finishHandoffIfReady() {
        guard showingUnlock, streamReady, !macIsLocked else { return }
        if unlockClient.phase == .loginScreen {
            showingUnlock = false
            unlockClient.holdForDesktop()
        } else if unlockAttempt == nil {
            // The Mac was unlocked locally while the account form was open.
            closeUnlock()
        }
    }

    private func clearUnlockAttempt() {
        unlockAttempt = nil
        unlockClient.onAuthenticated = nil
        unlockClient.onFailure = nil
        openingUnlock?.cancel()
        openingUnlock = nil
        unlockPipe?.close()
        unlockPipe = nil
    }

    func closeUnlock() {
        showingUnlock = false
        clearUnlockAttempt()
        unlockClient.stop()
    }

    func endRemoteSession() {
        endedByUser = true
        retry?.cancel()
        retry = nil
        discardLink()
        status = "Session ended. Reconnect when you’re ready."
    }

    init() {
        if let data = defaults.data(forKey: profileKey) {
            saved = try? JSONDecoder().decode(SavedMac.self, from: data)
            savedName = saved?.name
            savedAddress = saved?.address
        }
        video.onNeedsKeyframe = { [weak self] in self?.link?.send(.requestKeyframe) }
    }

    func setViewing(_ visible: Bool) {
        guard visible != viewing else { return }
        viewing = visible
        if visible {
            browse()
            if connected { link?.send(.setViewing(true)) }
            else if link == nil && !endedByUser { reconnect() }
        } else {
            closeUnlock()
            wakeState = nil
            retry?.cancel()
            retry = nil
            link?.send(.input(.releaseAll))
            link?.send(.setViewing(false))
            streamReady = false
            video.reset()
            browser?.cancel()
            browser = nil
            nearby = []
        }
    }

    private func browse() {
        guard browser == nil else { return }
        let discovery = NWBrowser(for: .bonjour(type: DuoNetwork.serviceType, domain: nil), using: .tcp)
        browser = discovery
        discoveryNote = nil
        discovery.browseResultsChangedHandler = { [weak self, weak discovery] results, _ in
            MainActor.assumeIsolated {
                guard let self, let discovery, self.browser === discovery else { return }
                self.nearby = results.compactMap { item in
                    guard case let .service(name, _, _, _) = item.endpoint else { return nil }
                    return NearbyMac(name: name, endpoint: item.endpoint)
                }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                if self.viewing, !self.endedByUser, self.link == nil, self.tries < 5,
                   self.nearby.contains(where: { $0.name == self.saved?.serviceName }) {
                    self.retry?.cancel()
                    self.trySavedMac()
                }
            }
        }
        discovery.stateUpdateHandler = { [weak self, weak discovery] state in
            MainActor.assumeIsolated {
                guard let self, let discovery, self.browser === discovery else { return }
                switch state {
                case .waiting, .failed:
                    self.discoveryNote = "Discovery is unavailable. Allow Local Network in Settings or enter the Mac’s address."
                case .ready: self.discoveryNote = nil
                default: break
                }
            }
        }
        discovery.start(queue: .main)
    }

    func reconnect() {
        guard viewing else { return }
        endedByUser = false
        tries = 0
        retry?.cancel()
        retry = nil
        discardLink()
        browse()
        trySavedMac()
    }

    private func trySavedMac() {
        guard viewing, link == nil, let saved,
              let key = try? PairingStore.load() else { return }
        let service = saved.serviceName.map { name in
            nearby.first(where: { $0.name == name })?.endpoint ??
                NWEndpoint.service(name: name, type: DuoNetwork.serviceType, domain: "local.", interface: nil)
        }
        let direct = saved.address.map { NWEndpoint.hostPort(host: .init($0), port: DuoNetwork.port) }
        let discovered = nearby.contains { $0.name == saved.serviceName }
        let routes = (discovered ? [service, direct] : [direct, service]).compactMap { $0 }
        guard !routes.isEmpty else { return }
        let endpoint = routes[tries % routes.count]
        tries += 1
        open(endpoint, key: key, serviceName: saved.serviceName, address: saved.address, automatic: true)
    }

    func pair(nearbyMac: NearbyMac?, address: String, enteredKey: String) {
        let key: Data
        let trimmedKey = enteredKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedKey.isEmpty, let remembered = try? PairingStore.load() {
            key = remembered
        } else if let decoded = DuoNetwork.decodeKey(trimmedKey) {
            key = decoded
        } else { status = "Enter the full pairing key shown in Mac Companion."; return }

        let manual = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let endpoint: NWEndpoint
        if let nearbyMac { endpoint = nearbyMac.endpoint }
        else {
            guard !manual.isEmpty, manual.utf8.count <= 253,
                  !manual.contains("/"), !manual.contains(where: { $0.isWhitespace }) else {
                status = "Enter the Mac’s hostname or IP address."
                return
            }
            endpoint = .hostPort(host: .init(manual), port: DuoNetwork.port)
        }
        retry?.cancel()
        tries = 0
        endedByUser = false
        discardLink()
        let sameKey = (try? PairingStore.load()) == key
        open(endpoint, key: key, serviceName: nearbyMac?.name ?? (sameKey ? saved?.serviceName : nil),
             address: nearbyMac == nil ? manual : (sameKey ? saved?.address : nil), automatic: false)
    }

    private func open(_ endpoint: NWEndpoint, key: Data, serviceName: String?, address: String?, automatic: Bool) {
        let channel = PeerChannel(NWConnection(to: endpoint, using: DuoNetwork.parameters(key: key)))
        link = channel
        connectionIsAutomatic = automatic
        connecting = true
        status = "Connecting to Mac…"
        channel.onWaiting = { [weak self] reason in
            self?.status = "Waiting for the network. Check Local Network access or the Tailscale connection. " + reason
        }
        channel.onReady = { [weak channel] in channel?.send(.hello(device: UIDevice.current.name)) }
        channel.onControl = { [weak self, weak channel] message in
            guard let self, let channel, self.link === channel else { return }
            switch message {
            case .welcome(let mac, let directTouch, let wakeDisplay, let navigation, let consoleUnlock) where !self.connected:
                self.supportsDirectTouch = directTouch == true
                self.supportsDisplayWake = wakeDisplay == true
                self.supportsNavigation = navigation == true
                self.supportsConsoleUnlock = consoleUnlock == true
                self.connected = true
                self.connecting = false
                self.tries = 0
                self.status = "Waiting for the desktop…"
                do {
                    let sameMac = (try? PairingStore.load()) == key
                    try PairingStore.save(key)
                    self.saveProfile(SavedMac(name: mac, serviceName: serviceName, address: address,
                                              unlockUsername: sameMac ? self.saved?.unlockUsername : nil))
                } catch {
                    self.saved = nil
                    self.savedName = nil
                    self.savedAddress = nil
                    let warning = "Connected for this session. Couldn’t save the pairing in Keychain."
                    self.pairingWarning = warning
                    self.status = warning
                }
                channel.send(.setViewing(self.viewing))
            case .wakeStatus(let state) where self.connected && self.supportsDisplayWake:
                if self.viewing && !self.streamReady { self.wakeState = state }
            case let .notice(message, reason) where self.connected:
                let currentReason = reason ?? DesktopNoticeReason(legacyMessage: message)
                if currentReason != .displayAsleep || self.noticeReason != currentReason { self.wakeState = nil }
                self.noticeReason = currentReason
                if currentReason == .locked {
                    self.streamReady = false
                    self.video.reset()
                    if self.unlockClient.phase == .held { self.closeUnlock() }
                }
                self.hostMessage = message
                self.status = self.connectionNotice ?? (self.streamReady ? "Connected to \(self.savedName ?? "Mac")." : "Waiting for the desktop…")
            case .streamPaused where self.connected:
                self.streamReady = false
                self.video.reset()
                self.status = self.connectionNotice ?? "The Mac paused screen sharing."
            default: channel.close("Unexpected response from the Mac.")
            }
        }
        channel.onFrame = { [weak self, weak channel] sequence, bytes in
            guard let self, let channel, self.link === channel, self.connected else {
                channel?.close("Unexpected video before pairing.")
                return
            }
            if self.viewing, !self.macIsLocked, self.video.receive(bytes), !self.streamReady {
                self.wakeState = nil
                self.noticeReason = nil
                self.streamReady = true
                self.status = self.connectionNotice ?? "Connected to \(self.savedName ?? "Mac")."
                self.finishHandoffIfReady()
            }
            channel.acknowledge(sequence)
        }
        channel.onClose = { [weak self, weak channel] reason in
            guard let self, let channel, self.link === channel else { return }
            let shouldRetry = self.connected || self.connectionIsAutomatic
            self.clearConnection()
            self.status = "Connection closed. Check the Mac address, sharing and pairing key."
            if let reason { self.status += " \(reason)" }
            if shouldRetry { self.scheduleRetry() }
        }
        channel.start()
    }

    private func scheduleRetry() {
        retry?.cancel()
        guard viewing, !endedByUser, saved != nil, tries < 5 else { return }
        let delay = [1, 2, 4, 6, 8][min(tries, 4)]
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.trySavedMac()
        }
    }

    private func saveProfile(_ profile: SavedMac) {
        if let data = try? JSONEncoder().encode(profile) {
            defaults.set(data, forKey: profileKey)
        }
        saved = profile
        savedName = profile.name
        savedAddress = profile.address
    }

    func send(_ action: InputAction) {
        guard connected, viewing, streamReady || action == .releaseAll else { return }
        if case .desktop = action, !supportsDirectTouch { return }
        if case .navigation = action, !supportsNavigation { return }
        link?.send(.input(action))
    }

    func forget() {
        retry?.cancel()
        retry = nil
        discardLink()
        do { try PairingStore.remove() }
        catch { status = "Couldn’t remove the pairing key. Try again."; return }
        defaults.removeObject(forKey: profileKey)
        saved = nil
        savedName = nil
        savedAddress = nil
        status = "Choose your Mac to pair."
    }

    private func discardLink() {
        let previous = link
        clearConnection()
        previous?.send(.input(.releaseAll))
        previous?.close()
    }

    private func clearConnection() {
        closeUnlock()
        link = nil
        connected = false
        supportsDirectTouch = false
        supportsDisplayWake = false
        supportsNavigation = false
        supportsConsoleUnlock = false
        wakeState = nil
        noticeReason = nil
        connecting = false
        streamReady = false
        hostMessage = nil
        pairingWarning = nil
        video.reset()
    }
}
