import SwiftUI

@main
struct DockHighlightApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        MenuBarExtra("DockHighlight", systemImage: "dot.circle") {
            MenuBarView(appState: appDelegate.appState)
        }
    }
}
