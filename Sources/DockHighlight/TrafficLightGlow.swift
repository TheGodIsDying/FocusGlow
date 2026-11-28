import AppKit
import QuartzCore

enum TrafficLight: CaseIterable {
    case close, minimize, zoom

    private var tint: NSColor {
        switch self {
        case .close: return NSColor(srgbRed: 1, green: 0.20, blue: 0.12, alpha: 1)
        case .minimize: return NSColor(srgbRed: 1, green: 0.71, blue: 0.06, alpha: 1)
        case .zoom: return NSColor(srgbRed: 0.12, green: 0.93, blue: 0.34, alpha: 1)
        }
    }

    fileprivate func texture() -> CGImage? {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let size = 96
        guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let hot = tint.blended(withFraction: 0.55, of: .white) ?? tint
        let colors = [hot.withAlphaComponent(0.22), hot.withAlphaComponent(0.32),
                      tint.withAlphaComponent(0.72), tint.withAlphaComponent(0.44),
                      tint.withAlphaComponent(0.12), tint.withAlphaComponent(0)].map(\.cgColor)
        guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray,
                                        locations: [0, 0.25, 0.42, 0.56, 0.79, 1]) else { return nil }
        let center = CGPoint(x: 48, y: 48)
        context.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                                   endCenter: center, endRadius: 48, options: [])
        return context.makeImage()
    }
}

