import AppKit
import CoreGraphics

private extension DockRunningIndicator.Edge {
    init(_ icon: DockIconInfo) {
        if icon.dockFrame.width >= icon.dockFrame.height {
            self = .bottom
        } else {
            self = icon.dockFrame.midX < icon.screenFrame.midX ? .left : .right
        }
    }

    func surfaceFrame(on screen: CGRect) -> CGRect {
        let depth: CGFloat = 256
        switch self {
        case .bottom:
            return CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: min(depth, screen.height))
        case .left:
            return CGRect(x: screen.minX, y: screen.minY, width: min(depth, screen.width), height: screen.height)
        case .right:
            let width = min(depth, screen.width)
            return CGRect(x: screen.maxX - width, y: screen.minY, width: width, height: screen.height)
        }
    }

    func exitOrigin(for glow: CGRect, in surface: CGRect) -> CGPoint {
        switch self {
        case .bottom: return CGPoint(x: glow.minX, y: -glow.height)
        case .left: return CGPoint(x: -glow.width, y: glow.minY)
        case .right: return CGPoint(x: surface.width, y: glow.minY)
        }
    }
}

final class HighlightOverlayController {
    private typealias DockEdge = DockRunningIndicator.Edge

    private struct IconStyle: Equatable {
        let active: Bool
        let dragged: Bool
        var windows: DockWindowState
        let edge: DockEdge
        var animated: Bool
    }

    private final class IconHighlight: NSView {
        private let indicator = DockRunningIndicator()
        private var lastRailMove: TimeInterval?
        private var slideEndsAt: TimeInterval = 0
        private(set) var departing = false
        private(set) var style: IconStyle?
        var wasDragged: Bool { style?.dragged == true }
        private var presenceRevision = 0
        private var activeGlow: HighlightNSView?

        override init(frame: CGRect) {
            super.init(frame: frame)
            wantsLayer = true
            indicator.frame = bounds
            indicator.autoresizingMask = [.width, .height]
            indicator.wantsLayer = true
            addSubview(indicator)
        }

        required init?(coder: NSCoder) { return nil }

        func update(_ next: IconStyle, app: NSRunningApplication?, palette: DockHighlightPalette) {
            let active = next.active
            let previous = style
            style = next
            if active && activeGlow == nil {
                let glow = HighlightNSView(frame: bounds)
                glow.autoresizingMask = [.width, .height]
                glow.wantsLayer = true
                glow.alphaValue = 0
                glow.appIcon = app?.icon
                addSubview(glow, positioned: .below, relativeTo: indicator)
                activeGlow = glow
            }
            applyColors(palette)
            let zPosition: CGFloat = next.dragged ? 2 : (active ? 1 : 0)
            if layer?.zPosition != zPosition { layer?.zPosition = zPosition }
            guard previous?.active != active || !next.animated else { return }
            guard let activeGlow else { return }
            guard next.animated else {
                activeGlow.layer?.removeAnimation(forKey: "opacity")
                activeGlow.alphaValue = active ? 1 : 0
                return
            }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = active ? 0.19 : 0.16
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                activeGlow.animator().alphaValue = active ? 1 : 0
            }
        }

        func applyColors(_ palette: DockHighlightPalette) {
            guard let style else { return }
            if style.active { activeGlow?.highlightColor = palette.activeGlow }
            updateIndicator(style, palette: palette)
        }

        func updateWindowCount(_ windows: DockWindowState, palette: DockHighlightPalette, animated: Bool) {
            guard var next = style, next.windows != windows else { return }
            next.windows = windows
            next.animated = animated
            style = next
            updateIndicator(next, palette: palette)
        }

        private func updateIndicator(_ style: IconStyle, palette: DockHighlightPalette) {
            let marker = palette.markerColor(active: style.active, windows: style.windows)
            indicator.update(windowState: style.windows, edge: style.edge, color: marker,
                             isBeingDragged: style.dragged, animated: style.animated)
        }

