import AppKit

@main
enum DockRunningIndicatorTests {
    static func main() {
        windowCountsProduceCenteredAndEquallySpacedSegments()
        positionsAlignToAllThreeDockEdges()
        transitionsAnimateWithoutChangingTheIdleLayerCount()
        closingInterruptsGrowthAndSettlesPromptly()
        draggingKeepsThreeSegmentsDistinctOverAnotherMarker()
        glowRasterSurvivesMotionAndRespondsToContentChanges()
        print("Passed 6 Dock indicator and glow tests")
    }

    private static func glowRasterSurvivesMotionAndRespondsToContentChanges() {
        let view = HighlightNSView(frame: CGRect(x: 0, y: 0, width: 84, height: 84))
        let layer = view.layer!
        func contents() -> CGImage {
            view.updateLayer()
            return layer.contents as! CGImage
        }
        layer.contentsScale = 2
        let original = contents()
        precondition(original.width == 168 && original.height == 168)
        for offset in 1...90 {
            view.setFrameOrigin(CGPoint(x: offset, y: -offset))
            precondition(contents() === original)
        }
        view.highlightColor = .cyan
        let recolored = contents()
        precondition(recolored !== original && contents() === recolored)
        view.appIcon = NSImage(size: CGSize(width: 32, height: 32), flipped: false) { _ in
            NSColor.white.setFill()
            CGRect(x: 0, y: 0, width: 12, height: 32).fill()
            return true
        }
        let masked = contents()
        precondition(masked !== recolored && contents() === masked)
        view.setFrameSize(CGSize(width: 92, height: 92))
        precondition(contents().width == 184)
        layer.contentsScale = 1
        let lowResolution = contents()
        precondition(lowResolution.width == 92)
        view.viewDidChangeBackingProperties()
        let newBacking = contents()
        precondition(newBacking !== lowResolution)
        view.viewDidChangeEffectiveAppearance()
        precondition(contents() !== newBacking)
    }

    private static func windowCountsProduceCenteredAndEquallySpacedSegments() {
        let counts: [DockWindowState] = [.single, .two, .three, .four]
        for size in [CGFloat(16), 34, 72] {
            for (index, count) in counts.enumerated() {
                let segments = DockRunningIndicator.segments(for: count, iconSide: size)
                precondition(segments.count == index + 1)
                for (first, last) in zip(segments, segments.reversed()) {
                    precondition(close(first.minX, -last.maxX))
                    precondition(close(first.width, last.width) && first.width > 0)
                }
                let span = segments.last!.maxX - segments.first!.minX
                precondition(close(span, min(23, size * 0.68)))
                let gaps = zip(segments, segments.dropFirst()).map { $1.minX - $0.maxX }
                precondition(gaps.allSatisfy { close($0, min(2.35, size * 0.07)) && $0 > 0 })
            }
            precondition(DockRunningIndicator.segments(for: .four, iconSide: size) ==
                         DockRunningIndicator.segments(for: .fiveOrMore, iconSide: size))
        }

        let noWindows = DockRunningIndicator.segments(for: .none, iconSide: 34)
        let unknown = DockRunningIndicator.segments(for: .unknown, iconSide: 34)
        let single = DockRunningIndicator.segments(for: .single, iconSide: 34)
        precondition(noWindows.count == 1 && noWindows[0].width < single[0].width / 2)
        precondition(unknown == single)
    }

    private static func positionsAlignToAllThreeDockEdges() {
        let icon = CGRect(x: 20.5, y: 25.5, width: 34, height: 34)
        let segment = DockRunningIndicator.segments(for: .single, iconSide: 34)[0]
        let bottom = DockRunningIndicator.Edge.bottom.position(segment, around: icon)
        let left = DockRunningIndicator.Edge.left.position(segment, around: icon)
        let right = DockRunningIndicator.Edge.right.position(segment, around: icon)
        precondition(close(bottom.midX, icon.midX) && close(bottom.midY, icon.minY - 0.5))
        precondition(close(left.midY, icon.midY) && close(left.midX, icon.minX - 0.5))
        precondition(close(right.midY, icon.midY) && close(right.midX, icon.maxX + 0.5))
        precondition(close(left.height, bottom.width) && close(right.width, bottom.height))
    }

    private static func transitionsAnimateWithoutChangingTheIdleLayerCount() {
        let side = 34 + 2 * HighlightNSView.glowPadding
        let indicator = DockRunningIndicator(frame: CGRect(x: 0, y: 0, width: side, height: side))
        indicator.update(windowState: .none, edge: .bottom, color: .blue)
        let center = indicator.layer!.sublayers![0]
        precondition(indicator.layer?.sublayers?.count == 1 && center.animationKeys() == nil)

        indicator.update(windowState: .single, edge: .bottom, color: .orange)
        precondition(indicator.layer?.sublayers?.count == 1)
        precondition(center.animation(forKey: "bounds") is CABasicAnimation)
        precondition(center.animation(forKey: "backgroundColor") is CABasicAnimation)

        indicator.update(windowState: .four, edge: .bottom, color: .orange)
        let capsules = indicator.layer!.sublayers!
        let visible = capsules.filter { $0.opacity == 1 }
        precondition(capsules.count == 5 && visible.count == 4)
        precondition(visible.allSatisfy {
            $0.animation(forKey: "position") is CABasicAnimation &&
                $0.animation(forKey: "bounds") is CABasicAnimation
        })
        precondition(center.animation(forKey: "opacity") is CABasicAnimation)

        indicator.update(windowState: .four, edge: .bottom, color: .orange, animated: false)
        precondition(capsules.allSatisfy { $0.animationKeys()?.isEmpty ?? true })
        indicator.update(windowState: .four, edge: .bottom, color: .orange)
        precondition(capsules.allSatisfy { $0.animationKeys()?.isEmpty ?? true })

        for (state, color): (DockWindowState, NSColor) in [(.fiveOrMore, .purple), (.four, .orange)] {
            indicator.update(windowState: state, edge: .bottom, color: color)
            precondition(indicator.layer!.sublayers! == capsules)
            precondition(capsules.filter { $0.opacity == 1 } == visible)
            precondition(visible.allSatisfy { $0.backgroundColor == color.cgColor })
            precondition(visible.allSatisfy {
                $0.animation(forKey: "position") == nil && $0.animation(forKey: "bounds") == nil
            })
        }
    }

