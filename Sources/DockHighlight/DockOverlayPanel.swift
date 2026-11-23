import AppKit

final class DockOverlayPanel: NSPanel {
    private static let normalLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1)
    private static let dragLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.draggingWindow)) + 1)
    private var aboveDragImage = false

    init(railFrame: CGRect) {
        super.init(contentRect: railFrame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = Self.normalLevel
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .stationary, .canJoinAllApplications, .ignoresCycle]
    }

    required init?(coder: NSCoder) { return nil }

    func setAboveDragImage(_ above: Bool) {
        guard aboveDragImage != above else { return }
        aboveDragImage = above
        level = above ? Self.dragLevel : Self.normalLevel
    }

    override func orderOut(_ sender: Any?) {
        setAboveDragImage(false)
        super.orderOut(sender)
    }
}
