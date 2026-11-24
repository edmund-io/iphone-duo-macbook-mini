import SwiftUI
import UIKit

@main
final class IPhoneDuoMacBookMiniApp: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        NotificationCenter.default.addObserver(self, selector: #selector(adoptRestoredScene(_:)),
                                               name: UIScene.willEnterForegroundNotification, object: nil)
        return true
    }

    @objc private func adoptRestoredScene(_ notification: Notification) {
        // iOS restores the WindowGroup delegate saved by older installations and
        // skips configurationForConnecting when reconnecting that existing scene.
        guard let scene = notification.object as? UIWindowScene, scene.session.role == .windowApplication,
              !(scene.delegate is RemoteSceneDelegate) else { return }
        let owner = RemoteSceneDelegate()
        scene.delegate = owner
        owner.attach(to: scene)
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = RemoteSceneDelegate.self
        return configuration
    }
}

final class RemoteSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var controller: RemoteRootController?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        attach(to: scene)
    }

    func attach(to scene: UIWindowScene) {
        guard window == nil else { return }
        let root = RemoteRootController()
        let window = UIWindow(windowScene: scene)
        self.window = window
        controller = root
        window.backgroundColor = .black
        window.rootViewController = root
        window.makeKeyAndVisible()
        root.setActive(scene.activationState == .foregroundActive)
    }

    func sceneDidBecomeActive(_ scene: UIScene) { controller?.setActive(true) }
    func sceneWillResignActive(_ scene: UIScene) { controller?.setActive(false) }
    func sceneDidDisconnect(_ scene: UIScene) { controller?.setActive(false) }
    func windowScene(_ windowScene: UIWindowScene, didUpdateEffectiveGeometry previousEffectiveGeometry: UIWindowScene.Geometry) {
        controller?.geometryDidChange()
    }
}

struct LaptopView: View {
    @ObservedObject var session: PhoneSession
    @ObservedObject var scene: RemoteSceneState
    @AppStorage("deckKeyboard") private var mode: KeyboardMode = .mobile
    @AppStorage("desktopTouchMode") private var touchMode: DesktopTouchMode = .tablet
    @State private var showConnection = false
    @State private var touchGeneration = 0
    @State private var showSystemKeyboard = false

    var body: some View {
        GeometryReader { geometry in
            let division = geometry.reservedRegions(kind: .division, options: .includeInactive).first
            let size = geometry.size
            let fold = division?.frame ?? .zero
            let hasCrease = (fold.width > fold.height && fold.midY > 0 && fold.midY < size.height)
                || (fold.height > fold.width && fold.midX > 0 && fold.midX < size.width)
            let laptop = hasCrease ? fold.width > fold.height : size.height >= size.width
            let gap = laptop && hasCrease && division?.isActive == true ? max(3, fold.height) : 3
            let top = hasCrease ? fold.midY - gap / 2 : (size.height - gap) / 2
            VStack(spacing: 0) {
                screen
                    .frame(height: laptop ? max(1, top) : nil)
                    .overlay(alignment: .topTrailing) {
                        if !laptop { desktopTools }
                    }
                if laptop {
                    HingeBand().frame(height: gap)
                    if mode == .macBook {
                        MacBookDeckView(send: session.send, openSettings: openSettings,
                                        generation: touchGeneration, supportsNavigation: session.supportsNavigation)
                    } else {
                        mobileDeck
                    }
                }
            }
            .background(alignment: .topLeading) {
                if !laptop && showSystemKeyboard {
                    SystemKeyboard(send: session.send, didDismiss: { showSystemKeyboard = false })
                        .frame(width: 1, height: 1)
                }
            }
            .onChange(of: laptop) {
                showSystemKeyboard = false
                releaseTouches()
            }
        }
        .background(Color.black)
        .onChange(of: scene.open) {
            if !scene.open { showConnection = false; showSystemKeyboard = false }
        }
        .onChange(of: scene.interactionGeneration) {
            touchGeneration += 1
            showSystemKeyboard = false
        }
        .onChange(of: session.connected) {
            touchGeneration += 1
            if !session.connected { showSystemKeyboard = false }
        }
        .onChange(of: mode) {
            releaseTouches()
            showConnection = false
        }
        .onChange(of: showConnection) {
            if showConnection {
                showSystemKeyboard = false
                releaseTouches()
            }
        }
        .sheet(isPresented: $showConnection) { ConnectionSheet(session: session) }
        .fullScreenCover(isPresented: Binding(
            get: { session.showingUnlock },
            set: { if !$0 && session.showingUnlock { session.closeUnlock() } }
        )) {
            ConsoleUnlockSignIn(client: session.unlockClient, rememberedUsername: session.rememberedUsername,
                                onSignIn: session.signIn, onCancel: session.closeUnlock)
        }
    }

    private func releaseTouches() {
        session.send(.releaseAll)
        touchGeneration += 1
    }

