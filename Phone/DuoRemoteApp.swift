import SwiftUI
import UIKit

@main
struct DuoRemoteApp: App {
    var body: some Scene { WindowGroup { LaptopView() } }
}

private struct LaptopView: View {
    @StateObject private var session = PhoneSession()
    @Environment(\.scenePhase) private var phase
    @AppStorage("deckKeyboard") private var mode: KeyboardMode = .mobile
    @State private var hingeKnown = false
    @State private var closed = false
    @State private var opening = false
    @State private var showConnection = false
    @State private var touchGeneration = 0
    @State private var showSystemKeyboard = false

    private var viewing: Bool { hingeKnown && !closed && phase == .active }

    var body: some View {
        Group {
            if closed || !hingeKnown {
                LidArtwork()
                    .ignoresSafeArea()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Closed MacBook lid")
            } else {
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
                                                generation: touchGeneration)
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
                    .opacity(opening ? 0 : 1)
                    .allowsHitTesting(!opening)
                    .onChange(of: laptop) {
                        showSystemKeyboard = false
                        releaseTouches()
                    }
                }
                .background(Color.black)
            }
        }
        .overlay {
            OpenTransition(open: hingeKnown && !closed) { opening = false }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .transaction(value: opening) { $0.disablesAnimations = true; $0.animation = nil }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onHingeChange { _, new in
            // Losing the outer hierarchy can produce a nil hinge before the inner
            // hierarchy attaches. Only a real hinge reading opens the laptop.
            guard let hinge = new.hinge else { return }
            let next = hinge.status == .closed
            if next && !closed {
                showConnection = false
                showSystemKeyboard = false
            }
            if (closed || !hingeKnown) && !next { opening = true }
            if next { opening = false }
            closed = next
            hingeKnown = true
        }
        .onChange(of: viewing, initial: true) { _, active in
            if !active { touchGeneration += 1 }
            session.setViewing(active)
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
    }

    private func releaseTouches() {
        session.send(.releaseAll)
        touchGeneration += 1
    }

    private var screen: some View {
        ZStack {
            Color(red: 0.032, green: 0.041, blue: 0.052)
            DesktopVideoView(session: session, interactionEnabled: viewing && !showConnection && !opening, resetID: touchGeneration)
            if !session.streamReady {
                Rectangle().fill(
                    RadialGradient(colors: [Color(red: 0.095, green: 0.122, blue: 0.157),
                                            Color(red: 0.036, green: 0.047, blue: 0.062)],
                                   center: .center, startRadius: 0, endRadius: 330)
                )
                VStack(spacing: 8) {
                    Image(systemName: "laptopcomputer").font(.system(size: 31, weight: .light))
                        .accessibilityHidden(true)
                    Text(session.connected ? "Waiting for desktop" : "Connect to your Mac")
                        .font(.system(size: 20, weight: .semibold))
                    Text(session.status)
                        .font(.footnote).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
                        .lineLimit(3).frame(maxWidth: 380)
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
            if session.streamReady, let notice = session.hostNotice ?? (session.supportsDirectTouch ? nil : "Update Mac Companion to use direct touch.") {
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
                Trackpad(send: session.send)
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
