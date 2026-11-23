import Foundation

@main
enum DockRefreshScheduleTests {
    static func main() {
        idleProbeAndPeriodicReconciliation()
        motionBurstExpiresAndShortEventsCannotTruncateIt()
        samplingTimeIsDeductedAndMissedFramesAreDropped()
        displayHandoffRequiresDestinationEvidenceAndBoundsFastPolling()
        print("Passed 4 Dock refresh scheduling and display handoff tests")
    }

    static func idleProbeAndPeriodicReconciliation() {
        var schedule = DockRefreshSchedule()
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
