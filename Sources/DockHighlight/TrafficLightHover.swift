import AppKit
import ApplicationServices

/// AX uses Quartz screen coordinates, including for displays above or to the left of the primary.
private struct TitlebarLayout {
    var window: AXUIElement
    var id: CGWindowID
    var pid: pid_t
    var level: Int
    var bounds: CGRect
    var buttons: [TrafficLight: AXUIElement]
    var frames: [TrafficLight: CGRect]
    var buttonArea: CGRect

    func candidate(at point: CGPoint) -> TrafficLight? {
        TrafficLight.allCases.first { frames[$0]?.contains(point) == true }
    }

    static func discover(in hint: TrafficLightWindowHint, app: AXUIElement, at point: CGPoint) -> (Self?, TrafficLight?) {
        // Read the window's published controls without hit-testing its web or
        // document content. Nonstandard controls still get the normal hit check.
        AXUIElementSetMessagingTimeout(app, 0.08)
        var value: CFTypeRef?
        if AccessibilityWindowID.isAvailable,
           AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
           let windows = value as? [AXUIElement],
           let window = windows.first(where: { AccessibilityWindowID.of($0) == hint.id }),
           let layout = read(window, eventID: hint.id) {
            guard layout.candidate(at: point) != nil else { return (layout, nil) }
            return resolve(at: point, app: app, eventID: hint.id, cached: layout)
        }
        return resolve(at: point, app: app, eventID: hint.id, cached: nil)
    }

    static func resolve(at point: CGPoint, app: AXUIElement, eventID: CGWindowID, cached: Self?) -> (Self?, TrafficLight?) {
        AXUIElementSetMessagingTimeout(app, 0.08)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success,
              let hit else { return (cached, nil) }
        AXUIElementSetMessagingTimeout(hit, 0.08)
        let layout: Self
        if let cached, eventID == cached.id {
            layout = cached
        } else {
            var value: CFTypeRef?
            let window: AXUIElement
            if AXUIElementCopyAttributeValue(hit, kAXWindowAttribute as CFString, &value) == .success,
               let value, CFGetTypeID(value) == AXUIElementGetTypeID() {
                window = value as! AXUIElement
            } else {
                guard AXUIElementCopyAttributeValue(hit, kAXRoleAttribute as CFString, &value) == .success,
                      value as? String == kAXWindowRole else { return (nil, nil) }
                window = hit
            }
            if let cached, CFEqual(cached.window, window) { layout = cached }
            else {
                guard let found = read(window, eventID: eventID) else { return (nil, nil) }
                layout = found
            }
        }
        guard let kind = layout.candidate(at: point), let button = layout.buttons[kind] else { return (layout, nil) }
        var element = hit
        for _ in 0..<3 {
            if CFEqual(element, button) { return (layout, kind) }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &parent) == .success,
                  let parent, CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            element = parent as! AXUIElement
        }
        return (layout, nil)
    }

    private static func read(_ window: AXUIElement, eventID: CGWindowID) -> Self? {
        AXUIElementSetMessagingTimeout(window, 0.08)
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success, let bounds = frame(of: window) else { return nil }
        let id = AccessibilityWindowID.of(window) ?? eventID
        guard id != 0 else { return nil }
        var result: CFArray?
        let keys = [kAXCloseButtonAttribute, kAXMinimizeButtonAttribute, kAXZoomButtonAttribute, "AXFullScreenButton"]
        guard AXUIElementCopyMultipleAttributeValues(window, keys as CFArray, [], &result) == .success,
              let fields = result as? [AnyObject], fields.count == keys.count else { return nil }
        var buttons: [TrafficLight: AXUIElement] = [:]
        var frames: [TrafficLight: CGRect] = [:]
        for (kind, ref) in zip([TrafficLight.close, .minimize, .zoom, .zoom], fields) where buttons[kind] == nil {
            guard CFGetTypeID(ref) == AXUIElementGetTypeID() else { continue }
            let button = ref as! AXUIElement
            AXUIElementSetMessagingTimeout(button, 0.08)
            guard let rect = frame(of: button), !rect.isEmpty else { continue }
            buttons[kind] = button
            frames[kind] = rect
        }
        let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]]
        let level = info?.first?[kCGWindowLayer as String] as? Int ?? 0
        return Self(window: window, id: id, pid: pid, level: level, bounds: bounds, buttons: buttons, frames: frames,
                    buttonArea: frames.values.reduce(CGRect.null) { $0.union($1) })
    }

    private static func frame(of element: AXUIElement) -> CGRect? {
        var values: CFArray?
        let keys = [kAXPositionAttribute, kAXSizeAttribute] as CFArray
        guard AXUIElementCopyMultipleAttributeValues(element, keys, [], &values) == .success,
              let fields = values as? [AnyObject], fields.count == 2,
              CFGetTypeID(fields[0]) == AXValueGetTypeID(), CFGetTypeID(fields[1]) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(fields[0] as! AXValue, .cgPoint, &point),
              AXValueGetValue(fields[1] as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }
}

