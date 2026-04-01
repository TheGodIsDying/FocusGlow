import AppKit

final class HighlightNSView: NSView {
    var highlightColor: NSColor = .cyan {
        didSet { needsDisplay = true }
    }

    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Draw a pill/capsule shape filling the view
        let pill = bounds.insetBy(dx: 0.5, dy: 0.5)
        let cornerRadius = pill.height / 2
        let path = CGPath(roundedRect: pill, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

        // Soft glow behind
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 3, color: highlightColor.withAlphaComponent(0.7).cgColor)
        ctx.setFillColor(highlightColor.withAlphaComponent(0.95).cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
    }
}