        func move(to target: CGRect, edge: DockEdge, now: TimeInterval, animated: Bool) {
            let old = frame
            if !animated {
                if slideEndsAt != 0 { layer?.removeAnimation(forKey: "slot") }
                slideEndsAt = 0
                lastRailMove = nil
                if old != target { place(at: target) }
                return
            }
            guard old != target else { return }
            let horizontal = edge == .bottom
            let delta = horizontal ? target.midX - old.midX : target.midY - old.midY
            let depthChange = horizontal ? target.midY - old.midY : target.midX - old.midX
            let lastMove = lastRailMove
            if abs(delta) > 0.01 { lastRailMove = now }
            let key = horizontal ? "transform.translation.x" : "transform.translation.y"
            let layer = self.layer
            let interrupted = now < slideEndsAt
            let offset = interrupted ? (layer?.presentation()?.value(forKeyPath: key) as? NSNumber)?.doubleValue ?? 0 : 0
            place(at: target)
            if interrupted {
                layer?.removeAnimation(forKey: "slot")
                slideEndsAt = 0
            }

            // Intermediate Dock samples already describe its animation. Ease an
            // isolated slot jump, and resume exact tracking on the next live sample.
            let afterPause = lastMove.map { now - $0 > 0.09 } ?? true
            let iconSide = target.width - 2 * HighlightNSView.glowPadding
            guard let layer, old.size == target.size, abs(depthChange) <= 1, abs(delta) >= 2,
                  afterPause || (interrupted && abs(delta) >= iconSide / 3) else { return }
            let slide = CABasicAnimation(keyPath: key)
            slide.fromValue = offset - delta
            slide.toValue = 0
            slide.duration = 0.13
            slide.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(slide, forKey: "slot")
            slideEndsAt = now + slide.duration
        }

        func setPresent(_ present: Bool, edge: DockEdge, animated: Bool, newlyAdded: Bool = false,
                        completion: (() -> Void)? = nil) {
            departing = !present
            presenceRevision += 1
            let revision = presenceRevision
            let opacity: Float = present ? 1 : 0
            let scale: CGFloat = present ? 1 : 0.12
            let scaleKey = edge == .bottom ? "transform.scale.x" : "transform.scale.y"
            guard let layer, let marker = indicator.layer else { completion?(); return }
            let fromOpacity = newlyAdded ? 0 : layer.presentation()?.opacity ?? layer.opacity
            let fromScale = newlyAdded ? 0.12 : (marker.presentation()?.value(forKeyPath: scaleKey) as? NSNumber)?.doubleValue ?? 1
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.removeAnimation(forKey: "presence")
            marker.removeAnimation(forKey: "presence")
            alphaValue = CGFloat(opacity)
            if present { marker.transform = CATransform3DIdentity }
            else { marker.setValue(scale, forKeyPath: scaleKey) }
            if animated {
                if let completion {
                    CATransaction.setCompletionBlock { [weak self] in
                        if self?.presenceRevision == revision { completion() }
                    }
                }
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = fromOpacity
                fade.toValue = opacity
                fade.duration = present ? 0.15 : 0.11
                fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                layer.add(fade, forKey: "presence")
                let grow = CABasicAnimation(keyPath: scaleKey)
                grow.fromValue = fromScale
                grow.toValue = scale
                grow.duration = fade.duration
                grow.timingFunction = fade.timingFunction
                marker.add(grow, forKey: "presence")
            }
            CATransaction.commit()
            if !animated { completion?() }
        }

