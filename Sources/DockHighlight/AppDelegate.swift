import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let appState = AppState()
    private let activeAppObserver = ActiveAppObserver()
    private let overlayController = HighlightOverlayController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        appState.hasPermission = PermissionChecker.promptIfNeeded()

        guard appState.hasPermission else { return }

        activeAppObserver.onAppChanged = { [weak self] app in
            self?.handleAppChanged(app)
        }
        activeAppObserver.start()

        if let frontmost = NSWorkspace.shared.frontmostApplication {
            handleAppChanged(frontmost)
        }
    }

    private func handleAppChanged(_ app: NSRunningApplication) {
        guard appState.isEnabled else {
            overlayController.hide()
            return
        }

        let appName = app.localizedName ?? ""
        appState.currentAppName = appName

        if app.bundleIdentifier == Bundle.main.bundleIdentifier ||
           app.bundleIdentifier == "com.apple.dock" {
            overlayController.hide()
            return
        }

        if let iconInfo = DockAccessibility.findDockIcon(forAppName: appName) {
            let nsColor = NSColor(appState.highlightColor)
            overlayController.show(at: iconInfo.frame, color: nsColor)
        } else {
            overlayController.hide()
        }
    }
}
