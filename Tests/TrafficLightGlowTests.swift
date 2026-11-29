import AppKit

@main enum TrafficLightGlowTests {
    static func main() {
        checkSlowButtonEntry()
        checkWindowHint()
        checkHoverApplicationScope()
        for x in [-1320.5, 180.0, 2360.0] {
            let frame = CGRect(x: x, y: -50, width: 14, height: 14)
            let box = TrafficLightGlow.screenFrame(for: frame, primaryTop: 900)
            precondition(abs(box.midX - frame.midX) < 0.001 && abs(box.midY - (900 - frame.midY)) < 0.001)
            precondition(box.width > 2 * frame.width && box.width == box.height)
        }
        let red = CALayer(), yellow = CALayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        red.position = CGPoint(x: 10, y: 10)
        yellow.position = CGPoint(x: 33, y: 10)
        red.opacity = 1
        yellow.opacity = 0
        TrafficLightGlow.fade(red, lit: false, animated: true)
        TrafficLightGlow.fade(yellow, lit: true, animated: true)
        for layer in [red, yellow] {
            let animation = layer.animation(forKey: "hover") as! CABasicAnimation
            let expected = layer === red ? 0.14 : 0.085
            precondition(animation.keyPath == "opacity" && abs(animation.duration - expected) < 0.000001)
            precondition(layer.animation(forKey: "position") == nil)
        }
        precondition(red.opacity == 0 && yellow.opacity == 1 && red.position.x == 10 && yellow.position.x == 33)
        // Crossing back before the first transaction is displayed must use
        // the visible starting value, including when the layer has no presentation copy.
        TrafficLightGlow.fade(red, lit: true, animated: true)
        precondition(red.opacity == 1 && red.animation(forKey: "hover") == nil)
        TrafficLightGlow.fade(yellow, lit: false, animated: false)
        precondition(yellow.opacity == 0 && yellow.animation(forKey: "hover") == nil)
        CATransaction.commit()
        print("Passed traffic light hit testing, placement, stationary crossfade and Reduce Motion tests")
        if CommandLine.arguments.contains("--live-surface") { checkSurfaceLifecycle() }
    }

    private static func checkWindowHint() {
        let bounds = CGRect(x: -1180, y: -600, width: 900, height: 520)
        let hint = TrafficLightWindowHint(id: 47, pid: 123, level: 0, bounds: bounds, expiresAt: 20)
        precondition(hint.mayHaveTitlebar)
        precondition(!TrafficLightWindowHint(id: 47, pid: 123, level: -1, bounds: bounds, expiresAt: 20).mayHaveTitlebar)
        precondition(hint.isCurrent(for: 47, at: 19.9))
        precondition(!hint.isCurrent(for: 47, at: 20) && !hint.isCurrent(for: 48, at: 19.9))
        precondition(hint.excludes(CGPoint(x: -770, y: -350)))
        precondition(!hint.excludes(CGPoint(x: -1166, y: -575)))
        precondition(!hint.excludes(CGPoint(x: 250, y: 350)))
        precondition(TrafficLightWindowHint.read(for: 0) == nil)
    }

    private static func checkHoverApplicationScope() {
        func application(for pid: pid_t) -> AXUIElement? {
            TrafficLightWindowHint(id: 47, pid: pid, level: 0, bounds: .zero, expiresAt: 20).externalApplication
        }
        precondition(application(for: getpid()) == nil)
        precondition(application(for: 0) == nil)
        precondition(application(for: -1) == nil)
        let parent = getppid()
        guard let app = application(for: parent) else { preconditionFailure("Expected an external application") }
        var pid: pid_t = 0
        precondition(AXUIElementGetPid(app, &pid) == .success && pid == parent)
    }

    private static func checkSlowButtonEntry() {
        let frame = CGRect(x: 216, y: 43, width: 16, height: 16)
        let edge = CGPoint(x: frame.minX + 0.25, y: frame.midY)
        let inside = CGPoint(x: frame.minX + 1.25, y: frame.midY)
        let center = CGPoint(x: frame.midX, y: frame.midY)
        for button in TrafficLight.allCases {
            let miss = TrafficLightHitState.missed(button, at: edge)
            precondition(miss.isCurrent(for: button, at: edge))
            // The latest point may already be inside when the edge's AX reply arrives.
            precondition(!miss.isCurrent(for: button, at: inside))
            precondition(!miss.isCurrent(for: button, at: center))
            precondition(!miss.isCurrent(for: nil, at: edge))
            let hit = TrafficLightHitState.confirmed(button)
            precondition(hit.isCurrent(for: button, at: inside) && hit.isCurrent(for: button, at: center))
            for other in TrafficLight.allCases where other != button {
                precondition(!miss.isCurrent(for: other, at: edge) && !hit.isCurrent(for: other, at: center))
            }
            precondition(!TrafficLightHitState.untested.isCurrent(for: button, at: center))
        }
    }

    // Requires a logged-in WindowServer. The test windows are never ordered on screen.
    private static func checkSurfaceLifecycle() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        func bounds(of id: CGWindowID) -> CGRect? {
            let ids = CFArrayCreateMutable(nil, 1, nil)!
            CFArrayAppendValue(ids, UnsafeRawPointer(bitPattern: UInt(id)))
            let rows = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]]
            guard let rect = rows?.first?[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: rect)
        }
        for scale: CGFloat in [1, 2, 1] {
            let frame = CGRect(x: 80, y: 90, width: 84, height: 34)
            var surface = TrafficLightSurface(frame: frame, scale: scale, level: 0)
            guard let id = surface?.window else { preconditionFailure("WindowServer layer surface unavailable") }
            precondition(app.window(withWindowNumber: Int(id)) == nil)
            let initial = bounds(of: id)
            precondition(initial == frame, "Expected \(frame), got \(String(describing: initial))")
            let moved = frame.offsetBy(dx: -24, dy: 7)
            precondition(surface?.place(at: moved.origin, level: 3) == true && bounds(of: id) == moved)
            surface = nil
            precondition(bounds(of: id) == nil)
        }
        print("Passed drawing-only window registration, positioning and teardown tests")
    }
}
