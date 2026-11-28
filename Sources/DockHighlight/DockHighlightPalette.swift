import AppKit

struct DockHighlightPalette: Equatable {
    var activeGlow: NSColor
    var activeMarker: NSColor
    var inactiveMarker: NSColor
    var manyWindowsMarker: NSColor

    static let defaults = DockHighlightPalette(
        activeGlow: HighlightNSView.defaultHighlightColor,
        activeMarker: HighlightNSView.defaultHighlightColor,
        inactiveMarker: NSColor(srgbRed: 0.57, green: 0.83, blue: 0.98, alpha: 1),
        manyWindowsMarker: NSColor(srgbRed: 1, green: 0.32, blue: 0.7, alpha: 1)
    )

    func markerColor(active: Bool, windows: DockWindowState) -> NSColor {
        if windows == .fiveOrMore { return manyWindowsMarker }
        return active ? activeMarker : inactiveMarker
    }

    private static let defaultsKey = "appearanceColors"
    private static let colorFields: [(String, WritableKeyPath<Self, NSColor>)] = [
        ("activeGlow", \.activeGlow),
        ("activeMarker", \.activeMarker),
        ("inactiveMarker", \.inactiveMarker),
        ("manyWindowsMarker", \.manyWindowsMarker)
    ]

    static func load(from store: UserDefaults) -> Self {
        var palette = defaults
        guard let saved = store.dictionary(forKey: defaultsKey) else { return palette }
        for (name, field) in colorFields {
            guard let rgb = saved[name] as? [Double], rgb.count == 3,
                  rgb.allSatisfy({ (0...1).contains($0) }) else { continue }
            palette[keyPath: field] = NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
        }
        return palette
    }

    func save(to store: UserDefaults) {
        var saved: [String: [Double]] = [:]
        for (name, field) in Self.colorFields {
            guard let color = self[keyPath: field].usingColorSpace(.sRGB) else { continue }
            saved[name] = [color.redComponent, color.greenComponent, color.blueComponent]
        }
        store.set(saved, forKey: Self.defaultsKey)
    }
}
