import Foundation

/// A Dock item can bounce vertically while its slot moves along the rail.
struct DockIconSlot {
    struct Sample {
        let center: CGFloat
        let depth: CGFloat
        let side: CGFloat

        func isClose(to other: Self) -> Bool {
            abs(center - other.center) <= 0.5 && abs(depth - other.depth) <= 0.5 && abs(side - other.side) <= 0.5
        }
    }

    private var resting: Sample?
    private var candidate: (sample: Sample, since: TimeInterval)?
    var needsConfirmation: Bool { candidate != nil }

    func restingDepth(for side: CGFloat) -> CGFloat? {
        guard let resting, abs(resting.side - side) <= 1 else { return nil }
        return resting.depth
    }

    mutating func accept(_ sample: Sample) {
        candidate = nil
        resting = sample
    }

    mutating func center(for sample: Sample, at now: TimeInterval, retreat: CGFloat,
                         aligned: Bool, fullyOnRail: Bool, reflowing: Bool, hovering: Bool) -> CGFloat? {
        let priorDepth = restingDepth(for: sample.side)
        let belowRest = priorDepth.map { sample.depth < $0 - 1.5 } ?? false
        if retreat <= 1 && aligned && reflowing && (fullyOnRail || !belowRest) {
            candidate = nil
            resting = sample
            return sample.center
        }
        if retreat <= 1 && !belowRest && hovering && resting != nil {
            candidate = nil
            return sample.center
        }

        let depthMatches = priorDepth.map { abs(sample.depth - $0) <= 2.5 && !belowRest } ?? true
        guard retreat <= 1, aligned, fullyOnRail || depthMatches else {
            candidate = nil
            return resting?.center
        }
        if let resting, sample.isClose(to: resting) {
            candidate = nil
            return resting.center
        }
        // Confirm both coordinates against the first sample. A new icon's first
        // measurement may be at the apex of a bounce, even on a stationary Dock.
        if let candidate, sample.isClose(to: candidate.sample) {
            if now - candidate.since >= 0.24 {
                self.candidate = nil
                resting = sample
            }
        } else {
            candidate = (sample, now)
        }
        return resting?.center
    }
}
