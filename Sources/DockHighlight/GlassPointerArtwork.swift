import CoreGraphics
import Foundation

enum GlassPointerKind: String, CaseIterable {
    case arrow
    case working
    case wait

    var systemNames: [String] {
        switch self {
        case .arrow: return ["com.apple.coregraphics.ArrowS", "com.apple.coregraphics.Arrow"]
        case .working: return ["com.apple.cursor.4"]
        case .wait: return ["com.apple.coregraphics.Wait"]
        }
    }
}

struct PointerImages {
    let size: CGSize
    let hotspot: CGPoint
    let frameDuration: CGFloat
    let frameCount: UInt
    let strips: [CGImage]

    func sampled(frameCount target: Int) -> PointerImages? {
        guard target > 0, let count = Int(exactly: frameCount), target <= count,
              count <= 8192, frameDuration.isFinite, frameDuration >= 0, !strips.isEmpty else { return nil }
        if target == count { return self }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var sampled: [CGImage] = []
        for strip in strips {
            guard (1...512).contains(strip.width), (1...8192).contains(strip.height),
                  strip.height.isMultiple(of: count) else { return nil }
            let height = strip.height / count
            guard let context = CGContext(data: nil, width: strip.width, height: height * target,
                                          bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.setBlendMode(.copy)
            for index in 0..<target {
                // Sample the closest original frame at each equally spaced point in the loop.
                let original = (index * count + target / 2) / target
                let frame = CGRect(x: 0, y: original * height, width: strip.width, height: height)
                guard let image = strip.cropping(to: frame) else { return nil }
                let row = (target - 1 - index) * height
                context.draw(image, in: CGRect(x: 0, y: row, width: strip.width, height: height))
            }
            guard let image = context.makeImage() else { return nil }
            sampled.append(image)
        }
        let duration = target == 1 ? 0 : frameDuration * CGFloat(count) / CGFloat(target)
        return PointerImages(size: size, hotspot: hotspot, frameDuration: duration, frameCount: UInt(target), strips: sampled)
    }
}

enum GlassPointerArtwork {
    static func render(_ kind: GlassPointerKind, reduceMotion: Bool) -> PointerImages? {
        let size: CGSize
        let hotspot: CGPoint
        switch kind {
        case .arrow:
            size = CGSize(width: 26, height: 30)
            hotspot = CGPoint(x: 4, y: 4)
        case .working:
            size = CGSize(width: 36, height: 30)
            hotspot = CGPoint(x: 4, y: 4)
        case .wait:
            size = CGSize(width: 24, height: 24)
            hotspot = CGPoint(x: 12, y: 12)
        }
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let frameCount = kind == .arrow || reduceMotion ? 1 : 18
        var strips: [CGImage] = []
        // The compositor takes one top-to-bottom frame strip for each backing scale.
        for scale in [1, 2, 5] {
            guard let context = CGContext(data: nil, width: Int(size.width) * scale,
                                          height: Int(size.height) * scale * frameCount, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: colorSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            context.translateBy(x: 0, y: CGFloat(context.height))
            context.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
            for index in 0..<frameCount {
                context.saveGState()
                context.translateBy(x: 0, y: CGFloat(index) * size.height)
                let phase = CGFloat(index) * 2 * .pi / CGFloat(frameCount)
                if kind != .wait { drawArrow(in: context, colorSpace: colorSpace) }
                switch kind {
                case .arrow: break
                case .working: drawSpinner(in: context, at: CGPoint(x: 26, y: 20), radius: 5.7, phase: phase)
                case .wait: drawSpinner(in: context, at: hotspot, radius: 8, phase: phase)
                }
                context.restoreGState()
            }
            guard let strip = context.makeImage() else { return nil }
            strips.append(strip)
        }
        return PointerImages(size: size, hotspot: hotspot, frameDuration: frameCount == 1 ? 0 : 0.045,
                             frameCount: UInt(frameCount), strips: strips)
    }

    private static func drawArrow(in context: CGContext, colorSpace: CGColorSpace) {
        let outline = CGMutablePath()
        outline.move(to: CGPoint(x: 4, y: 4))
        outline.addQuadCurve(to: CGPoint(x: 22, y: 16.2), control: CGPoint(x: 12.5, y: 8.2))
        outline.addQuadCurve(to: CGPoint(x: 14.3, y: 18.3), control: CGPoint(x: 18.7, y: 17.7))
        outline.addLine(to: CGPoint(x: 17.4, y: 23.6))
        outline.addQuadCurve(to: CGPoint(x: 13, y: 26.1), control: CGPoint(x: 16.5, y: 26.1))
        outline.addLine(to: CGPoint(x: 9.6, y: 20.6))
        outline.addQuadCurve(to: CGPoint(x: 4.8, y: 25), control: CGPoint(x: 6.9, y: 23.5))
        outline.addQuadCurve(to: CGPoint(x: 4, y: 4), control: CGPoint(x: 3.3, y: 16.7))
        outline.closeSubpath()

        context.setLineJoin(.round)
        context.setStrokeColor(CGColor(red: 0.94, green: 0.99, blue: 1, alpha: 0.86))
        context.setLineWidth(2.6)
        context.addPath(outline)
        context.strokePath()

        context.saveGState()
        context.addPath(outline)
        context.clip()
        let colors = [
            CGColor(red: 1, green: 1, blue: 1, alpha: 0.99),
            CGColor(red: 0.89, green: 0.99, blue: 1, alpha: 0.96),
            CGColor(red: 0.38, green: 0.78, blue: 0.95, alpha: 0.89),
            CGColor(red: 0.2, green: 0.58, blue: 0.85, alpha: 0.93)
        ]
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray,
                                     locations: [0, 0.41, 0.49, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 2, y: 5), end: CGPoint(x: 20, y: 24),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        context.restoreGState()
        context.addPath(outline)
        context.setStrokeColor(CGColor(red: 0.045, green: 0.18, blue: 0.28, alpha: 1))
        context.setLineWidth(1.15)
        context.strokePath()
    }

    private static func drawSpinner(in context: CGContext, at center: CGPoint, radius: CGFloat, phase: CGFloat) {
        let track = CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
        context.setStrokeColor(CGColor(red: 0.05, green: 0.22, blue: 0.34, alpha: 0.68))
        context.setLineWidth(2.7)
        context.strokeEllipse(in: track)
        context.setStrokeColor(CGColor(red: 0.68, green: 0.92, blue: 1, alpha: 0.7))
        context.setLineWidth(1)
        context.strokeEllipse(in: track)

        context.setLineCap(.round)
        for segment in 0..<15 {
            let strength = CGFloat(segment) / 14
            let angle = phase + CGFloat(segment) * .pi / 11
            context.setStrokeColor(CGColor(red: 0.11 + 0.58 * strength, green: 0.48 + 0.49 * strength,
                                          blue: 0.87 + 0.13 * strength, alpha: 0.48 + 0.52 * strength))
            context.setLineWidth(2.25 + 0.52 * strength)
            context.addArc(center: center, radius: radius, startAngle: angle, endAngle: angle + .pi / 10, clockwise: false)
            context.strokePath()
        }

        // A second, shorter orbit keeps the bright head readable on white and dark backgrounds.
        context.setStrokeColor(CGColor(red: 0.47, green: 1, blue: 0.94, alpha: 0.93))
        context.setLineWidth(1.15)
        context.addArc(center: center, radius: radius * 0.55, startAngle: phase + .pi,
                       endAngle: phase + .pi * 1.42, clockwise: false)
        context.strokePath()
    }
}
