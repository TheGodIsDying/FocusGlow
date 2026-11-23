import CoreGraphics

/// Last pointer-confirmed position of a dragged tile. A Dock snapshot can catch
/// up a missed event, but a delayed snapshot cannot rewind the visible marker.
struct DockDragPresentation {
    private(set) var frame: CGRect
    private let grip: CGPoint

    init(frame: CGRect, pointer: CGPoint) {
        self.frame = frame
        grip = CGPoint(x: pointer.x - frame.minX, y: pointer.y - frame.minY)
    }

    mutating func reconcile(_ snapshot: CGRect, pointer: @autoclosure () -> CGPoint) -> CGRect {
        guard frame != snapshot else { return frame }
        let current = pointer()
        if abs(snapshot.minX + grip.x - current.x) <= 0.5 && abs(snapshot.minY + grip.y - current.y) <= 0.5 {
            frame = snapshot
        }
        return frame
    }
}