struct TrafficLightWindowHint {
    let id: CGWindowID
    let pid: pid_t
    let level: Int
    let bounds: CGRect
    let expiresAt: TimeInterval

    func isCurrent(for id: CGWindowID, at now: TimeInterval) -> Bool {
        self.id == id && now < expiresAt
    }

    static func nearControls(_ point: CGPoint, in bounds: CGRect) -> Bool {
        CGRect(x: bounds.minX, y: bounds.minY, width: min(150, bounds.width),
               height: min(64, bounds.height)).contains(point)
    }

    func excludes(_ point: CGPoint) -> Bool {
        // A point outside the reported window may indicate a move, a sheet
        // or a mismatched event window. Let AX resolve those cases.
        bounds.contains(point) && !Self.nearControls(point, in: bounds)
    }

    var mayHaveTitlebar: Bool { level >= 0 && level < Int(CGWindowLevelForKey(.dockWindow)) }

    // A system-wide hit test can synchronously enter our own AppKit views on the hover worker.
    var externalApplication: AXUIElement? {
        guard pid > 0, pid != ProcessInfo.processInfo.processIdentifier else { return nil }
        return AXUIElementCreateApplication(pid)
    }

    static func read(for id: CGWindowID) -> Self? {
        guard id != 0, let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
              let row = info.first, (row[kCGWindowNumber as String] as? NSNumber)?.uint32Value == id,
              let pid = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let level = row[kCGWindowLayer as String] as? Int,
              let rect = row[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: rect), !bounds.isEmpty else { return nil }
        return Self(id: id, pid: pid, level: level, bounds: bounds, expiresAt: ProcessInfo.processInfo.systemUptime + 1)
    }
}

enum TrafficLightHitState {
    case untested
    case confirmed(TrafficLight)
    case missed(TrafficLight, at: CGPoint)

    func isCurrent(for candidate: TrafficLight?, at point: CGPoint) -> Bool {
        switch self {
        case .untested:
            return candidate == nil
        case .confirmed(let button):
            return candidate == button
        case .missed(let button, let testedPoint):
            // A button's AX frame can include an edge that hit-tests as its titlebar.
            return candidate == button && point == testedPoint
        }
    }
}

final class TrafficLightHover {
    var onPointerMove: ((CGPoint) -> Void)?
    private static let verificationLifetime: TimeInterval = 0.6
    private let worker = DispatchQueue(label: "FocusGlow.titlebar", qos: .userInitiated)
    private let glow = TrafficLightGlow()
    private var enabled = false
    private var pointerTap: CFMachPort?
    private var trackingTimer: Timer?
    private var stillSamples = 0
    private var tapSource: CFRunLoopSource?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var observer: AXObserver?
    private var observedWindow: AXUIElement?
    private var point = CGPoint.zero
    private var eventID: CGWindowID = 0
    private var layout: TitlebarLayout?
    private var windowHint: TrafficLightWindowHint?
    private var scheduledLayoutDiscovery = false
    private var hitState = TrafficLightHitState.untested
    private var verifiedGroupUntil: TimeInterval = 0
    private var retryAfter: TimeInterval = 0
    private var revision = 0
    private var reading = false
    private var pressed = false

    deinit { setEnabled(false) }

    func setReduceMotion(_ value: Bool) { glow.reduceMotion = value }

