import Foundation

enum DockPointerRegion: Equatable {
    case away
    case dock
    case edge(CGRect)
}

struct DockRefreshSchedule {
    private static let idleProbeInterval = 0.65
    private var activeUntil: TimeInterval = 0
    private var motionUntil: TimeInterval = 0
    private var lastSnapshot: TimeInterval?
    private var lastProbe: TimeInterval?
    private var pointerRegion = DockPointerRegion.away

    mutating func noteActivity(at now: TimeInterval) {
        activeUntil = max(activeUntil, now + 2)
    }

    mutating func trackMotion(at now: TimeInterval, for duration: TimeInterval) {
        noteActivity(at: now)
        motionUntil = max(motionUntil, now + duration)
    }

    // Wake once on entry/exit, or when a fresh magnification animation starts.
    // Subsequent move events extend that animation without queuing extra frames.
    mutating func pointerMoved(to region: DockPointerRegion, magnifies: Bool, at now: TimeInterval) -> Bool {
        let previous = pointerRegion
        pointerRegion = region
        let magnifying = magnifies && (region == .dock || previous == .dock)
        let startsMotion = magnifying && now >= motionUntil
        if magnifying { trackMotion(at: now, for: 0.22) }
        if previous != region { noteActivity(at: now) }
        return previous != region || startsMotion
    }

    func isTrackingMotion(at now: TimeInterval, reflowing: Bool) -> Bool {
        reflowing || now < motionUntil
    }

    mutating func needsSnapshot(at now: TimeInterval, forced: Bool, followingMotion: Bool,
                                probingDisplay: Bool = false, geometryChanged: () -> Bool) -> Bool {
        let idle = now >= activeUntil
        guard !forced, !followingMotion, let lastSnapshot,
              now - lastSnapshot < (idle ? 5 : 0.8) else { return true }
        // A panel without confirmed Space membership can need a fast compositor
        // check even when its Dock geometry is at rest.
        if idle, !probingDisplay, let lastProbe, now - lastProbe < Self.idleProbeInterval { return false }
        lastProbe = now
        return geometryChanged()
    }

    mutating func didReadSnapshot(at now: TimeInterval) {
        lastSnapshot = now
        lastProbe = now
    }

    func probeDelay(at now: TimeInterval, nearDock: Bool, probingDisplay: Bool, checkingSurface: Bool) -> TimeInterval {
        if probingDisplay { return 1.0 / 60 }
        if checkingSurface { return 0.045 }
        if now >= activeUntil { return Self.idleProbeInterval }
        return nearDock ? 0.045 : 0.08
    }

    static func motionDelay(start: TimeInterval, finish: TimeInterval) -> TimeInterval {
        let period = 1.0 / 60
        let remaining = start + period - finish
        // Keep up with the Dock while dropping overruns instead of queuing missed frames.
        return remaining > 0 ? max(0.001, remaining) : period
    }
}
