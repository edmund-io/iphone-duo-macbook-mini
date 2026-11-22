import SwiftUI

@main
struct MacCompanionApp: App {
    var body: some Scene {
        MenuBarExtra("Mac Companion", systemImage: "laptopcomputer") {
            Text("Mac Companion is running")
            Button("Quit") { NSApp.terminate(nil) }
        }
    }
}
