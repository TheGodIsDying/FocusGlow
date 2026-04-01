import SwiftUI

struct MenuBarView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Enable Highlight", isOn: $appState.isEnabled)

            if !appState.hasPermission {
                Text("Accessibility permission required")
                    .foregroundColor(.red)
                    .font(.caption)
                Button("Open System Settings") {
                    NSWorkspace.shared.open(
                        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
                    )
                }
            }

            if let name = appState.currentAppName {
                Text("Active: \(name)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            ColorPicker("Highlight Color", selection: $appState.highlightColor)

            Divider()

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }
        .padding(8)
    }
}
