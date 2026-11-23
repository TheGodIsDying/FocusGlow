enum DockWindowState: Int {
    case unknown = -1
    case none = 0
    case single, two, three, fourOrMore

    var count: Int? { self == .unknown ? nil : rawValue }

    static func counting<Window>(
        _ windows: [Window], sameWindow: (Window, Window) -> Bool,
        isDocumentWindow: (Window) -> Bool?
    ) -> Self {
        var counted: [Window] = []
        var incomplete = false
        for window in windows {
            // Tabbed windows can repeat an AX window identity.
            if counted.contains(where: { sameWindow($0, window) }) { continue }
            guard let isDocument = isDocumentWindow(window) else {
                incomplete = true
                continue
            }
            if isDocument {
                counted.append(window)
                if counted.count == Self.fourOrMore.rawValue { return .fourOrMore }
            }
        }
        return incomplete ? .unknown : Self(rawValue: counted.count) ?? .unknown
    }
}