    func setEnabled(_ value: Bool) {
        guard enabled != value else { return }
        enabled = value
        if value {
            let hasTap = installPointerTap()
            var mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                                .otherMouseDown, .otherMouseUp]
            if !hasTap { mask.insert(.mouseMoved) }
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] in self?.handle($0) }
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
                self?.handle(event)
                return event
            }
        } else {
            stopTrackingGroup()
            if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
            if let pointerTap { CFMachPortInvalidate(pointerTap) }
            self.tapSource = nil
            self.pointerTap = nil
            if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
            if let localMonitor { NSEvent.removeMonitor(localMonitor) }
            globalMonitor = nil
            localMonitor = nil
        }
        refresh()
        if !value { glow.releaseWindow() }
    }

    private func installPointerTap() -> Bool {
        let mask = CGEventMask(1) << CGEventType.mouseMoved.rawValue
        guard let tap = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap, place: .tailAppendEventTap,
                                          options: .listenOnly, eventsOfInterest: mask, callback: { _, type, cg, context in
            if let context {
                let hover = Unmanaged<TrafficLightHover>.fromOpaque(context).takeUnretainedValue()
                if type == .mouseMoved {
                    hover.moved(cg)
                } else if (type == .tapDisabledByTimeout || type == .tapDisabledByUserInput),
                          hover.enabled, hover.trackingTimer == nil, let tap = hover.pointerTap {
                    CGEvent.tapEnable(tap: tap, enable: true)
                }
            }
            return Unmanaged.passUnretained(cg)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return false }
        pointerTap = tap
        tapSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    // While the pointer traverses the known button group, only its latest
    // location per frame matters. Avoid a WindowServer event delivery for every move.
    private func startTrackingGroup() {
        guard let tap = pointerTap, trackingTimer == nil,
              let top = NSScreen.screens.first?.frame.maxY else { return }
        stillSamples = 0
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.sampleGroup(primaryTop: top) }
        timer.tolerance = 0.001
        trackingTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        CGEvent.tapEnable(tap: tap, enable: false)
    }

    private func stopTrackingGroup() {
        guard let timer = trackingTimer else { return }
        timer.invalidate()
        trackingTimer = nil
        if enabled, let tap = pointerTap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    private func sampleGroup(primaryTop: CGFloat) {
        let mouse = NSEvent.mouseLocation
        let next = CGPoint(x: mouse.x, y: primaryTop - mouse.y)
        if next == point {
            stillSamples += 1
            guard stillSamples >= 3 else { return }
            // Re-arm first so a move concurrent with the last sample is not lost.
            stopTrackingGroup()
            let latest = NSEvent.mouseLocation
            if latest != mouse {
                updatePoint(CGPoint(x: latest.x, y: primaryTop - latest.y), window: windowAt(latest))
            }
            return
        }
        stillSamples = 0
        guard let layout, layout.buttonArea.contains(next) else {
            stopTrackingGroup()
            updatePoint(next, window: windowAt(mouse))
            return
        }
        let hit = layout.candidate(at: next)
        if hitState.isCurrent(for: hit, at: next) {
            point = next
            return
        }
        let id = hit == nil ? eventID : windowAt(mouse)
        if id != 0 && id != layout.id { stopTrackingGroup() }
        updatePoint(next, window: id)
    }

    private func windowAt(_ point: CGPoint) -> CGWindowID {
        var number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        if number != 0 && number == glow.windowNumber {
            number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: number)
        }
        return CGWindowID(clamping: number)
    }

    func refresh() {
        invalidate()
        guard enabled, let cursor = CGEvent(source: nil) else { return }
        point = cursor.location
        eventID = windowAt(NSEvent.mouseLocation)
        pressed = NSEvent.pressedMouseButtons != 0
        evaluate()
    }

    private func invalidate() {
        stopTrackingGroup()
        revision += 1
        layout = nil
        windowHint = nil
        scheduledLayoutDiscovery = false
        retryAfter = 0
        verifiedGroupUntil = 0
        hitState = .untested
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        observedWindow = nil
        glow.hide(immediately: true)
    }

    private func handle(_ event: NSEvent) {
        guard enabled else { return }
        switch event.type {
        case .mouseMoved:
            if let cg = event.cgEvent { moved(cg) }
        case .leftMouseUp, .rightMouseUp, .otherMouseUp: refresh()
        default: pressed = true; invalidate()
        }
    }

    private func moved(_ cg: CGEvent) {
        guard enabled, trackingTimer == nil else { return }
        if pressed { guard NSEvent.pressedMouseButtons == 0 else { return }; pressed = false }
        let id = CGWindowID(truncatingIfNeeded: cg.getIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent))
        let window = id == 0 ? windowAt(NSEvent.mouseLocation) : id
        updatePoint(cg.location, window: window)
    }

    private func updatePoint(_ location: CGPoint, window next: CGWindowID) {
        onPointerMove?(location)
        let changed = next != 0 && Int(next) != glow.windowNumber && next != eventID && next != layout?.id
        if changed || (next == 0 && layout?.bounds.contains(location) == false) { invalidate() }
        if Int(next) != glow.windowNumber { eventID = next }
        point = location
        evaluate()
        if trackingTimer == nil, let layout, layout.buttonArea.contains(point), verifiedGroupUntil > 0 {
            startTrackingGroup()
        }
    }

    private func evaluate(discoverLayout: Bool = false) {
        guard enabled, !pressed else { return }
        let candidate = layout?.candidate(at: point)
        if candidate == nil {
            hitState = .untested
            glow.hide()
            if layout?.buttonArea.contains(point) != true { verifiedGroupUntil = 0 }
        }
        guard !reading else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if let layout {
            if candidate == nil {
                // An auto-hiding fullscreen toolbar can appear without a resize.
                let inTitlebar = TrafficLightWindowHint.nearControls(point, in: layout.bounds)
                let knownGap = now < verifiedGroupUntil + 0.4 && layout.buttonArea.contains(point)
                guard !knownGap, inTitlebar, now >= retryAfter else { return }
                self.layout = nil
            } else if let candidate {
                if hitState.isCurrent(for: candidate, at: point) { return }
                // A verified title bar and the same event target let a fast sweep
                // across neighboring buttons use just their cached rectangles.
                if eventID == layout.id && now < verifiedGroupUntil {
                    // The event or window hit-test confirmed the target under this
                    // button. Keep a continuous sweep out of the asynchronous AX path.
                    verifiedGroupUntil = now + Self.verificationLifetime
                    hitState = .confirmed(candidate)
                    glow.show(candidate, frames: layout.frames, window: layout.id, level: layout.level)
                    return
                }
            }
        } else if now < retryAfter { return }

        let location = point, id = eventID, epoch = revision, cached = layout
        let hint = windowHint.flatMap { $0.isCurrent(for: id, at: now) ? $0 : nil }
        if !discoverLayout, cached == nil, let hint, hint.excludes(location) {
            // A custom titlebar can place its AX controls outside the usual
            // corner. Discover that layout once if the pointer stays in this
            // window. Passing through several content windows costs no AX hits.
            if hint.mayHaveTitlebar && !scheduledLayoutDiscovery {
                scheduledLayoutDiscovery = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                    guard let self, self.revision == epoch, self.layout == nil else { return }
                    self.evaluate(discoverLayout: true)
                }
            }
            return
        }
        reading = true
        worker.async { [weak self] in
            let bounds = hint ?? TrafficLightWindowHint.read(for: id)
            let skipAX = cached == nil && !discoverLayout && bounds?.excludes(location) == true
            let (found, hit): (TitlebarLayout?, TrafficLight?)
            if !skipAX, let bounds, let app = bounds.externalApplication {
                if discoverLayout {
                    (found, hit) = TitlebarLayout.discover(in: bounds, app: app, at: location)
                } else {
                    let previous = cached?.pid == bounds.pid ? cached : nil
                    (found, hit) = TitlebarLayout.resolve(at: location, app: app, eventID: id, cached: previous)
                }
            } else {
                (found, hit) = (nil, nil)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading = false
                guard self.enabled, self.revision == epoch else { self.evaluate(); return }
                self.windowHint = bounds
                if skipAX {
                    // The pointer may have entered the button group while its
                    // window bounds were being read. Check the latest point now.
                    self.evaluate()
                    return
                }
                self.layout = found
                let now = ProcessInfo.processInfo.systemUptime
                self.retryAfter = now + 0.4
                if let found { self.observe(found) }
                self.hitState = .untested
                if let found, let hit, found.buttonArea.contains(self.point) {
                    // A move can cross into the next button before AX replies. Apply
                    // the verified layout to the latest point in the same window.
                    if self.eventID == 0 { self.eventID = found.id }
                    self.verifiedGroupUntil = now + Self.verificationLifetime
                    if found.candidate(at: self.point) == hit {
                        self.hitState = .confirmed(hit)
                        self.glow.show(hit, frames: found.frames, window: found.id, level: found.level)
                    }
                } else {
                    if hit == nil, let candidate = found?.candidate(at: location) {
                        self.hitState = .missed(candidate, at: location)
                    }
                    self.verifiedGroupUntil = 0
                    self.glow.hide()
                }
                if found?.buttonArea.contains(self.point) == true { self.startTrackingGroup() }
                self.evaluate()
            }
        }
    }

    private func observe(_ layout: TitlebarLayout) {
        guard observedWindow.map({ !CFEqual($0, layout.window) }) ?? true else { return }
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        observedWindow = layout.window
        let epoch = revision
        worker.async { [weak self] in
            guard let self else { return }
            var watcher: AXObserver?
            guard AXObserverCreate(layout.pid, { _, _, _, context in
                guard let context else { return }
                Unmanaged<TrafficLightHover>.fromOpaque(context).takeUnretainedValue().refresh()
            }, &watcher) == .success, let watcher else { return }
            let ctx = Unmanaged.passUnretained(self).toOpaque()
            let app = AXUIElementCreateApplication(layout.pid)
            AXUIElementSetMessagingTimeout(app, 0.08)
            AXObserverAddNotification(watcher, app, kAXFocusedWindowChangedNotification as CFString, ctx)
            for name in [kAXMovedNotification, kAXResizedNotification, kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification] {
                AXObserverAddNotification(watcher, layout.window, name as CFString, ctx)
            }
            DispatchQueue.main.async {
                guard self.enabled, self.revision == epoch, self.observedWindow.map({ CFEqual($0, layout.window) }) == true else { return }
                self.observer = watcher
                CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(watcher), .commonModes)
            }
        }
    }
}
