import CoreGraphics
import Foundation

/// The Dock shuffles the tiles between the source slot and the pointer. Keep
/// every crossed slot in the live region through reversals and settling.
struct DockDragGeometryReads {
    private var swept: ClosedRange<CGFloat>
    private var nextFullRead: TimeInterval = 0

    init(origin: CGFloat) {
        swept = origin...origin
    }

    mutating func include(_ point: CGFloat) {
        if point < swept.lowerBound { swept = point...swept.upperBound }
        else if point > swept.upperBound { swept = swept.lowerBound...point }
    }

    mutating func liveRegion(at now: TimeInterval, tileSize: CGFloat, stableRail: Bool) -> ClosedRange<CGFloat>? {
        // A full pass also catches independent movement outside the drag path.
        guard stableRail, now < nextFullRead else {
            nextFullRead = now + 0.20
            return nil
        }
        // Adjacent tiles may already be making room as the pointer approaches.
        return (swept.lowerBound - tileSize * 1.5)...(swept.upperBound + tileSize * 1.5)
    }
}
