import SwiftUI

@main
struct FocusGlowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    @StateObject private var updater = UpdateChecker()

    var body: some Scene {
        MenuBarExtra(appDelegate.appState.vistaPointerTest ? "FocusGlow Vista Test" : "FocusGlow", systemImage: "dot.circle") {
            MenuBarView(updater: updater, appState: appDelegate.appState, showAppearance: appDelegate.showAppearance)
        }
    }
}
