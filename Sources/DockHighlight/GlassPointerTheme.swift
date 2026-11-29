import ApplicationServices
import Foundation

final class GlassPointerTheme {
    private let backupPrefix: String
    private let vistaAssets: VistaPointerAssets?
    private let isTestBuild: Bool
    private lazy var registry = CursorRegistry()
    private var stillArtwork: [GlassPointerKind: PointerImages] = [:]
    private var movingArtwork: [GlassPointerKind: PointerImages] = [:]

    init(vistaAssets: VistaPointerAssets? = nil, isTestBuild: Bool = false) {
        self.vistaAssets = vistaAssets
        self.isTestBuild = isTestBuild
        backupPrefix = isTestBuild ? "com.kageetai.FocusGlow.cursor.vista.original." : "com.kageetai.FocusGlow.cursor.original."
    }

    enum Coverage {
        case unavailable
        case arrow
        case arrowAndWorking
        case arrowAndWait
        case all
    }

    func enable(reduceMotion: Bool) -> Coverage {
        guard let registry, apply(.arrow, reduceMotion: reduceMotion, in: registry) else {
            _ = restore()
            return .unavailable
        }
        let working = apply(.working, reduceMotion: reduceMotion, in: registry)
        let wait = apply(.wait, reduceMotion: reduceMotion, in: registry)
        if vistaAssets != nil, !(working && wait) {
            _ = restore()
            return .unavailable
        }
        switch (working, wait) {
        case (true, true): return .all
        case (true, false): return .arrowAndWorking
        case (false, true): return .arrowAndWait
        case (false, false): return .arrow
        }
    }

    @discardableResult
    func restore() -> Bool {
        guard let registry else { return true }
        var restored = true
        for kind in GlassPointerKind.allCases {
            for name in kind.systemNames {
                let backup = backupPrefix + name
                guard let original = registry.read(backup) else { continue }
                guard let current = registry.read(name) else {
                    restored = false
                    continue
                }
                if owns(current, as: kind) {
                    // Keep the original available for another attempt if restoration fails.
                    guard registry.write(original, as: name) else {
                        restored = false
                        continue
                    }
                }
                registry.removeBackup(backup)
            }
        }
        return restored
    }

    private func apply(_ kind: GlassPointerKind, reduceMotion: Bool, in registry: CursorRegistry) -> Bool {
        // Prefer the new name on macOS versions that draw from the ArrowS slot.
        guard let (name, current) = registry.systemCursor(kind),
              let themed = artwork(for: kind, reduceMotion: reduceMotion) else { return false }
        let backup = backupPrefix + name
        if registry.read(backup) != nil, owns(current, as: kind) {
            return current.sameArtwork(as: themed) || registry.write(themed, as: name)
        }
        if current.sameArtwork(as: themed) { return false }

        let original: PointerImages
        if current.canRegister {
            original = current
        } else if vistaAssets != nil, kind == .wait, let sampled = current.sampled(frameCount: 24) {
            original = sampled
        } else {
            return false
        }

        // The session keeps the verified backup available even if the app exits unexpectedly.
        guard registry.write(original, as: backup) else { return false }
        if registry.write(themed, as: name) { return true }
        if registry.read(name)?.sameArtwork(as: current) == true || registry.write(original, as: name) {
            registry.removeBackup(backup)
        }
        return false
    }

    private func artwork(for kind: GlassPointerKind, reduceMotion: Bool) -> PointerImages? {
        if kind == .arrow || reduceMotion {
            if let art = stillArtwork[kind] { return art }
            let art = render(kind, reduceMotion: true)
            stillArtwork[kind] = art
            return art
        }
        if let art = movingArtwork[kind] { return art }
        let art = render(kind, reduceMotion: false)
        movingArtwork[kind] = art
        return art
    }

    private func render(_ kind: GlassPointerKind, reduceMotion: Bool) -> PointerImages? {
        if let vistaAssets { return vistaAssets.render(kind, reduceMotion: reduceMotion) }
        return GlassPointerArtwork.render(kind, reduceMotion: reduceMotion)
    }

    private func owns(_ cursor: PointerImages, as kind: GlassPointerKind) -> Bool {
        let still = cursor.frameCount == 1
        // Both callers have found our named session backup. Vista revisions
        // share the original 1× strip, but can redraw the high-DPI strips.
        // Keep the original backup if the previous version exited mid-theme.
        if artwork(for: kind, reduceMotion: still)?.sameArtwork(as: cursor, compareHighDPI: vistaAssets == nil) == true {
            return true
        }
        // An interrupted upgrade may leave the previous production theme and its session backup.
        guard !isTestBuild, vistaAssets != nil, still || cursor.frameCount == 18 else { return false }
        return GlassPointerArtwork.render(kind, reduceMotion: still)?.sameArtwork(as: cursor) == true
    }
}

extension PointerImages {
    var canRegister: Bool {
        (1...24).contains(frameCount) && !strips.isEmpty
    }

