import AppKit
import CoreGraphics

final class HighlightOverlayController {
    private var overlayWindow: NSWindow?
    private let highlightView = HighlightNSView()

    // Bar dimensions
    private let barWidth: CGFloat = 32
    private let barHeight: CGFloat = 5
    // Extra window padding for the glow to render
    private let glowPadding: CGFloat = 4

    func show(at axFrame: CGRect, color: NSColor) {
        // Position a pill/bar at the bottom of the AX cell, centered horizontally.
        // The macOS running indicator dot lives in the bottom ~8px of the cell.
        let windowWidth = barWidth + glowPadding * 2
        let windowHeight = barHeight + glowPadding * 2

        let barAX = CGRect(
            x: axFrame.midX - windowWidth / 2,
            y: axFrame.origin.y + axFrame.height - glowPadding - barHeight,
            width: windowWidth,
            height: windowHeight
        )

        let screenFrame = convertAXFrameToScreen(barAX)

        if overlayWindow == nil {
            let window = NSWindow(
                contentRect: screenFrame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1)
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.ignoresMouseEvents = true
            window.collectionBehavior = [.canJoinAllSpaces, .stationary]

            // Inset the view so the pill is centered with room for glow
            let pillView = highlightView
            pillView.frame = NSRect(
                x: glowPadding,
                y: glowPadding,
                width: barWidth,
                height: barHeight
            )
            let container = NSView(frame: NSRect(origin: .zero, size: screenFrame.size))
            container.addSubview(pillView)
            window.contentView = container

            overlayWindow = window
        }

        highlightView.highlightColor = color
        highlightView.needsDisplay = true

        // Resize container and reposition pill on each update
        if let container = overlayWindow?.contentView {
            container.frame = NSRect(origin: .zero, size: screenFrame.size)
            highlightView.frame = NSRect(
                x: glowPadding,
                y: glowPadding,
                width: barWidth,
                height: barHeight
            )
        }

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            overlayWindow?.animator().setFrame(screenFrame, display: true)
        }

        overlayWindow?.orderFront(nil)
    }

    func hide() {
        overlayWindow?.orderOut(nil)
    }

    /// Convert from AX coordinates (top-left origin) to NSScreen coordinates (bottom-left origin).
    private func convertAXFrameToScreen(_ axFrame: CGRect) -> NSRect {
        guard let primaryScreen = NSScreen.screens.first else { return axFrame }
        let screenHeight = primaryScreen.frame.height
        return NSRect(
            x: axFrame.origin.x,
            y: screenHeight - axFrame.origin.y - axFrame.height,
            width: axFrame.width,
            height: axFrame.height
        )
    }
}