    private var screen: some View {
        ZStack {
            Color(red: 0.032, green: 0.041, blue: 0.052)
            DesktopVideoView(session: session, interactionEnabled: scene.interactive && !showConnection,
                             resetID: touchGeneration, touchMode: touchMode)
            if !session.streamReady {
                Rectangle().fill(
                    RadialGradient(colors: [Color(red: 0.095, green: 0.122, blue: 0.157),
                                            Color(red: 0.036, green: 0.047, blue: 0.062)],
                                   center: .center, startRadius: 0, endRadius: 330)
                )
                VStack(spacing: 8) {
                    Image(systemName: session.macIsLocked ? "lock" : "laptopcomputer").font(.system(size: 31, weight: .light))
                        .accessibilityHidden(true)
                    Text(session.desktopPlaceholderTitle)
                        .font(.system(size: 20, weight: .semibold))
                    Text(session.displayStatus)
                        .font(.footnote).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
                        .lineLimit(3).frame(maxWidth: 380)
                    if session.canRequestDisplayWake {
                        Button("Wake display", action: session.wakeDisplay)
                            .buttonStyle(.borderedProminent)
                    }
                    if session.canUnlock {
                        Button("Unlock Mac", action: session.presentUnlock)
                            .buttonStyle(.borderedProminent)
                    }
                    Button(session.connected ? "Connection details" : "Choose Mac") { showConnection = true }
                        .buttonStyle(.borderedProminent).controlSize(.regular).tint(.white)
                        .foregroundStyle(.black)
                }
                .foregroundStyle(.white)
                .padding(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .overlay(alignment: .bottom) {
            if session.streamReady, let notice = session.connectionNotice ?? (session.supportsDirectTouch ? nil : "Update Mac Companion to use direct touch.") {
                Button { showConnection = true } label: {
                    Label(notice, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.medium)).multilineTextAlignment(.leading)
                        .padding(8)
                }
                .foregroundStyle(.white)
                .background(.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 8))
                .padding(6)
            }
        }
        .accessibilityIdentifier("remoteDisplay")
    }

    private func openSettings() { showConnection = true }

    private var desktopTools: some View {
        HStack(spacing: 2) {
            if session.streamReady {
                Button {
                    showSystemKeyboard.toggle()
                } label: {
                    Image(systemName: showSystemKeyboard ? "keyboard.chevron.compact.down" : "keyboard")
                        .frame(width: 42, height: 42)
                }
                .accessibilityLabel(showSystemKeyboard ? "Hide iPhone keyboard" : "Show iPhone keyboard")
            }
            Button(action: openSettings) {
                Image(systemName: "slider.horizontal.3").frame(width: 42, height: 42)
            }
            .accessibilityLabel("Connection and keyboard settings")
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .background(.black.opacity(0.72), in: Capsule())
        .padding(6)
    }

    private var mobileDeck: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let pad = max(4, min(13, size.width * 0.018))
            let gap = max(3, min(9, size.height * 0.022))
            let bar = max(24, min(36, size.height * 0.11))
            let usable = max(4, size.height - pad * 2 - bar - gap * 2)
            let keyboardHeight = min(usable * 0.66, 243)
            VStack(spacing: gap) {
                HStack {
                    Picker("Keyboard layout", selection: $mode) {
                        ForEach(KeyboardMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: min(203, size.width * 0.56))
                    .accessibilityIdentifier("keyboardLayout")
                    Spacer(minLength: 4)
                    Button { showConnection = true } label: {
                        HStack(spacing: 5) {
                            Circle().fill(session.connected ? Color(red: 0.13, green: 0.43, blue: 0.28) : .gray)
                                .frame(width: 6, height: 6)
                            Image(systemName: "laptopcomputer")
                        }
                        .frame(minWidth: 42, minHeight: bar)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mac connection")
                    .accessibilityValue(session.status)
                }
                .frame(height: bar)
                KeyboardDeck(mode: .mobile, send: session.send)
                    .frame(height: keyboardHeight)
                    .id(touchGeneration)
                Trackpad(send: session.send, supportsNavigation: session.supportsNavigation)
                    .frame(width: max(12, (size.width - 2 * pad) * (size.width < 430 ? 0.86 : 0.68)))
                    .frame(maxHeight: .infinity)
                    .background(LinearGradient(colors: [Color(white: 0.74), Color(white: 0.80)],
                                                startPoint: .top, endPoint: .bottom),
                                in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.black.opacity(0.30), lineWidth: 0.8)
                        .allowsHitTesting(false))
                    .id(touchGeneration)
            }
            .padding(pad)
            .frame(width: size.width, height: size.height)
            .foregroundStyle(Color(white: 0.15))
            .environment(\.colorScheme, .light)
            .background(
                LinearGradient(colors: [Color(white: 0.71), Color(white: 0.84), Color(white: 0.77)],
                               startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            )
        }
    }
}

private struct HingeBand: View {
    var body: some View {
        Color(white: 0.115).overlay(Rectangle().strokeBorder(.black.opacity(0.3), lineWidth: 0.6))
            .accessibilityHidden(true)
    }
}