        private func place(at target: CGRect) {
            if frame.size == target.size { setFrameOrigin(target.origin) }
            else { frame = target }
        }
    }

    private struct RailSurface {
        let window: DockOverlayPanel
        let content: NSView
        let frame: CGRect
        let edge: DockEdge

        func localGlowFrame(_ icon: CGRect) -> CGRect {
            let padding = HighlightNSView.glowPadding
            return icon.insetBy(dx: -padding, dy: -padding).offsetBy(dx: -frame.minX, dy: -frame.minY)
        }
    }

    private struct Surface {
        let frame: CGRect
        var resumeAt: TimeInterval = 0
        var confirmedMembership = false
        var awaitingBounds = true
        var checkBoundsAt: TimeInterval = 0
        var checkMembershipAt: TimeInterval = 0
    }

    var reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private var rail: RailSurface?
    private var icons: [DockItemID: IconHighlight] = [:]
    private var sinkingRail: RailSurface?
    private var parkedRail: RailSurface?
    private var parkedExpiry: DispatchWorkItem?
    private var surfaces: [NSWindow: Surface] = [:]
    private let overlaySpace = DockOverlaySpace()
    var palette = DockHighlightPalette.defaults {
        didSet {
            guard oldValue != palette else { return }
            for view in icons.values where !view.departing { view.applyColors(palette) }
        }
    }
    private var pointerDrag: (id: DockItemID, screen: CGRect, placement: DockDragPresentation)?

    func updateWindowCount(_ windows: DockWindowState, for id: DockItemID) -> Bool {
        guard let rail, rail.window.isVisible, rail.window.contentView?.layer?.isHidden != true,
              let view = icons[id], !view.departing, view.window === rail.window else { return false }
        view.updateWindowCount(windows, palette: palette, animated: !reduceMotion)
        return true
    }

    func followDraggedIcon(_ id: DockItemID, to icon: CGRect, on screen: CGRect, pointer: CGPoint) {
        pointerDrag = (id, screen, DockDragPresentation(frame: icon, pointer: pointer))
        guard let rail, rail.edge.surfaceFrame(on: screen) == rail.frame, let view = icons[id], !view.departing else { return }
        let frame = rail.localGlowFrame(icon)
        if view.frame != frame || !view.wasDragged {
            view.move(to: frame, edge: rail.edge, now: 0, animated: false)
        }
    }

    func alreadyPlacedDraggedIcon(_ id: DockItemID, at frame: CGRect, on screen: CGRect) -> Bool {
        guard let rail, let surface = surfaces[rail.window], !surface.awaitingBounds, surface.resumeAt == 0,
              let view = icons[id], view.wasDragged, !view.departing else { return false }
        return rail.edge.surfaceFrame(on: screen) == rail.frame && view.frame == rail.localGlowFrame(frame)
    }

    func endPointerDrag() { pointerDrag = nil }

    private func frameForDisplay(_ item: RunningDockIcon) -> CGRect {
        let frame = item.icon.frame
        guard item.isBeingDragged, pointerDrag?.id == item.id, pointerDrag?.screen == item.icon.screenFrame else { return frame }
        return pointerDrag?.placement.reconcile(frame, pointer: NSEvent.mouseLocation) ?? frame
    }

    func show(_ items: [RunningDockIcon], activePID: pid_t?) {
        guard let first = items.first else { return }
        let edge = DockEdge(first.icon)
        let frame = edge.surfaceFrame(on: first.icon.screenFrame)
        let handoff = rail?.frame != frame || rail?.edge != edge
        if handoff {
            let reusable = takeParked(frame: frame, edge: edge)
            if let rail { park(rail) }
            if let sinkingRail {
                self.sinkingRail = nil
                removeSurface(sinkingRail.window)
            }
            rail = reusable ?? makeSurface(frame: frame, edge: edge)
        }
        guard let rail else { return }

        // A new physical rail is already at its destination. Only changes within
        // an existing rail should interpolate between slots or fade into view.
        let animate = !reduceMotion && !handoff
        let now = ProcessInfo.processInfo.systemUptime
        let visibleIDs = Set(items.map(\.id))
        for (id, view) in icons where !visibleIDs.contains(id) && (handoff || !view.departing) {
            view.setPresent(false, edge: edge, animated: animate && !view.wasDragged) { [weak self, weak view] in
                guard let self, let view, self.icons[id] === view else { return }
                self.icons.removeValue(forKey: id)
                view.removeFromSuperview()
            }
        }

        let activeID = activePID.map(DockItemID.process)
        var draggingForegroundIcon = false
        for item in items {
            let glowFrame = rail.localGlowFrame(frameForDisplay(item))
            let view: IconHighlight
            let existing = icons[item.id]
            if let existing {
                view = existing
                if handoff { rail.content.addSubview(view) }
                if view.frame != glowFrame || handoff || item.isBeingDragged != view.wasDragged ||
                    (!animate && view.style?.animated == true) {
                    view.move(to: glowFrame, edge: edge, now: now,
                              animated: animate && !item.isBeingDragged && !view.wasDragged)
                }
            } else {
                view = IconHighlight(frame: glowFrame)
                rail.content.addSubview(view)
                icons[item.id] = view
            }
            let active = item.id == activeID
            if active && item.isBeingDragged { draggingForegroundIcon = true }
            let style = IconStyle(active: active, dragged: item.isBeingDragged,
                                  windows: item.windowState, edge: edge, animated: animate)
            if handoff || view.style != style { view.update(style, app: item.app, palette: palette) }
            if handoff || existing == nil || view.departing {
                view.setPresent(true, edge: edge, animated: animate, newlyAdded: existing == nil)
            }
        }
        rail.window.setAboveDragImage(draggingForegroundIcon)
        if handoff { present(rail) }
    }

    private func makeSurface(frame: CGRect, edge: DockEdge) -> RailSurface {
        let window = DockOverlayPanel(railFrame: frame)
        let surface = NSView(frame: CGRect(origin: .zero, size: frame.size))
        surface.wantsLayer = true
        surface.layer?.masksToBounds = true
        let content = NSView(frame: surface.bounds)
        content.wantsLayer = true
        surface.addSubview(content)
        window.contentView = surface
        return RailSurface(window: window, content: content, frame: frame, edge: edge)
    }

    private func present(_ rail: RailSurface) {
        let window = rail.window
        if window.frame != rail.frame { window.setFrame(rail.frame, display: false) }
        window.contentView?.layer?.removeAnimation(forKey: "space-return")
        rail.content.setFrameOrigin(.zero)
        window.alphaValue = 1
        window.orderFrontRegardless()
        surfaces[window] = Surface(frame: rail.frame)
        if window.windowNumber > 0, let overlaySpace {
            let windowID = CGWindowID(window.windowNumber)
            overlaySpace.add(windowID: windowID)
        }
        _ = updateSurfaceVisibility(fastCheck: true)
    }

    var requiresFrequentVisibilityChecks: Bool {
        surfaces.values.contains { !$0.confirmedMembership || $0.awaitingBounds || $0.resumeAt != 0 }
    }

    func updateSurfaceVisibility(fastCheck: Bool = false) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        var isMoving = false
        for (window, var surface) in surfaces {
            if !fastCheck && surface.confirmedMembership && now < surface.checkBoundsAt { continue }
            guard window.windowNumber > 0, let layer = window.contentView?.layer,
                  let primary = NSScreen.screens.first else { continue }
            let id = CGWindowID(window.windowNumber)
            let presented = Self.presentedBounds(of: id)
            // A newly ordered panel may have no WindowServer bounds until its first
            // commit. Reveal on its first correct bounds without a Space-swipe cooldown.
            if surface.awaitingBounds && presented == nil {
                layer.isHidden = true
                isMoving = true
                continue
            }
            let initialPlacement = surface.awaitingBounds
            surface.awaitingBounds = false
            let atRest = presented.map {
                abs(surface.frame.minX - $0.minX) <= 2 &&
                    abs(primary.frame.maxY - surface.frame.maxY - $0.minY) <= 2
            } ?? false

            // The compositor can move the surface during interactive Spaces swipes.
            // Suppress the contents until it has returned to the physical Dock edge.
            if !atRest {
                surface.resumeAt = now + 0.12
                if presented != nil { surface.confirmedMembership = false }
            } else if !surface.confirmedMembership, let overlaySpace, now >= surface.checkMembershipAt {
                // Assignment is asynchronous and a swipe can invalidate an
                // earlier confirmation. Retry once the panel is back on its rail.
                surface.confirmedMembership = overlaySpace.contains(windowID: id)
                surface.checkMembershipAt = now + 1
            }
            let hidden = now < surface.resumeAt
            if !hidden { surface.resumeAt = 0 }
            surface.checkBoundsAt = hidden ? now : now + 1
            surfaces[window] = surface
            if hidden != layer.isHidden {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.isHidden = hidden
                if !hidden && !initialPlacement && !reduceMotion {
                    let fade = CABasicAnimation(keyPath: "opacity")
                    fade.fromValue = 0
                    fade.toValue = 1
                    fade.duration = 0.12
                    layer.add(fade, forKey: "space-return")
                }
                CATransaction.commit()
            }
            isMoving = isMoving || hidden
        }
        return isMoving
    }

    private static func presentedBounds(of id: CGWindowID) -> CGRect? {
        // The compositor gives us this panel's ID. Read just its descriptor.
        guard let ids = CFArrayCreateMutable(nil, 1, nil) else { return nil }
        CFArrayAppendValue(ids, UnsafeRawPointer(bitPattern: UInt(id)))
        guard let rows = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]],
              let rect = rows.first?[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: rect)
    }

    func sinkIntoDock() {
        endPointerDrag()
        guard let rail else { return }
        rail.window.setAboveDragImage(false)
        self.rail = nil
        if reduceMotion {
            park(rail)
            icons.removeAll()
            return
        }
        let occupied = icons.values.reduce(CGRect.null) { $0.union($1.frame) }
        let window = rail.window
        sinkingRail = rail
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.18
            context.allowsImplicitAnimation = true
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            if !occupied.isNull {
                let exit = rail.edge.exitOrigin(for: occupied, in: rail.frame)
                rail.content.animator().setFrameOrigin(
                    CGPoint(x: exit.x - occupied.minX, y: exit.y - occupied.minY)
                )
            }
            window.animator().alphaValue = 0
        }, completionHandler: { [weak self, weak window] in
            guard let self, let window, let sinking = self.sinkingRail, sinking.window === window else { return }
            self.sinkingRail = nil
            self.park(sinking)
            self.icons.removeAll()
        })
    }

    // Keep at most the last verified panel for a quick return to its display.
    // Ordered-out panels carry no markers and do not participate in the watchdog.
    private func park(_ rail: RailSurface) {
        let verified = surfaces[rail.window]?.confirmedMembership == true
        removeSurface(rail.window)
        guard verified, NSScreen.screens.contains(where: { rail.edge.surfaceFrame(on: $0.frame) == rail.frame }) else { return }
        rail.content.subviews.forEach { $0.removeFromSuperview() }
        clearParked()
        parkedRail = rail
        let expiry = DispatchWorkItem { [weak self] in self?.clearParked() }
        parkedExpiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: expiry)
    }

    private func takeParked(frame: CGRect, edge: DockEdge) -> RailSurface? {
        guard let parkedRail, parkedRail.frame == frame, parkedRail.edge == edge else { return nil }
        clearParked()
        return parkedRail
    }

    private func clearParked() {
        parkedExpiry?.cancel()
        parkedExpiry = nil
        parkedRail = nil
    }

    func hide() {
        endPointerDrag()
        if let rail { removeSurface(rail.window) }
        rail = nil
        icons.removeAll()
        if let sinkingRail { removeSurface(sinkingRail.window) }
        sinkingRail = nil
        clearParked()
    }

    func shutDown() {
        hide()
        overlaySpace?.close()
    }

    private func removeSurface(_ window: NSWindow) {
        window.orderOut(nil)
        surfaces.removeValue(forKey: window)
    }
}
