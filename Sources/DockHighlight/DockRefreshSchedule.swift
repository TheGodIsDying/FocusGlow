import Foundation

struct DockRefreshSchedule {
    private var motionUntil: TimeInterval = 0
    private var nextReconciliation: TimeInterval = 0

    mutating func trackMotion(at now: TimeInterval, for duration: TimeInterval) {
        motionUntil = max(motionUntil, now + duration)
    }

    func isTrackingMotion(at now: TimeInterval, reflowing: Bool) -> Bool {
        reflowing || now < motionUntil
    }

    func needsSnapshot(at now: TimeInterval, forced: Bool, followingMotion: Bool,
                       geometryChanged: () -> Bool) -> Bool {
        forced || followingMotion || now >= nextReconciliation || geometryChanged()
    }

    mutating func didReadSnapshot(at now: TimeInterval) {
        nextReconciliation = now + 0.8
    }

    static func motionDelay(start: TimeInterval, finish: TimeInterval) -> TimeInterval {
        let period = 1.0 / 60
        let remaining = start + period - finish
        // Keep up with the Dock while dropping overruns instead of queuing missed frames.
        return remaining > 0 ? max(0.001, remaining) : period
    }
}
