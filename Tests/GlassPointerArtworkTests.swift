import CoreGraphics
import Foundation

@main
enum GlassPointerArtworkTests {
    static func main() {
        for kind in GlassPointerKind.allCases {
            for reduceMotion in [false, true] {
                guard let asset = GlassPointerArtwork.render(kind, reduceMotion: reduceMotion) else {
                    preconditionFailure("Missing cursor artwork")
                }
                let count = kind == .arrow || reduceMotion ? 1 : 18
                precondition(asset.frameCount == UInt(count))
                precondition(count == 1 ? asset.frameDuration == 0 : asset.frameDuration > 0)
                precondition(CGRect(origin: .zero, size: asset.size).contains(asset.hotspot))
                precondition(asset.strips.count == 3)
                for (scale, strip) in zip([1, 2, 5], asset.strips) {
                    precondition(strip.width == Int(asset.size.width) * scale)
                    precondition(strip.height == Int(asset.size.height) * scale * count)
                }
                if count > 1 {
                    let strip = asset.strips[0]
                    let first = CGRect(origin: .zero, size: asset.size)
                    let second = first.offsetBy(dx: 0, dy: first.height)
                    guard let firstPixels = strip.cropping(to: first)?.dataProvider?.data,
                          let secondPixels = strip.cropping(to: second)?.dataProvider?.data else {
                        preconditionFailure("Missing cursor animation frames")
                    }
                    precondition(firstPixels != secondPixels)
                }
            }
        }
        checkWaitRestoreSampling()
        print("Passed glass pointer scaling, animation and Reduce Motion tests")
        print("Passed 30-to-24-frame wait restoration sampling across backing scales")
        if let path = CommandLine.arguments.dropFirst().first {
            checkVistaArtwork(URL(fileURLWithPath: path))
            print("Passed Vista fit, high-DPI colour fidelity, timing and cursor ownership tests")
        }
    }

    private static func rgba(_ image: CGImage) -> Data {
        let stride = image.width * 4
        let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                bytesPerRow: stride, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Data(bytes: context.data!, count: stride * image.height)
    }

    private static func checkVistaArtwork(_ url: URL) {
        let assets = VistaPointerAssets(url: url)!
        let arrow = assets.render(.arrow, reduceMotion: false)!
        precondition(arrow.hotspot == .zero && arrow.strips.count == 3)
        let alternate = assets.render(.wait, reduceMotion: true)!
        let olderArrow = PointerImages(size: arrow.size, hotspot: arrow.hotspot, frameDuration: 0, frameCount: 1,
                                       strips: [arrow.strips[0]] + alternate.strips.dropFirst())
        precondition(arrow.sameArtwork(as: olderArrow, compareHighDPI: false))
        precondition(!arrow.sameArtwork(as: olderArrow))
        let differentBase = PointerImages(size: arrow.size, hotspot: arrow.hotspot, frameDuration: 0, frameCount: 1,
                                          strips: [alternate.strips[0]] + arrow.strips.dropFirst())
        precondition(!arrow.sameArtwork(as: differentBase, compareHighDPI: false))
        for (scale, image) in zip([2, 5], arrow.strips.dropFirst()) {
            let side = 32 * scale
            let pixels = rgba(image)
            func visible(_ x: Int, _ y: Int) -> Bool { pixels[4 * (y * side + x) + 3] >= 128 }
            func right(_ y: Int) -> Int { (0..<side).last { visible($0, y) }! }
            func bottom(_ x: Int, until limit: Int) -> Int { (0..<limit).last { visible(x, $0) }! }
            for row in 3...8 { precondition(right((row + 1) * scale) - right(row * scale) == scale) }
            precondition(bottom(2 * scale, until: side) - bottom(3 * scale, until: side) == scale)
            precondition(bottom(9 * scale, until: 14 * scale) == bottom(10 * scale, until: 14 * scale))
        }
        for (kind, limit) in [(GlassPointerKind.arrow, 21.0), (.working, 24.0), (.wait, 18.0)] {
            let art = assets.render(kind, reduceMotion: false)!
            for frame in Set([0, Int(art.frameCount) - 1]) {
                for (scale, high) in zip([2, 5], art.strips.dropFirst()) {
                    checkDownsampledFrame(frame, base: art.strips[0], high: high, scale: scale, limit: limit)
                }
            }
        }
        // The first frame has its head near 150°. The long tail crosses the crest of the tube at 65°.
        // Centres and crest radii are the ring geometry fitted to the supplied bitmaps.
        for (kind, center, crest) in [(GlassPointerKind.working, CGPoint(x: 15.02, y: 8.02), 6.315),
                                      (.wait, CGPoint(x: 16.0, y: 16.0), 7.81)] {
            let art = assets.render(kind, reduceMotion: false)!
            precondition(art.frameCount == 24 && abs(art.frameDuration - 0.025) < 0.000001 && art.strips.count == 3)
            for (scale, strip) in zip([2, 5], art.strips.dropFirst()) {
                let side = 32 * scale
                let first = strip.cropping(to: CGRect(x: 0, y: 0, width: side, height: side))!
                let angle = 65.0 * Double.pi / 180
                let x = Int((center.x + crest * cos(angle)) * Double(scale))
                let y = Int((center.y + crest * sin(angle)) * Double(scale))
                let pixels = rgba(first)
                precondition(pixels[4 * (y * side + x) + 1] >= 200 && pixels[4 * (y * side + x) + 2] >= 175)
            }
        }
    }