final class TrafficLightGlow {
    private static let fadeInDuration = 0.085
    private static let fadeOutDuration = 0.14
    private var surface: TrafficLightSurface?
    private var panel: NSPanel?
    private var panelTarget: CGWindowID?
    private lazy var layers = Dictionary(uniqueKeysWithValues: TrafficLight.allCases.map { kind in
        let layer = CALayer()
        layer.contents = kind.texture()
        layer.opacity = 0
        return (kind, layer)
    })
    private var targetWindow: CGWindowID?
    private var geometry: [TrafficLight: CGRect] = [:]
    var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
        didSet {
            guard reduceMotion && !oldValue, windowNumber != nil else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (kind, layer) in layers { Self.fade(layer, lit: active == kind, animated: false) }
            CATransaction.commit()
            if active == nil { orderOut() }
        }
    }
    private var active: TrafficLight?
    private var pendingRemoval: DispatchWorkItem?
    private var ordered = false

    private(set) var windowNumber: Int?

    static func screenFrame(for frame: CGRect, primaryTop: CGFloat) -> CGRect {
        let appKit = CGRect(x: frame.minX, y: primaryTop - frame.maxY, width: frame.width, height: frame.height)
        let pad = min(frame.width, frame.height) * 0.68
        return appKit.insetBy(dx: -pad, dy: -pad)
    }

    func show(_ light: TrafficLight, frames: [TrafficLight: CGRect], window: CGWindowID, level: Int) {
        guard frames[light] != nil else { return }
        if targetWindow != window || geometry != frames || !ordered {
            guard let top = NSScreen.screens.first?.frame.maxY else { return }
            if targetWindow != window { hide(immediately: true) }
            let boxes = frames.mapValues { Self.screenFrame(for: $0, primaryTop: top) }
            let region = boxes.values.reduce(CGRect.null) { $0.union($1) }.integral
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            guard let root = placeWindow(in: region, primaryTop: top, above: window, level: level) else {
                CATransaction.commit()
                hide(immediately: true)
                return
            }
            for (kind, layer) in layers {
                if layer.superlayer !== root { root.addSublayer(layer) }
                layer.isHidden = boxes[kind] == nil
                if let box = boxes[kind] { layer.frame = box.offsetBy(dx: -region.minX, dy: -region.minY) }
            }
            CATransaction.commit()
            targetWindow = window
            geometry = frames
        }
        pendingRemoval?.cancel()
        pendingRemoval = nil
        transition(to: light)
    }

    private func placeWindow(in region: CGRect, primaryTop: CGFloat, above target: CGWindowID, level: Int) -> CALayer? {
        if panelTarget != target {
            let display = NSScreen.screens.first { $0.frame.contains(CGPoint(x: region.midX, y: region.midY)) }
            let scale = display?.backingScaleFactor ?? 1
            let quartz = CGRect(x: region.minX, y: primaryTop - region.maxY, width: region.width, height: region.height)
            let windowLevel = Int32(clamping: level)
            if surface?.size != region.size || surface?.scale != scale {
                if surface != nil { orderOut() }
                surface = TrafficLightSurface(frame: quartz, scale: scale, level: windowLevel)
            }
            if let surface, surface.place(at: quartz.origin, level: windowLevel),
               (ordered && windowNumber == Int(surface.window)) || surface.order(above: target) {
                windowNumber = Int(surface.window)
                ordered = true
                return surface.rootLayer
            }
            orderOut()
            surface = nil
            panelTarget = target
        }

        let p = panel ?? makePanel()
        if p.frame != region { p.setFrame(region, display: false) }
        p.level = NSWindow.Level(rawValue: level)
        guard let root = p.contentView?.layer else { return nil }
        if !ordered { p.order(.above, relativeTo: Int(target)) }
        windowNumber = p.windowNumber
        ordered = true
        return root
    }

    func releaseWindow() {
        hide(immediately: true)
        surface = nil
        panel = nil
        panelTarget = nil
        windowNumber = nil
    }

    func hide(immediately: Bool = false) {
        if immediately {
            guard targetWindow != nil || active != nil || ordered else { return }
            active = nil
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for layer in layers.values { layer.removeAllAnimations(); layer.opacity = 0 }
            CATransaction.commit()
            orderOut()
            targetWindow = nil
            panelTarget = nil
            geometry.removeAll()
        } else if active != nil {
            transition(to: nil)
            retireAfterFade()
        }
    }

    private func retireAfterFade() {
        guard ordered, pendingRemoval == nil else { return }
        if reduceMotion { orderOut(); return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.active == nil else { return }
            self.orderOut()
        }
        pendingRemoval = work
        // The artwork reaches zero at 140 ms. A short grace period avoids
        // reordering the window when the pointer crosses a button gap.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fadeOutDuration + 0.08, execute: work)
    }

    private func orderOut() {
        pendingRemoval?.cancel()
        pendingRemoval = nil
        if ordered {
            if let surface { surface.orderOut() } else { panel?.orderOut(nil) }
            ordered = false
        }
    }

    private func transition(to next: TrafficLight?) {
        guard active != next else { return }
        let previous = active
        active = next
        let animated = !reduceMotion
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for kind in [previous, next].compactMap({ $0 }) {
            guard let layer = layers[kind] else { continue }
            Self.fade(layer, lit: kind == next, animated: animated)
        }
        CATransaction.commit()
    }

    // Caller disables implicit actions so only opacity can animate.
    static func fade(_ layer: CALayer, lit: Bool, animated: Bool) {
        let to: Float = lit ? 1 : 0
        guard animated else {
            layer.removeAnimation(forKey: "hover")
            layer.opacity = to
            return
        }
        let from = layer.presentation()?.opacity
            ?? ((layer.animation(forKey: "hover") as? CABasicAnimation)?.fromValue as? NSNumber)?.floatValue
            ?? layer.opacity
        layer.opacity = to
        guard from != to else {
            layer.removeAnimation(forKey: "hover")
            return
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = to
        fade.duration = lit ? fadeInDuration : fadeOutDuration
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(fade, forKey: "hover")
    }

    private func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.acceptsMouseMovedEvents = false
        p.disableCursorRects()
        p.hidesOnDeactivate = false
        p.animationBehavior = .none
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        p.setAccessibilityElement(false)
        let content = NSView()
        content.wantsLayer = true
        content.setAccessibilityElement(false)
        p.contentView = content
        panel = p
        return p
    }
}
