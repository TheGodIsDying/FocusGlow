import Foundation

@main
enum DockRefreshScheduleTests {
    static func main() {
        idleProbeAndPeriodicReconciliation()
        quietDockBacksOffWithoutDelayingEvents()
        pointerWakesOnEntryAndTracksOnlyMagnification()
        motionBurstExpiresAndShortEventsCannotTruncateIt()
        samplingTimeIsDeductedAndMissedFramesAreDropped()
        displayHandoffRequiresDestinationEvidenceAndBoundsFastPolling()
        print("Passed 6 Dock refresh scheduling and display handoff tests")
    }

    static func idleProbeAndPeriodicReconciliation() {
        var schedule = DockRefreshSchedule()
        schedule.noteActivity(at: 10)
        var probes = 0
        func check(_ time: Double, forced: Bool = false, motion: Bool = false, changed: Bool = false) -> Bool {
            schedule.needsSnapshot(at: time, forced: forced, followingMotion: motion) {
                probes += 1
                return changed
            }
        }

        precondition(check(10), "The first tick must read the Dock")
        schedule.didReadSnapshot(at: 10)
        precondition(!check(10.1), "An unchanged idle tick must skip the full read")
        precondition(check(10.2, changed: true), "Geometry changes must trigger a full read")
        precondition(check(10.3, forced: true), "Workspace notifications must trigger a full read")
        precondition(check(10.4, motion: true), "Animations need current icon geometry")
        precondition(check(10.81), "Periodic reconciliation must catch unreported changes")
        precondition(probes == 2, "Run the lightweight probe only when it can avoid a full read")
    }

    static func quietDockBacksOffWithoutDelayingEvents() {
        var schedule = DockRefreshSchedule()
        schedule.noteActivity(at: 10)
        schedule.didReadSnapshot(at: 11.9)
        var probes = 0
        func check(_ time: Double, forced: Bool = false, display: Bool = false) -> Bool {
            schedule.needsSnapshot(at: time, forced: forced, followingMotion: false, probingDisplay: display) {
                probes += 1
                return false
            }
        }
        func delay(_ time: Double, near: Bool = false, display: Bool = false, surface: Bool = false) -> Double {
            schedule.probeDelay(at: time, nearDock: near, probingDisplay: display, checkingSurface: surface)
        }
        precondition(delay(11) == 0.08 && delay(11, near: true) == 0.045)
        precondition(delay(12.1, near: true) == 0.65 && delay(12.1) == 0.65)
        precondition(delay(12.1, surface: true) == 0.045 && !check(12.1) && probes == 0)
        precondition(!check(12.6) && probes == 1)
        precondition(delay(12.61, display: true) == 1.0 / 60 && !check(12.61, display: true) && probes == 2)
        precondition(!check(16.8) && check(16.91))
        precondition(check(16.92, forced: true))
        schedule.noteActivity(at: 17)
        precondition(delay(17) == 0.08)
    }

    static func pointerWakesOnEntryAndTracksOnlyMagnification() {
        var schedule = DockRefreshSchedule()
        precondition(schedule.pointerMoved(to: .dock, magnifies: false, at: 10))
        precondition(!schedule.pointerMoved(to: .dock, magnifies: false, at: 10.02))
        precondition(!schedule.isTrackingMotion(at: 10.03, reflowing: false))
        precondition(schedule.pointerMoved(to: .dock, magnifies: true, at: 11))
        precondition(!schedule.pointerMoved(to: .dock, magnifies: true, at: 11.15))
        precondition(schedule.isTrackingMotion(at: 11.3, reflowing: false))
        precondition(schedule.pointerMoved(to: .dock, magnifies: true, at: 12))
        precondition(schedule.pointerMoved(to: .away, magnifies: true, at: 12.1))
        precondition(schedule.isTrackingMotion(at: 12.3, reflowing: false))
        let external = CGRect(x: -1440, y: 0, width: 1440, height: 900)
        precondition(schedule.pointerMoved(to: .edge(external), magnifies: false, at: 20))
        precondition(!schedule.pointerMoved(to: .edge(external), magnifies: false, at: 20.01))
    }

    static func motionBurstExpiresAndShortEventsCannotTruncateIt() {
        var schedule = DockRefreshSchedule()
        schedule.trackMotion(at: 10, for: 0.45)
        schedule.trackMotion(at: 10.05, for: 0.22)
        precondition(schedule.isTrackingMotion(at: 10.4, reflowing: false))
        precondition(!schedule.isTrackingMotion(at: 10.46, reflowing: false))
        precondition(schedule.isTrackingMotion(at: 11, reflowing: true))
    }

    static func samplingTimeIsDeductedAndMissedFramesAreDropped() {
        let period = 1.0 / 60
        let delay = DockRefreshSchedule.motionDelay(start: 2, finish: 2.004)
        precondition(abs(delay - (period - 0.004)) < 0.000001)
        precondition(DockRefreshSchedule.motionDelay(start: 2, finish: 2.0165) == 0.001)
        precondition(DockRefreshSchedule.motionDelay(start: 2, finish: 2.1) == period)
    }

    static func displayHandoffRequiresDestinationEvidenceAndBoundsFastPolling() {
        let external = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let main = CGRect(x: 0, y: 0, width: 1440, height: 900)
        var handoff = DockDisplayHandoff()
        precondition(!handoff.confirms(external, at: 20))
        handoff.observe(edgeOf: external, at: 20)
        precondition(handoff.isProbing(at: 20.1) && !handoff.confirms(main, at: 20.1))
        handoff.observe(edgeOf: nil, at: 20.3)
        precondition(handoff.confirms(external, at: 20.4))
        precondition(!handoff.confirms(external, at: 21.3))
        handoff.observe(edgeOf: external, at: 22)
        handoff.observe(edgeOf: external, at: 24)
        precondition(!handoff.isProbing(at: 24) && handoff.confirms(external, at: 24))
        handoff.observe(edgeOf: main, at: 25)
        precondition(handoff.confirms(main, at: 25) && !handoff.confirms(external, at: 25))
    }
}
