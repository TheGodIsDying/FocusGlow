import AppKit

@main
enum DockOverlayPanelTests {
    static func main() {
        _ = NSApplication.shared.setActivationPolicy(.prohibited)
        let frame = CGRect(x: 0, y: 0, width: 256, height: 32)
        let first = DockOverlayPanel(railFrame: frame)
        let second = DockOverlayPanel(railFrame: frame)
        let normal = Int(CGWindowLevelForKey(.mainMenuWindow)) + 1
        let aboveDrag = Int(CGWindowLevelForKey(.draggingWindow)) + 1
        precondition(first.ignoresMouseEvents && first.styleMask.contains(.nonactivatingPanel))
        precondition(first.level.rawValue == normal && second.level.rawValue == normal)

        first.setAboveDragImage(true)
        precondition(first.level.rawValue == aboveDrag && second.level.rawValue == normal)
        first.setAboveDragImage(false)
        precondition(first.level.rawValue == normal)

        first.setAboveDragImage(true)
        first.orderOut(nil)
        second.setAboveDragImage(true)
        precondition(first.level.rawValue == normal && second.level.rawValue == aboveDrag)
        second.orderOut(nil)
        precondition(second.level.rawValue == normal && !first.isVisible && !second.isVisible)
        print("Passed Dock overlay panel drag-level and cleanup tests")
    }
}
