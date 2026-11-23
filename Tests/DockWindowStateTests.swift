@main
enum DockWindowStateTests {
    static func main() {
        allCountLevels()
        repeatedIdentitiesAndExcludedWindows()
        unresolvedWindowKeepsCountUnknown()
        fourthIndependentWindowStopsReads()
        print("Passed 4 window counting tests")
    }

    static func allCountLevels() {
        let levels: [DockWindowState] = [.none, .single, .two, .three, .fourOrMore, .fourOrMore]
        for (number, expected) in levels.enumerated() {
            let state = DockWindowState.counting(Array(0..<number), sameWindow: ==) { _ in true }
            precondition(state == expected && state.count == min(number, 4))
        }
        precondition(DockWindowState.unknown.count == nil)
    }

    static func repeatedIdentitiesAndExcludedWindows() {
        // Use different references to the same underlying window, including
        // a nonadjacent duplicate after another independent document window.
        struct Reference {
            let id: Int
            let document: Bool
        }
        let windows = [Reference(id: 1, document: true), Reference(id: 2, document: false),
                       Reference(id: 3, document: true), Reference(id: 1, document: true)]
        var inspected: [Int] = []
        let state = DockWindowState.counting(windows, sameWindow: { $0.id == $1.id }) { window in
            inspected.append(window.id)
            return window.document
        }
        precondition(state == .two && inspected == [1, 2, 3])
        let empty = DockWindowState.counting([1], sameWindow: ==) { _ in false }
        precondition(empty == .none)
    }

    static func unresolvedWindowKeepsCountUnknown() {
        for knownCount in 0...3 {
            let state = DockWindowState.counting(Array(0...knownCount), sameWindow: ==) {
                $0 == 0 ? nil : true
            }
            precondition(state == .unknown)
        }
    }

    static func fourthIndependentWindowStopsReads() {
        var inspected: [Int] = []
        let state = DockWindowState.counting([0, 1, 2, 1, 3, 4, 5, 6], sameWindow: ==) { window in
            inspected.append(window)
            return window == 0 ? nil : true
        }
        precondition(state == .fourOrMore && inspected == [0, 1, 2, 3, 4])
    }
}