    private static func close(_ lhs: CGFloat, _ rhs: CGFloat) -> Bool {
        abs(lhs - rhs) < 0.0001
    }

    private static func closingInterruptsGrowthAndSettlesPromptly() {
        let side = 34 + 2 * HighlightNSView.glowPadding
        let indicator = DockRunningIndicator(frame: CGRect(x: 0, y: 0, width: side, height: side))
        indicator.update(windowState: .four, edge: .bottom, color: .blue, animated: false)
        let capsule = indicator.layer!.sublayers!.first!
        indicator.update(windowState: .fiveOrMore, edge: .bottom, color: .purple)
        let opening = capsule.animation(forKey: "backgroundColor") as! CABasicAnimation

        // Interrupt the 4→5 tint before the first frame commits.
        indicator.update(windowState: .four, edge: .bottom, color: .orange)
        let closing = capsule.animation(forKey: "backgroundColor") as! CABasicAnimation
        precondition((closing.fromValue as! CGColor) == (opening.fromValue as! CGColor))
        precondition((closing.toValue as! CGColor) == NSColor.orange.cgColor)
        precondition(closing.duration > 0 && closing.duration <= 0.12 && closing.duration < opening.duration)
        indicator.update(windowState: .single, edge: .bottom, color: .orange)
        let bounds = capsule.animation(forKey: "bounds") as! CABasicAnimation
        precondition(close(bounds.duration, closing.duration))
        indicator.update(windowState: .none, edge: .bottom, color: .orange, animated: false)
        precondition(indicator.layer!.sublayers!.allSatisfy { $0.animationKeys()?.isEmpty ?? true })
    }

    private static func draggingKeepsThreeSegmentsDistinctOverAnotherMarker() {
        let side = 40 + 2 * HighlightNSView.glowPadding
        let frame = CGRect(x: 0, y: 0, width: side, height: side)
        let color = NSColor(srgbRed: 0.57, green: 0.83, blue: 0.98, alpha: 1)
        for edge: DockRunningIndicator.Edge in [.bottom, .left, .right] {
            let lower = DockRunningIndicator(frame: frame)
            let upper = DockRunningIndicator(frame: frame)
            lower.update(windowState: .single, edge: edge, color: color, animated: false)
            upper.update(windowState: .three, edge: edge, color: color, animated: false)
            let segments = upper.layer!.sublayers!
            precondition(segments.count == 3)
            let points = zip(segments, segments.dropFirst()).map { a, b in
                CGPoint(x: (a.position.x + b.position.x) / 2, y: (a.position.y + b.position.y) / 2)
            }
            let layers = [lower.layer!, upper.layer!]
            precondition(points.allSatisfy { blueChannel(at: $0, layers: layers) > 170 })
            upper.update(windowState: .three, edge: edge, color: color, isBeingDragged: true)
            let backdrop = upper.layer!.sublayers!.first!
            let segmentBounds = segments.reduce(CGRect.null) { $0.union($1.frame) }
            precondition(upper.layer!.sublayers!.count == 4)
            precondition(close(backdrop.frame.minX, segmentBounds.minX) && close(backdrop.frame.maxX, segmentBounds.maxX))
            precondition(close(backdrop.frame.minY, segmentBounds.minY) && close(backdrop.frame.maxY, segmentBounds.maxY))
            precondition(points.allSatisfy { blueChannel(at: $0, layers: layers) < 70 })
            precondition(segments.allSatisfy { blueChannel(at: $0.position, layers: layers) > 170 })
            upper.update(windowState: .three, edge: edge, color: color)
            precondition(upper.layer!.sublayers! == segments && backdrop.superlayer == nil)
            precondition(points.allSatisfy { blueChannel(at: $0, layers: layers) > 170 })
            lower.update(windowState: .single, edge: edge, color: color, isBeingDragged: true)
            precondition(lower.layer!.sublayers!.count == 1)
        }
    }

    private static func blueChannel(at point: CGPoint, layers: [CALayer]) -> UInt8 {
        let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0.5, y: 0.5)
        context.scaleBy(x: 4, y: 4)
        context.translateBy(x: -point.x, y: -point.y)
        for layer in layers { layer.render(in: context) }
        return context.data!.assumingMemoryBound(to: UInt8.self)[2]
    }
}
