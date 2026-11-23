import CoreGraphics
import Foundation

/// A pointer at another screen's Dock edge is evidence of user intent. The
/// actual handoff still requires a visible, centered AX Dock on that screen.
struct DockDisplayHandoff {
    private var edgeScreen: CGRect?
    private var target: CGRect?
    private var fastUntil: TimeInterval = 0

    mutating func observe(edgeOf screen: CGRect?, at now: TimeInterval) {
        if let screen, screen != edgeScreen {
            target = screen
            fastUntil = now + 1.2
        }
        edgeScreen = screen
    }

    func isProbing(at now: TimeInterval) -> Bool {
        target != nil && now < fastUntil
    }

    func confirms(_ screen: CGRect, at now: TimeInterval) -> Bool {
        target == screen && (edgeScreen == screen || isProbing(at: now))
    }
}
