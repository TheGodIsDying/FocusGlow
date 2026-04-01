import AppKit
import SwiftUI

private func debugLog(_ msg: String) {
    let logPath = "/tmp/dockhighlight.log"
    let line = "\(Date()): \(msg)\n"
    guard let data = line.data(using: .utf8) else { return }
    if let handle = FileHandle(forWritingAtPath: logPath) {
        handle.seekToEndOfFile()
        handle.write(data)
        handle.closeFile()
    } else {
        FileManager.default.createFile(atPath: logPath, contents: data)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let appState = AppState()
    private let activeAppObserver = ActiveAppObserver()
    private let overlayController = HighlightOverlayController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        debugLog("App launched, checking permissions...")
        appState.hasPermission = PermissionChecker.promptIfNeeded()
        debugLog("Permission: \(appState.hasPermission)")

        guard appState.hasPermission else { return }

        activeAppObserver.onAppChanged = { [weak self] app in
            self?.handleAppChanged(app)
        }
        activeAppObserver.start()

        if let frontmost = NSWorkspace.shared.frontmostApplication {
            debugLog("Initial frontmost: \(frontmost.localizedName ?? "nil")")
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
        debugLog("App changed: '\(appName)' bundle: \(app.bundleIdentifier ?? "nil")")

        if app.bundleIdentifier == Bundle.main.bundleIdentifier ||
           app.bundleIdentifier == "com.apple.dock" {
            overlayController.hide()
            return
        }

        if let iconInfo = DockAccessibility.findDockIcon(forAppName: appName) {
            let screens = NSScreen.screens.enumerated().map { "screen\($0.0): frame=\($0.1.frame) visibleFrame=\($0.1.visibleFrame) backingScale=\($0.1.backingScaleFactor)" }
            debugLog("Found icon: '\(iconInfo.title)' AXframe: \(iconInfo.frame) screens: \(screens)")
            let nsColor = NSColor(appState.highlightColor)
            overlayController.show(at: iconInfo.frame, color: nsColor)
        } else {
            debugLog("Icon NOT found for '\(appName)'")
            overlayController.hide()
        }
    }
}
