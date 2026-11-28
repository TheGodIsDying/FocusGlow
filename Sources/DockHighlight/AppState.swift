import SwiftUI

final class AppState: ObservableObject {
    @Published var isEnabled: Bool = true
    @Published var trafficLightHoverEnabled: Bool {
        didSet { defaults.set(trafficLightHoverEnabled, forKey: "trafficLightHover") }
    }
    @Published var glassPointerEnabled: Bool {
        didSet { defaults.set(glassPointerEnabled, forKey: glassPointerKey) }
    }
    @Published var glassPointerMessage: String?
    @Published var hasPermission: Bool = false
    @Published var currentAppName: String?
    @Published var palette: DockHighlightPalette {
        didSet {
            if palette != oldValue { palette.save(to: defaults) }
        }
    }

    private let defaults: UserDefaults
    private let glassPointerKey: String
    let vistaPointerTest: Bool

    init(defaults: UserDefaults = .standard, vistaPointerTest: Bool = false) {
        self.defaults = defaults
        self.vistaPointerTest = vistaPointerTest
        glassPointerKey = vistaPointerTest ? "vistaPointerTestEnabled" : "glassPointerEnabled"
        trafficLightHoverEnabled = defaults.object(forKey: "trafficLightHover") == nil || defaults.bool(forKey: "trafficLightHover")
        glassPointerEnabled = defaults.bool(forKey: glassPointerKey)
        palette = DockHighlightPalette.load(from: defaults)
    }
}
