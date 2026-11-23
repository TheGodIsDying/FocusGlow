import AppKit

final class HighlightNSView: NSView {
    static let glowPadding: CGFloat = 22
    static let defaultHighlightColor = NSColor(srgbRed: 1, green: 0.75, blue: 0.04, alpha: 1)

    var highlightColor = defaultHighlightColor {
        didSet {
            if highlightColor != oldValue { invalidateGlow() }
        }
    }

    var appIcon: NSImage? {
        didSet {
            if appIcon !== oldValue {
                iconMask = appIcon?.cgImage(forProposedRect: nil, context: nil, hints: nil)
                invalidateGlow()
            }
        }
    }

    private var iconMask: CGImage?
    private var raster: (size: CGSize, scale: CGFloat, image: CGImage)?

    override var wantsUpdateLayer: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { return nil }

    private func invalidateGlow() {
        raster = nil
        needsDisplay = true
    }

    override func setFrameSize(_ newSize: NSSize) {
        let sizeChanged = newSize != frame.size
        super.setFrameSize(newSize)
        if sizeChanged { invalidateGlow() }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        invalidateGlow()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        invalidateGlow()
    }

    override func updateLayer() {
        guard let layer else { return }
        let size = bounds.size
        let scale = window?.backingScaleFactor ?? layer.contentsScale
        guard size.width > 0, size.height > 0, scale > 0 else { return }
        if raster?.size != size || raster?.scale != scale {
            let width = Int(ceil(size.width * scale))
            let height = Int(ceil(size.height * scale))
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
            drawGlow(in: context)
            guard let image = context.makeImage() else { return }
            raster = (size, scale, image)
        }
        if let raster, (layer.contents as AnyObject?) !== raster.image {
            layer.contentsScale = scale
            layer.contents = raster.image
        }
    }

    private func drawGlow(in context: CGContext) {
        let icon = bounds.insetBy(dx: Self.glowPadding, dy: Self.glowPadding)
        let side = min(icon.width, icon.height)
        guard side > 0 else { return }

        let tint = highlightColor.usingColorSpace(.deviceRGB) ?? Self.defaultHighlightColor
        let light = tint.blended(withFraction: 0.62, of: .white) ?? .white
        let center = CGPoint(x: icon.midX, y: icon.midY)

        let outerRadius = side / 2 + min(side * 0.64, Self.glowPadding)
        drawGlow(
            in: context, center: center, radius: outerRadius,
            colors: [
                tint.withAlphaComponent(0.36), tint.withAlphaComponent(0.67),
                tint.withAlphaComponent(0.42), tint.withAlphaComponent(0.13), tint.withAlphaComponent(0)
            ],
            locations: [0, 0.43, 0.62, 0.83, 1]
        )

        // Light the existing Dock artwork through its alpha mask so details and badges stay visible.
        context.saveGState()
        if let iconMask {
            context.clip(to: icon, mask: iconMask)
        } else {
            context.addPath(CGPath(
                roundedRect: icon, cornerWidth: side * 0.25, cornerHeight: side * 0.25, transform: nil
            ))
            context.clip()
        }
        drawGlow(
            in: context, center: center,
            radius: side * 0.68,
            colors: [light.withAlphaComponent(0.69), light.withAlphaComponent(0.44), tint.withAlphaComponent(0.08)],
            locations: [0, 0.52, 1]
        )
        context.restoreGState()
    }

    private func drawGlow(
        in context: CGContext, center: CGPoint, radius: CGFloat, colors: [NSColor], locations: [CGFloat]
    ) {
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors.map(\.cgColor) as CFArray,
            locations: locations
        ) else { return }

        context.drawRadialGradient(
            gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: []
        )
    }
}
