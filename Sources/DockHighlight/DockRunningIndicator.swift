import AppKit

final class DockRunningIndicator: NSView {
    enum Edge {
        case bottom, left, right

        func position(_ segment: CGRect, around icon: CGRect) -> CGRect {
            switch self {
            case .bottom:
                segment.offsetBy(dx: icon.midX, dy: icon.minY - 0.5)
            case .left, .right:
                CGRect(
                    x: (self == .left ? icon.minX - 0.5 : icon.maxX + 0.5) - segment.maxY,
                    y: icon.midY + segment.minX,
                    width: segment.height,
                    height: segment.width
                )
            }
        }
    }

    private enum Slot: Int, CaseIterable {
        case left, innerLeft, center, innerRight, right

        static func visible(for count: Int) -> [Self] {
            switch count {
            case 2: [.left, .right]
            case 3: [.left, .center, .right]
            case 4: [.left, .innerLeft, .innerRight, .right]
            default: [.center]
            }
        }
    }

    private struct Style: Equatable {
        let windowCount: Int?
        let edge: Edge
        let color: NSColor
        let isBeingDragged: Bool
    }

    private static let outline = NSColor(white: 0.12, alpha: 0.72).cgColor
    private var capsules: [Slot: CALayer] = [:]
    private var dragBackdrop: CALayer?
    private var style: Style?
    private var animates = false
    private var lastGeometryBounds: CGRect?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { return nil }

    func update(windowState: DockWindowState, edge: Edge, color: NSColor,
                isBeingDragged: Bool = false, animated: Bool = true) {
        let next = Style(windowCount: windowState.count, edge: edge, color: color, isBeingDragged: isBeingDragged)
        if animates && !animated {
            capsules.values.forEach { $0.removeAllAnimations() }
        }
        animates = animated
        guard style != next else { return }
        let previous = style
        style = next
        let closing = if let before = previous?.windowCount, let after = next.windowCount {
            after < before
        } else {
            false
        }
        applyGeometry(animated: animated && previous?.edge == edge, closing: closing)
    }

    override func layout() {
        super.layout()
        if lastGeometryBounds != bounds { applyGeometry(animated: false) }
    }

    static func segments(for state: DockWindowState, iconSide: CGFloat) -> [CGRect] {
        segments(windowCount: state.count, iconSide: iconSide)
    }

    private static func segments(windowCount: Int?, iconSide: CGFloat) -> [CGRect] {
        guard iconSide > 0 else { return [] }
        let count = min(4, max(1, windowCount ?? 1))
        let length = windowCount == 0 ? min(8, iconSide * 0.21) : min(23, iconSide * 0.68)
        let height = min(4.5, max(2.4, iconSide * 0.12))
        let gap = min(2.35, iconSide * 0.07)
        let width = (length - CGFloat(count - 1) * gap) / CGFloat(count)

        return (0..<count).map {
            CGRect(x: -length / 2 + CGFloat($0) * (width + gap),
                   y: -height / 2, width: width, height: height)
        }
    }

    private func applyGeometry(animated: Bool, closing: Bool = false) {
        guard let style else { return }
        let icon = bounds.insetBy(dx: HighlightNSView.glowPadding, dy: HighlightNSView.glowPadding)
        lastGeometryBounds = bounds
        guard !icon.isEmpty else { return }
        let segments = Self.segments(windowCount: style.windowCount, iconSide: min(icon.width, icon.height))
        let slots = Slot.visible(for: segments.count)
        let fill = style.color.cgColor

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if animated {
            CATransaction.setAnimationDuration(closing ? 0.11 : 0.23)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: closing ? .easeOut : .easeInEaseOut))
        }

        // Keep another tile's bright marker from filling the dragged marker's gaps.
        if style.isBeingDragged && segments.count > 1 {
            let backdrop = dragBackdrop ?? CALayer()
            if dragBackdrop == nil {
                backdrop.backgroundColor = Self.outline.copy(alpha: 1)
                layer?.insertSublayer(backdrop, at: 0)
                dragBackdrop = backdrop
            }
            let span = segments[0].union(segments[segments.count - 1])
            backdrop.frame = style.edge.position(span, around: icon)
            backdrop.cornerRadius = min(span.width, span.height) / 2
        } else {
            dragBackdrop?.removeFromSuperlayer()
            dragBackdrop = nil
        }

        for slot in Slot.allCases {
            let segment = slots.firstIndex(of: slot).map { segments[$0] }
            let existing = capsules[slot]
            guard segment != nil || existing != nil else { continue }
            let capsule = existing ?? makeCapsule(for: slot, edge: style.edge, icon: icon, fill: fill)
            let rect = style.edge.position(segment ?? .zero, around: icon)
            let smallestSide = min(rect.width, rect.height)
            let presentation = animated && existing != nil ? capsule.presentation() : nil

            if let previousFill = capsule.backgroundColor, previousFill != fill {
                let visibleFill: CGColor
                if let presentedFill = presentation?.backgroundColor {
                    visibleFill = presentedFill
                } else if animated,
                          let start = (capsule.animation(forKey: "backgroundColor") as? CABasicAnimation)?.fromValue,
                          CFGetTypeID(start as AnyObject) == CGColor.typeID {
                    visibleFill = (start as! CGColor)
                } else {
                    visibleFill = previousFill
                }
                capsule.removeAnimation(forKey: "backgroundColor")
                capsule.backgroundColor = fill
                if animated && visibleFill != fill {
                    animate(capsule, key: "backgroundColor", from: visibleFill, to: fill)
                }
            }
            set(capsule, presentation, \.position, key: "position",
                to: CGPoint(x: rect.midX, y: rect.midY), animated: animated)
            set(capsule, presentation, \.bounds, key: "bounds",
                to: CGRect(origin: .zero, size: rect.size), animated: animated)
            set(capsule, presentation, \.cornerRadius, key: "cornerRadius",
                to: smallestSide / 2, animated: animated)
            set(capsule, presentation, \.borderWidth, key: "borderWidth",
                to: min(0.75, smallestSide * 0.35), animated: animated)
            set(capsule, presentation, \.opacity, key: "opacity",
                to: segment == nil ? 0 : 1, animated: animated)
        }
    }

    private func makeCapsule(for slot: Slot, edge: Edge, icon: CGRect, fill: CGColor) -> CALayer {
        let capsule = CALayer()
        capsule.position = edge.position(.zero, around: icon).origin
        capsule.backgroundColor = fill
        capsule.borderColor = Self.outline
        capsule.opacity = 0
        layer?.addSublayer(capsule)
        capsules[slot] = capsule
        return capsule
    }

    private func set<Value: Equatable>(
        _ capsule: CALayer, _ presentation: CALayer?,
        _ property: ReferenceWritableKeyPath<CALayer, Value>,
        key: String, to value: Value, animated: Bool
    ) {
        let modelValue = capsule[keyPath: property]
        guard modelValue != value else { return }

        let previousAnimation = animated ? capsule.animation(forKey: key) as? CABasicAnimation : nil
        let visibleValue = presentation?[keyPath: property] ?? (previousAnimation?.fromValue as? Value) ?? modelValue
        capsule.removeAnimation(forKey: key)
        capsule[keyPath: property] = value
        guard animated, visibleValue != value else { return }

        animate(capsule, key: key, from: visibleValue, to: value)
    }

    private func animate(_ capsule: CALayer, key: String, from start: Any, to end: Any) {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = start
        animation.toValue = end
        animation.duration = CATransaction.animationDuration()
        animation.timingFunction = CATransaction.animationTimingFunction()
        capsule.add(animation, forKey: key)
    }
}