    func sameArtwork(as other: Self, compareHighDPI: Bool = true) -> Bool {
        guard size == other.size, hotspot == other.hotspot, frameCount == other.frameCount,
              abs(frameDuration - other.frameDuration) < 0.00001, !strips.isEmpty,
              strips.count == other.strips.count,
              zip(strips, other.strips).allSatisfy({ $0.width == $1.width && $0.height == $1.height })
        else { return false }
        let count = compareHighDPI ? strips.count : 1
        return zip(strips, other.strips).prefix(count).allSatisfy { image, otherImage in
            guard let pixels = Self.normalizedPixels(image), let otherPixels = Self.normalizedPixels(otherImage)
            else { return false }
            // WindowServer can round a channel during conversion to premultiplied pixels.
            return pixels == otherPixels || zip(pixels, otherPixels).allSatisfy { abs(Int($0) - Int($1)) <= 1 }
        }
    }

    private static func normalizedPixels(_ image: CGImage) -> Data? {
        guard (1...512).contains(image.width), (1...8192).contains(image.height),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: image.width, height: image.height,
                                  bitsPerComponent: 8, bytesPerRow: image.width * 4, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let pixels = ctx.data else { return nil }
        return Data(bytes: pixels, count: ctx.bytesPerRow * ctx.height)
    }
}

/// Cursor registration is scoped to the active WindowServer session. These interfaces
/// are optional because macOS has no public API for replacing its global pointer art.
private struct CursorRegistry {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Read = @convention(c) (
        Int32, UnsafePointer<CChar>, UnsafeMutablePointer<CGSize>, UnsafeMutablePointer<CGPoint>,
        UnsafeMutablePointer<UInt>, UnsafeMutablePointer<CGFloat>, UnsafeMutablePointer<Unmanaged<CFArray>?>
    ) -> Int32
    private typealias Register = @convention(c) (
        Int32, UnsafePointer<CChar>, Bool, Bool, CGSize, CGPoint, UInt, CGFloat, CFArray, UnsafeMutablePointer<Int32>
    ) -> Int32
    private typealias Remove = @convention(c) (Int32, UnsafePointer<CChar>, Bool) -> Int32
    private typealias ReadCore = @convention(c) (
        Int32, Int32, UnsafeMutablePointer<Unmanaged<CFArray>?>,
        UnsafeMutablePointer<CGSize>, UnsafeMutablePointer<CGPoint>, UnsafeMutablePointer<UInt>, UnsafeMutablePointer<CGFloat>
    ) -> Int32

    private let connection: Int32
    private let copyImages: Read
    private let registerImages: Register
    private let removeImages: Remove
    private let readCore: ReadCore?

    init?() {
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
        }
        guard let mainConnection = symbol("CGSMainConnectionID", Connection.self),
              let copyImages = symbol("CGSCopyRegisteredCursorImages", Read.self),
              let registerImages = symbol("CGSRegisterCursorWithImages", Register.self),
              let removeImages = symbol("CGSRemoveRegisteredCursor", Remove.self) else { return nil }
        let connection = mainConnection()
        guard connection != 0 else { return nil }
        self.connection = connection
        self.copyImages = copyImages
        self.registerImages = registerImages
        self.removeImages = removeImages
        readCore = symbol("CoreCursorCopyImages", ReadCore.self)
    }

    func systemCursor(_ kind: GlassPointerKind) -> (String, PointerImages)? {
        for name in kind.systemNames {
            if let cursor = read(name) { return (name, cursor) }
        }
        // The app-requested working cursor is registered lazily by CoreCursor.
        guard kind == .working, let name = kind.systemNames.first, let readCore else { return nil }
        var images: Unmanaged<CFArray>?
        var size = CGSize.zero
        var hotspot = CGPoint.zero
        var count: UInt = 0
        var duration: CGFloat = 0
        _ = readCore(connection, 4, &images, &size, &hotspot, &count, &duration)
        _ = images?.takeRetainedValue()
        return read(name).map { (name, $0) }
    }

    func read(_ name: String) -> PointerImages? {
        var images: Unmanaged<CFArray>?
        var size = CGSize.zero
        var hotspot = CGPoint.zero
        var count: UInt = 0
        var duration: CGFloat = 0
        let result = name.withCString { copyImages(connection, $0, &size, &hotspot, &count, &duration, &images) }
        let array = images?.takeRetainedValue()
        guard result == 0, let strips = array as? [CGImage], !strips.isEmpty else { return nil }
        return PointerImages(size: size, hotspot: hotspot, frameDuration: duration, frameCount: count, strips: strips)
    }

    func write(_ cursor: PointerImages, as name: String) -> Bool {
        guard cursor.canRegister else { return false }
        var seed: Int32 = 0
        let result = name.withCString {
            registerImages(connection, $0, true, true, cursor.size, cursor.hotspot, cursor.frameCount,
                           cursor.frameDuration, cursor.strips as CFArray, &seed)
        }
        // A success status may still leave the old cursor registered.
        return result == 0 && read(name)?.sameArtwork(as: cursor) == true
    }

    func removeBackup(_ name: String) {
        _ = name.withCString { removeImages(connection, $0, true) }
    }
}
