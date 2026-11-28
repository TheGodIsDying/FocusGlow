import SwiftUI

@main
struct FocusGlowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        MenuBarExtra(appDelegate.appState.vistaPointerTest ? "FocusGlow Vista Test" : "FocusGlow", systemImage: "dot.circle") {
            MenuBarView(appState: appDelegate.appState, showAppearance: appDelegate.showAppearance)
        }
    }
}
