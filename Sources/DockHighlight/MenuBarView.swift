import SwiftUI
import ServiceManagement

struct MenuBarView: View {
    @ObservedObject var updater: UpdateChecker
    @ObservedObject var appState: AppState
    @StateObject private var loginItem = LoginItem()
    let showAppearance: () -> Void

    var body: some View {
        Toggle("Enable Highlight", isOn: $appState.isEnabled)
        Toggle("Traffic Light Hover", isOn: $appState.trafficLightHoverEnabled)
        Toggle(appState.vistaPointerTest ? "Vista Pointer (Test)" : "Vista Pointer", isOn: $appState.glassPointerEnabled)
        if let message = appState.glassPointerMessage {
            Text(message)
        }
        Toggle("Open at Login", isOn: Binding(
            get: { loginItem.status == .enabled },
            set: setOpenAtLogin
        ))
        if loginItem.status == .requiresApproval {
            Button("Allow in Login Items Settings…") { SMAppService.openSystemSettingsLoginItems() }
        }

        if !appState.hasPermission {
            Text("Accessibility permission required")
            Button("Open System Settings") {
                NSWorkspace.shared.open(
                    URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
                )
            }
        }

        if let name = appState.currentAppName {
            Text("Active: \(name)")
        }

        Divider()
        Button("Appearance…", action: showAppearance)
            .keyboardShortcut(",")

        Divider()

        if !appState.vistaPointerTest {
            Button(updater.checking ? "正在检查更新…" : "检查更新…", action: updater.check)
                .disabled(updater.checking)
        }
        Button("Restart", action: restart)
        Button("Quit") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private func restart() {
        let relauncher = Process()
        relauncher.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Wait for applicationWillTerminate to restore the system cursors before reopening.
        relauncher.arguments = ["-c", """
            while kill -0 "$1" 2>/dev/null; do /bin/sleep 0.1; done
            exec /usr/bin/open -g "$2"
            """, "FocusGlow", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        do {
            try relauncher.run()
            NSApp.terminate(nil)
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    private func setOpenAtLogin(_ enabled: Bool) {
        do {
            try loginItem.setEnabled(enabled)
        } catch {
            if loginItem.status != .requiresApproval && (loginItem.status == .enabled) != enabled {
                let alert = NSAlert()
                alert.messageText = "Couldn’t change Open at Login"
                alert.informativeText = error.localizedDescription
                NSApp.activate(ignoringOtherApps: true)
                alert.runModal()
                return
            }
        }
        if enabled && loginItem.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}

struct AppearanceView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        Form {
            Section("Dock icon") {
                picker("Active app glow", \.activeGlow)
            }
            Section("Indicators below icons") {
                picker("Active app", \.activeMarker)
                picker("Other running apps", \.inactiveMarker)
                picker("Apps with 5 or more windows", \.manyWindowsMarker)
            }
        }
        .formStyle(.grouped)
        .frame(width: 380)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func picker(_ title: LocalizedStringKey, _ field: WritableKeyPath<DockHighlightPalette, NSColor>) -> some View {
        ColorPicker(title, selection: Binding<CGColor>(
            get: { appState.palette[keyPath: field].cgColor },
            set: { selection in
                guard let color = NSColor(cgColor: selection)?.usingColorSpace(.sRGB) else { return }
                appState.palette[keyPath: field] = color.withAlphaComponent(1)
            }
        ), supportsOpacity: false)
    }
}
