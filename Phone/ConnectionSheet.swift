import SwiftUI

struct ConnectionSheet: View {
    @ObservedObject var session: PhoneSession
    @Environment(\.dismiss) private var dismiss
    @AppStorage("deckKeyboard") private var mode: KeyboardMode = .mobile
    @AppStorage("desktopTouchMode") private var touchMode: DesktopTouchMode = .tablet
    @State private var address = ""
    @State private var pairingKey = ""
    @State private var selectedName: String?
    @State private var useAddress = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Laptop keyboard") {
                    Picker("Keyboard layout", selection: $mode) {
                        ForEach(KeyboardMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Picker("Desktop touch", selection: $touchMode) {
                        ForEach(DesktopTouchMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                } header: { Text("Desktop touch") } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(touchMode == .tablet ? "Swipe to scroll. Hold briefly, then move to drag." : "Drag with one finger. Scroll with two fingers.")
                        if session.supportsNavigation {
                            Text("On the desktop or trackpad, swipe three fingers sideways to switch Spaces, up for Mission Control, or down for App Exposé.")
                        } else if session.connected {
                            Text("Update Mac Companion to use three-finger swipes.")
                        }
                    }
                }
                if let name = session.savedName {
                    Section("Paired Mac") {
                        LabeledContent(name, value: session.connected ? "Connected" : "Saved")
                        if session.connected {
                            Button("End remote session") {
                                session.endRemoteSession()
                                dismiss()
                            }
                        }
                        Button("Reconnect", action: session.reconnect)
                        Button("Forget Mac", role: .destructive) {
                            session.forget()
                            address = ""
                            pairingKey = ""
                            selectedName = nil
                        }
                    }
                }
                Section {
                    Picker("Connect using", selection: $useAddress) {
                        Text("Nearby").tag(false)
                        Text("Address").tag(true)
                    }.pickerStyle(.segmented)

                    if useAddress {
                        TextField("Mac hostname or IP", text: $address)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .keyboardType(.URL)
                    } else if session.nearby.isEmpty {
                        Text(session.discoveryNote ?? "Looking for Mac Companion on your Wi-Fi…")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(session.nearby) { mac in
                            Button {
                                selectedName = mac.name
                            } label: {
                                HStack {
                                    Label(mac.name, systemImage: "laptopcomputer")
                                    Spacer()
                                    if selectedMac?.id == mac.id { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    }
                } header: { Text("Connection") } footer: {
                    if useAddress { Text("Away from home, use the Mac’s Tailscale name or IP while both devices are connected to Tailscale.") }
                }
                Section {
                    SecureField(session.savedName == nil ? "Pairing key" : "Saved key • enter a new key to replace", text: $pairingKey)
                        .textContentType(.none).textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                    Button(session.pairingManually ? "Connecting…" : "Connect") {
                        session.pair(nearbyMac: useAddress ? nil : selectedMac, address: address, enteredKey: pairingKey)
                    }.disabled(session.pairingManually || (useAddress ? address.isEmpty : selectedMac == nil))
                } header: { Text("Pairing") } footer: { Text("Copy the pairing key from the Mac Companion menu on your Mac.") }
                Section { Text(session.displayStatus).font(.callout) }
            }
            .navigationTitle("Connect to Mac")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .onAppear {
            address = session.savedAddress ?? ""
            useAddress = session.savedAddress != nil && session.nearby.isEmpty
        }
        .onChange(of: session.connected) { _, connected in
            if connected { pairingKey = ""; dismiss() }
        }
    }

    private var selectedMac: NearbyMac? {
        if let selectedName, let match = session.nearby.first(where: { $0.name == selectedName }) { return match }
        return session.nearby.count == 1 ? session.nearby.first : nil
    }
}
