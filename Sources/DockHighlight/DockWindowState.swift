enum DockWindowState: Int {
    case unknown = -1
    case none = 0
    case single, two, three, four, fiveOrMore

    var count: Int? { self == .unknown ? nil : rawValue }

    static func reconciled(
        published: Set<UInt32>, minimized: Set<UInt32>, remembered: Set<UInt32>,
        inferred: Set<UInt32>, excluded: Set<UInt32>, ordered: Set<UInt32>?,
        unnumbered: Int, complete: Bool
    ) -> Self {
        // Minimized documents can leave the ordered list while remaining open.
        var publishedLive = ordered.map { published.intersection($0) } ?? published
        publishedLive.formUnion(minimized)
        publishedLive.subtract(excluded)

        var allLive = publishedLive
        if let ordered {
            allLive.formUnion(remembered.intersection(ordered))
            allLive.formUnion(inferred.intersection(ordered))
            allLive.subtract(excluded)
        }
        // An AX window without a number might already be present in the other
        // source. Use the larger verified count instead of counting it twice.
        let count = max(allLive.count, publishedLive.count + unnumbered)
        if count >= Self.fiveOrMore.rawValue { return .fiveOrMore }
        guard complete else { return .unknown }
        if ordered == nil && !remembered.subtracting(excluded).isSubset(of: publishedLive) { return .unknown }
        return Self(rawValue: count) ?? .unknown
    }
}
