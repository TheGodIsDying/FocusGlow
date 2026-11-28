import AppKit

@main
enum DockHighlightPaletteTests {
    static func main() {
        let suiteName = "DockHighlightPaletteTests." + UUID().uuidString
        let store = UserDefaults(suiteName: suiteName)!
        defer { store.removePersistentDomain(forName: suiteName) }

        let state = AppState(defaults: store)
        precondition(!state.glassPointerEnabled)
        state.glassPointerEnabled = true
        precondition(AppState(defaults: store).glassPointerEnabled)
        state.glassPointerEnabled = false
        precondition(!AppState(defaults: store).glassPointerEnabled)
        let testState = AppState(defaults: store, vistaPointerTest: true)
        precondition(!testState.glassPointerEnabled)
        testState.glassPointerEnabled = true
        precondition(AppState(defaults: store, vistaPointerTest: true).glassPointerEnabled)
        precondition(!AppState(defaults: store).glassPointerEnabled)
        precondition(state.palette == .defaults)
        let custom = DockHighlightPalette(
            activeGlow: NSColor(srgbRed: 0.25, green: 0.75, blue: 1, alpha: 1),
            activeMarker: NSColor(srgbRed: 1, green: 0.5, blue: 0.25, alpha: 1),
            inactiveMarker: NSColor(srgbRed: 0.25, green: 1, blue: 0.5, alpha: 1),
            manyWindowsMarker: NSColor(srgbRed: 1, green: 0.25, blue: 0.75, alpha: 1)
        )
        state.palette = custom
        let restored = AppState(defaults: store).palette
        precondition(restored == custom)

        let ordinary: [DockWindowState] = [.unknown, .none, .single, .two, .three, .four]
        for active in [true, false] {
            for windows in ordinary {
                precondition(restored.markerColor(active: active, windows: windows) ==
                             (active ? custom.activeMarker : custom.inactiveMarker))
            }
            precondition(restored.markerColor(active: active, windows: .fiveOrMore) == custom.manyWindowsMarker)
        }
        state.palette.manyWindowsMarker = custom.activeMarker
        let updated = AppState(defaults: store).palette
        precondition(updated.activeGlow == custom.activeGlow && updated.inactiveMarker == custom.inactiveMarker)
        precondition(updated.manyWindowsMarker == custom.activeMarker)

        store.set(["activeGlow": [2.0, 0.5, 0.0], "inactiveMarker": [0.25, 1.0, 0.5]],
                  forKey: "appearanceColors")
        let recovered = AppState(defaults: store).palette
        precondition(recovered.activeGlow == DockHighlightPalette.defaults.activeGlow)
        precondition(recovered.inactiveMarker == custom.inactiveMarker)
        precondition(recovered.manyWindowsMarker == DockHighlightPalette.defaults.manyWindowsMarker)
        print("Passed Dock palette routing, persistence, fallback and pointer preference tests")
    }
}
