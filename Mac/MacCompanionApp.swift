import AppKit
import SwiftUI

@MainActor
private final class CompanionDelegate: NSObject, NSApplicationDelegate {
    let model = CompanionModel()

    func applicationDidFinishLaunching(_ notification: Notification) { model.start() }
    func applicationWillTerminate(_ notification: Notification) { model.shutdown() }
}

@main
struct MacCompanionApp: App {
    @NSApplicationDelegateAdaptor(CompanionDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("Mac Companion", systemImage: "laptopcomputer") {
            CompanionPanel(model: delegate.model)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct CompanionPanel: View {
    @ObservedObject var model: CompanionModel
    @State private var revealKey = false
    @State private var showAddresses = false
    @State private var confirmNewKey = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Mac Companion", systemImage: "laptopcomputer").font(.headline)
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Circle()
                    .fill(model.streaming ? Color.green : Color.secondary)
                    .frame(width: 7, height: 7)
                Text(model.status)
            }
            if let problem = model.problem {
                Text(problem).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                if model.canRetryListener { Button("Retry sharing") { model.setSharing(true) } }
                if model.canRetryCapture { Button("Retry screen capture") { model.startCaptureIfNeeded() } }
            }
            Divider()
            permissionRow("Screen Recording", granted: model.screenAccess, action: { model.requestPermission(screen: true) })
            permissionRow("Accessibility", granted: model.inputAccess, action: { model.requestPermission(screen: false) })
            if !model.screenAccess || !model.inputAccess {
                Button("Show app in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }
                .font(.caption)
                .buttonStyle(.link)
            }
            Divider()
            if !model.pairingKey.isEmpty {
                HStack {
                    Button(revealKey ? "Hide pairing key" : "Show pairing key") { revealKey.toggle() }
                    Button("Copy key") {
                        let pasteboard = NSPasteboard.general
                        pasteboard.clearContents()
                        pasteboard.setString(model.pairingKey, forType: .string)
                    }
                }
                if revealKey {
                    Text(model.pairingKey)
                        .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    Button("Replace pairing key…") { confirmNewKey = true }
                        .buttonStyle(.link).font(.caption)
                }
            }
            if !model.addresses.isEmpty {
                DisclosureGroup("Connection addresses", isExpanded: $showAddresses) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(model.addresses, id: \.self) { address in
                            Text(address).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
                }
            }
            Divider()
            HStack {
                Button(model.sharingEnabled ? "Stop sharing" : "Start sharing") {
                    model.setSharing(!model.sharingEnabled)
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            model.refreshPermissions()
            model.refreshAddresses()
        }
        .onDisappear { revealKey = false }
        .alert("Replace the pairing key?", isPresented: $confirmNewKey) {
            Button("Cancel", role: .cancel) {}
            Button("Replace key", role: .destructive) { model.resetPairing() }
        } message: {
            Text("Your Duo will disconnect. Pair it again with the new key to resume sharing.")
        }
    }

    private func permissionRow(_ name: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack {
            Text(name)
            Spacer()
            if granted {
                Label("Allowed", systemImage: "checkmark").font(.caption).foregroundStyle(.secondary)
            } else {
                Button("Allow…", action: action)
                    .accessibilityLabel("Allow \(name)")
            }
        }
    }
}
