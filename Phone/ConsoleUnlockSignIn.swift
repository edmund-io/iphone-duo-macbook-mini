import SwiftUI
import UIKit
import rootshellVNC

struct ConsoleUnlockSignIn: View {
    @ObservedObject var client: ConsoleUnlockClient
    let rememberedUsername: String?
    let onSignIn: (String, String) -> Void
    let onCancel: () -> Void

    @State private var username = ""
    @State private var password = ""

    var body: some View {
        NavigationStack {
            Group {
                switch client.phase {
                case .form:
                    Form {
                        Section {
                            TextField("Mac account name", text: $username)
                                .textContentType(.none).textInputAutocapitalization(.never).autocorrectionDisabled()
                            SecureField("Mac password", text: $password)
                                .textContentType(.none).textInputAutocapitalization(.never).autocorrectionDisabled()
                                .submitLabel(.go).onSubmit(signIn)
                            Button("Sign in", action: signIn).disabled(!canSubmit)
                        } footer: {
                            Text("Use the Mac account that owns the open desktop. Only the account name is remembered.")
                        }
                        if let message = client.message {
                            Section { Text(message).accessibilityLabel("Sign-in issue. " + message) }
                        }
                    }
                case .connecting:
                    ProgressView("Signing in to Mac Screen Sharing…")
                case .loginScreen:
                    if let session = client.session { ConsoleLoginScreen(session: session) }
                case .held:
                    ProgressView("Returning to your Mac desktop…")
                }
            }
            .navigationTitle("Unlock Mac").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { password = ""; onCancel() }
                }
            }
        }
        .onAppear { username = rememberedUsername ?? "" }
        .onDisappear { password = "" }
        .privacySensitive()
    }

    private var accountName: String { username.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSubmit: Bool { !accountName.isEmpty && !password.isEmpty && client.phase == .form }

    private func signIn() {
        guard canSubmit else { return }
        let submitted = password
        password = ""
        onSignIn(accountName, submitted)
    }
}

/// Provides just the displayed login window, pointer taps and manual keystrokes.
/// No clipboard, file transfer, saved-password replay or secondary desktop deck.
private struct ConsoleLoginScreen: View {
    let session: VNCSession
    @State private var showKeyboard = false

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { geometry in
                ZStack {
                    Color.black
                    if let image = session.currentImage {
                        let scale = min(geometry.size.width / CGFloat(image.width),
                                        geometry.size.height / CGFloat(image.height))
                        let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
                        Image(decorative: image, scale: 1).resizable()
                            .frame(width: size.width, height: size.height)
                            .contentShape(Rectangle())
                            .onTapGesture { location in
                                guard size.width > 0, size.height > 0,
                                      session.framebufferWidth > 0, session.framebufferHeight > 0 else { return }
                                let x = UInt16(clamping: min(session.framebufferWidth - 1,
                                    max(0, Int(location.x / size.width * CGFloat(session.framebufferWidth)))))
                                let y = UInt16(clamping: min(session.framebufferHeight - 1,
                                    max(0, Int(location.y / size.height * CGFloat(session.framebufferHeight)))))
                                session.sendPointerEvent(buttonMask: 1, x: x, y: y)
                                session.sendPointerEvent(buttonMask: 0, x: x, y: y)
                            }
                    } else {
                        ProgressView("Waiting for the Mac login screen…").tint(.white).foregroundStyle(.white)
                    }
                }
            }
            Text("If macOS asks again, tap the password field and type using the keyboard.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { showKeyboard.toggle() } label: {
                Label(showKeyboard ? "Hide keyboard" : "Show keyboard", systemImage: "keyboard")
            }
            .padding(.bottom, 8)
        }
        .background {
            ConsoleLoginKeyboard(visible: showKeyboard) { keysym in
                session.sendKeyEvent(downFlag: true, key: keysym)
                session.sendKeyEvent(downFlag: false, key: keysym)
            }.frame(width: 1, height: 1).accessibilityHidden(true)
        }
    }
}

private struct ConsoleLoginKeyboard: UIViewRepresentable {
    let visible: Bool
    let key: (UInt32) -> Void

    final class Receiver: UIView, UIKeyInput {
        var key: ((UInt32) -> Void)?
        override var canBecomeFirstResponder: Bool { true }
        var hasText: Bool { true }
        var isSecureTextEntry = true
        var autocorrectionType = UITextAutocorrectionType.no
        var autocapitalizationType = UITextAutocapitalizationType.none
        var smartDashesType = UITextSmartDashesType.no
        var smartQuotesType = UITextSmartQuotesType.no
        var smartInsertDeleteType = UITextSmartInsertDeleteType.no
        var returnKeyType = UIReturnKeyType.go

        func insertText(_ text: String) {
            for scalar in text.unicodeScalars {
                switch scalar.value {
                case 10, 13: key?(0xff0d)
                case 9: key?(0xff09)
                case 0x20...0x7e, 0xa0...0xff: key?(scalar.value)
                case 0x100...0x10ffff: key?(0x01000000 | scalar.value)
                default: break
                }
            }
        }

        func deleteBackward() { key?(0xff08) }
        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool { false }
    }

    func makeUIView(context: Context) -> Receiver { Receiver() }

    func updateUIView(_ view: Receiver, context: Context) {
        view.key = key
        if visible, !view.isFirstResponder { view.becomeFirstResponder() }
        if !visible, view.isFirstResponder { view.resignFirstResponder() }
    }

    static func dismantleUIView(_ view: Receiver, coordinator: ()) {
        view.key = nil
        view.resignFirstResponder()
    }
}
