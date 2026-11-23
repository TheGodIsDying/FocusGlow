import CoreGraphics

/// Keeps the drag image aligned to the original grip point even if the Dock
/// stops publishing the dragged item's accessibility element.
struct DockIconDrag<Item> {
    private struct Press {
        let item: Item
        let frame: CGRect
        let point: CGPoint
    }

    private var press: Press?
    private var pointer = CGPoint.zero
    private(set) var isDragging = false

    var item: Item? { press?.item }

    mutating func begin(item: Item, frame: CGRect, at point: CGPoint) {
        press = Press(item: item, frame: frame, point: point)
        pointer = point
        isDragging = false
    }

    @discardableResult
    mutating func move(to point: CGPoint) -> Bool {
        guard let press else { return false }
        pointer = point
        guard !isDragging, hypot(point.x - press.point.x, point.y - press.point.y) >= 5 else { return false }
        isDragging = true
        return true
    }

    func frame(near dock: CGRect, on screen: CGRect) -> CGRect? {
        guard isDragging, let press, screen.contains(pointer) else { return nil }
        let reach = max(24, min(press.frame.width, press.frame.height))
        guard dock.insetBy(dx: -reach, dy: -reach).contains(pointer) else { return nil }

        return press.frame.offsetBy(dx: pointer.x - press.point.x, dy: pointer.y - press.point.y)
    }

    mutating func end() -> Item? {
        let dragged = isDragging ? press?.item : nil
        self = Self()
        return dragged
    }
}
