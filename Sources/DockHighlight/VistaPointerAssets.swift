import CoreGraphics
import Foundation
import ImageIO

struct VistaPointerAssets {
    private struct Asset: Decodable {
        struct ScaledStrip: Decodable {
            let scale: Int
            let png: Data
        }

        let width: Int
        let height: Int
        let hotspotX: Int
        let hotspotY: Int
        let frameCount: Int
        let frameDuration: Double
        let pixels: Data
        let scaledStrips: [ScaledStrip]?

        func images() -> PointerImages? {
            let bitmapInfo: CGBitmapInfo = [.byteOrder32Big, CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)]
            guard (1...128).contains(width), (1...128).contains(height),
                  (0..<width).contains(hotspotX), (0..<height).contains(hotspotY),
                  (1...24).contains(frameCount), frameDuration.isFinite,
                  frameCount == 1 ? frameDuration == 0 : frameDuration > 0,
                  pixels.count == width * height * frameCount * 4,
                  let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let provider = CGDataProvider(data: pixels as CFData),
                  let strip = CGImage(width: width, height: height * frameCount,
                                      bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                      space: colorSpace, bitmapInfo: bitmapInfo,
                                      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
            else { return nil }
            var strips = [strip]
            var scale = 1
            for representation in scaledStrips ?? [] {
                let nextScale = representation.scale
                guard nextScale > scale, nextScale == 2 || nextScale == 5,
                      let source = CGImageSourceCreateWithData(representation.png as CFData, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                      image.width == width * nextScale,
                      image.height == height * frameCount * nextScale else { return nil }
                strips.append(image)
                scale = nextScale
            }
            return PointerImages(size: CGSize(width: width, height: height), hotspot: CGPoint(x: hotspotX, y: hotspotY),
                                 frameDuration: frameDuration, frameCount: UInt(frameCount), strips: strips)
        }
    }

    static let bundled = (Bundle.main.url(forResource: "VistaPointer", withExtension: "plist")
                          ?? Bundle.main.url(forResource: "VistaPointerTest", withExtension: "plist")).flatMap(Self.init)
    private let assets: [GlassPointerKind: PointerImages]

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url),
              let file = try? PropertyListDecoder().decode([String: Asset].self, from: data) else { return nil }
        var assets: [GlassPointerKind: PointerImages] = [:]
        for kind in GlassPointerKind.allCases {
            guard let images = file[kind.rawValue]?.images() else { return nil }
            assets[kind] = images
        }
        self.assets = assets
    }

    func render(_ kind: GlassPointerKind, reduceMotion: Bool) -> PointerImages? {
        guard let art = assets[kind] else { return nil }
        return reduceMotion ? art.sampled(frameCount: 1) : art
    }
}
