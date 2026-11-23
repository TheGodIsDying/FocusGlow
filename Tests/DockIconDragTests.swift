import CoreGraphics

@main
enum DockIconDragTests {
    static func main() {
        startsFromOneTileAndPreservesTheGrip()
        detachmentDoesNotForgetTheTile()
        resumesFromTheReleasedTileInsteadOfThePointer()
        samplesCrossedAndAdjacentSlotsThroughReversal()
        reconcilesDistantSlotsAndReflows()
        lateSnapshotsCannotRewindTheDragAndMissedEventsCanCatchUp()
        print("Passed 6 Dock icon drag tests")
    }

    private static func lateSnapshotsCannotRewindTheDragAndMissedEventsCanCatchUp() {
        let origin = CGRect(x: -720, y: 17, width: 34, height: 34)
        let destination = origin.offsetBy(dx: 80, dy: -14)
        let grip = CGPoint(x: 7, y: 25)
        let endPointer = CGPoint(x: destination.minX + grip.x, y: destination.minY + grip.y)
        var drag = DockDragPresentation(frame: destination, pointer: endPointer)
        func unexpectedPointerRead() -> CGPoint { preconditionFailure("Duplicate positions do not need a pointer query") }
        precondition(drag.reconcile(destination, pointer: unexpectedPointerRead()) == destination)
        precondition(drag.reconcile(origin, pointer: endPointer) == destination)
        let returnedPointer = CGPoint(x: origin.minX + grip.x, y: origin.minY + grip.y)
        precondition(drag.reconcile(origin, pointer: returnedPointer) == origin)
        precondition(drag.reconcile(destination, pointer: returnedPointer) == origin)
    }

    private static func samplesCrossedAndAdjacentSlotsThroughReversal() {
        var reads = DockDragGeometryReads(origin: -620)
        precondition(reads.liveRegion(at: 10, tileSize: 34, stableRail: true) == nil)
        reads.include(-708)
        reads.include(-650)
        let span = reads.liveRegion(at: 10.05, tileSize: 34, stableRail: true)!
        precondition(span.contains(-742) && span.contains(-586), "Keep both neighbors and the old path live")
        precondition(!span.contains(-350), "A distant stationary slot can reuse its last frame")
    }

    private static func reconcilesDistantSlotsAndReflows() {
        var reads = DockDragGeometryReads(origin: 200)
        precondition(reads.liveRegion(at: 30, tileSize: 40, stableRail: true) == nil)
        precondition(reads.liveRegion(at: 30.05, tileSize: 40, stableRail: true) != nil)
        precondition(reads.liveRegion(at: 30.21, tileSize: 40, stableRail: true) == nil)
        precondition(reads.liveRegion(at: 30.23, tileSize: 40, stableRail: false) == nil)
    }

    private static func startsFromOneTileAndPreservesTheGrip() {
        let screen = CGRect(x: 0, y: 0, width: 900, height: 600)
        let dock = CGRect(x: 200, y: 0, width: 500, height: 50)
        let frame = CGRect(x: 300, y: 10, width: 34, height: 34)
        let press = CGPoint(x: 304, y: 13)
        var drag = DockIconDrag<String>()

        precondition(!drag.move(to: CGPoint(x: 350, y: 20)))
        precondition(drag.frame(near: dock, on: screen) == nil)
        drag.begin(item: "Finder", frame: frame, at: press)
        precondition(!drag.move(to: CGPoint(x: 307, y: 16)))
        precondition(drag.frame(near: dock, on: screen) == nil)
        precondition(drag.move(to: CGPoint(x: 341, y: 20)))
        precondition(!drag.move(to: CGPoint(x: 351, y: 21)))
        precondition(drag.item == "Finder")
        precondition(drag.frame(near: dock, on: screen) == frame.offsetBy(dx: 47, dy: 8))
    }

    private static func detachmentDoesNotForgetTheTile() {
        let screen = CGRect(x: -1_000, y: -300, width: 800, height: 600)
        let frame = CGRect(x: -988, y: -60, width: 34, height: 34)
        let dock = CGRect(x: screen.minX, y: -150, width: 54, height: 300)
        var drag = DockIconDrag<Int>()

        drag.begin(item: 42, frame: frame, at: CGPoint(x: -980, y: -55))
        drag.move(to: CGPoint(x: -972, y: 40))
        precondition(drag.frame(near: dock, on: screen) == frame.offsetBy(dx: 8, dy: 95))
        drag.move(to: CGPoint(x: -800, y: 40))
        precondition(drag.frame(near: dock, on: screen) == nil && drag.item == 42)
        drag.move(to: CGPoint(x: -1002, y: 5))
        precondition(drag.frame(near: dock, on: screen) == nil && drag.isDragging)
        drag.move(to: CGPoint(x: -976, y: 0))
        precondition(drag.frame(near: dock, on: screen) == frame.offsetBy(dx: 4, dy: 55))
    }

    private static func resumesFromTheReleasedTileInsteadOfThePointer() {
        let frame = CGRect(x: 600, y: 10, width: 34, height: 34)
        var drag = DockIconDrag<String>()
        drag.begin(item: "Mail", frame: frame, at: CGPoint(x: 615, y: 30))
        precondition(drag.end() == nil)
        drag.begin(item: "Mail", frame: frame, at: CGPoint(x: 615, y: 30))
        drag.move(to: CGPoint(x: 800, y: 220))
        precondition(drag.end() == "Mail" && !drag.isDragging && drag.item == nil)
        precondition(!drag.move(to: CGPoint(x: 800, y: 100)))

        var slot = DockIconSlot()
        slot.accept(.init(center: frame.midX, depth: 24, side: 34))
        let released = DockIconSlot.Sample(center: 650, depth: 18, side: 34)
        slot.accept(released)
        precondition(slot.center(for: released, at: 0, retreat: 0, aligned: true,
                                 fullyOnRail: true, reflowing: false, hovering: false) == 650)
        precondition(slot.restingDepth(for: 34) == 18)
    }
}
