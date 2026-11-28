@main
enum DockWindowStateTests {
    static func main() {
        func state(_ published: Set<UInt32> = [], minimized: Set<UInt32> = [], remembered: Set<UInt32> = [],
                   inferred: Set<UInt32> = [], excluded: Set<UInt32> = [], ordered: Set<UInt32>? = [],
                   unnumbered: Int = 0, complete: Bool = true) -> DockWindowState {
            DockWindowState.reconciled(published: published, minimized: minimized, remembered: remembered,
                                       inferred: inferred, excluded: excluded, ordered: ordered,
                                       unnumbered: unnumbered, complete: complete)
        }

        // Cold start: two fullscreen windows and four ordinary windows on inactive Spaces.
        let six: Set<UInt32> = [1, 2, 3, 4, 5, 6]
        let inferred = six.union([70, 71])
        for (ordered, expected): (Set<UInt32>, DockWindowState) in [
            (six, .fiveOrMore), ([1, 2, 3, 4, 5], .fiveOrMore), ([2, 3, 4, 5], .four),
            ([3, 4, 5], .three), ([3, 4], .two), ([3], .single), ([], .none)
        ] {
            // The app keeps a reference to a closed window and publishes the main
            // window twice. Neither changes the actual number of open documents.
            precondition(state([1, 2], remembered: six, inferred: inferred, excluded: [70, 71],
                               ordered: ordered.union([70, 71])) == expected)
        }
        precondition(state([1], minimized: [2], remembered: [1, 2], inferred: [1], ordered: [1]) == .two)
        precondition(state(inferred: [3, 4, 5], ordered: [3, 4, 5]) == .three)
        precondition(state(remembered: [1, 2], excluded: [2], ordered: [1, 2]) == .single)
        precondition(state([1], inferred: [1, 2], ordered: [1, 2], unnumbered: 1) == .two)
        precondition(state(unnumbered: 2) == .two)

        precondition(state([1], ordered: nil) == .single)
        precondition(state([1], remembered: [1, 2], ordered: nil) == .unknown)
        precondition(state([1, 2], ordered: [1, 2], complete: false) == .unknown)
        precondition(state(inferred: six, ordered: six, complete: false) == .fiveOrMore)
        precondition(DockWindowState.unknown.count == nil)
        print("Passed cross-Space counting, close, minimization and uncertainty tests")
    }
}
