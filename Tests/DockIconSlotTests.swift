import Foundation

@main
enum DockIconSlotTests {
    static func main() {
        for (oldCenter, oldDepth, newCenter) in [(500.70, 35.75, 517.70), (670.70, 29.72, 687.70)] {
            var slot = DockIconSlot()
            let bounced = DockIconSlot.Sample(center: oldCenter, depth: oldDepth, side: 34)
            let landed = DockIconSlot.Sample(center: newCenter, depth: 28, side: 34)
            func read(_ sample: DockIconSlot.Sample, _ time: Double, retreat: CGFloat = 0,
                      aligned: Bool = true, reflowing: Bool = false) -> CGFloat? {
                slot.center(for: sample, at: time, retreat: retreat, aligned: aligned,
                            fullyOnRail: retreat == 0 && aligned, reflowing: reflowing, hovering: false)
            }
            precondition(read(bounced, 0, reflowing: true) == oldCenter)
            precondition(read(landed, 1) == oldCenter && slot.needsConfirmation)
            precondition(read(landed, 1.25) == newCenter && !slot.needsConfirmation)
            precondition(slot.restingDepth(for: 34) == 28)

            precondition(read(bounced, 2, retreat: 5, reflowing: true) == newCenter)
            precondition(read(bounced, 3, aligned: false) == newCenter && !slot.needsConfirmation)
            precondition(read(bounced, 4) == newCenter)
            let moving = DockIconSlot.Sample(center: oldCenter, depth: oldDepth + 2, side: 34)
            precondition(read(moving, 4.20) == newCenter)
            precondition(read(moving, 4.30) == newCenter && slot.needsConfirmation)
            precondition(read(landed, 4.31) == newCenter && !slot.needsConfirmation)
        }
        print("Passed Dock slot regression tests for bounce, reflow, and Space transitions")
    }
}