    // Compare the shipped pixels in premultiplied sRGB. Transparent padding
    // must not dilute a mismatch in the visible arrow or the spinning light.
    private static func checkDownsampledFrame(_ frame: Int, base: CGImage, high: CGImage, scale: Int, limit: Double) {
        let side = base.width
        func pixels(_ strip: CGImage) -> Data {
            rgba(strip.cropping(to: CGRect(x: 0, y: frame * strip.width, width: strip.width, height: strip.width))!)
        }
        let original = pixels(base), enlarged = pixels(high)
        var error = 0.0, components = 0
        for y in 0..<side {
            for x in 0..<side {
                let offset = 4 * (y * side + x)
                var sums = [Int](repeating: 0, count: 4)
                for row in (y * scale)..<((y + 1) * scale) {
                    for col in (x * scale)..<((x + 1) * scale) {
                        let index = 4 * (row * high.width + col)
                        for ch in 0..<4 { sums[ch] += Int(enlarged[index + ch]) }
                    }
                }
                let area = scale * scale
                guard original[offset + 3] >= 16 || sums[3] >= 16 * area else { continue }
                for ch in 0..<4 {
                    let delta = Double(sums[ch]) / Double(area) - Double(original[offset + ch])
                    error += delta * delta
                }
                components += 4
            }
        }
        precondition(components > 0 && sqrt(error / Double(components)) < limit)
    }

    private static func checkWaitRestoreSampling() {
        let scales = [1, 2, 5]
        let strips = scales.map { scale in
            let texture = CGContext(data: nil, width: scale, height: scale * 30,
                                    bitsPerComponent: 8, bytesPerRow: scale * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            for index in 0..<30 {
                texture.setFillColor(red: CGFloat(index * 8) / 255, green: 0, blue: 0, alpha: 1)
                texture.fill(CGRect(x: 0, y: (29 - index) * scale, width: scale, height: scale))
            }
            return texture.makeImage()!
        }
        let original = PointerImages(size: CGSize(width: 1, height: 1), hotspot: CGPoint(x: 0.5, y: 0),
                                     frameDuration: 1.0 / 60, frameCount: 30, strips: strips)
        let recovered = original.sampled(frameCount: 24)!
        precondition(recovered.size == original.size && recovered.hotspot == original.hotspot)
        precondition(recovered.frameCount == 24 && abs(recovered.frameDuration * 24 - 0.5) < 0.000001)
        precondition(recovered.strips.count == scales.count)
        for (image, scale) in zip(recovered.strips, scales) {
            precondition(image.width == scale && image.height == 24 * scale)
            let bytes = CFDataGetBytePtr(image.dataProvider!.data!)!
            for index in 0..<24 {
                let expected = (index * 30 + 12) / 24 * 8
                precondition(Int(bytes[index * scale * image.bytesPerRow]) == expected)
            }
        }
        precondition(original.sampled(frameCount: 31) == nil)
    }
}
