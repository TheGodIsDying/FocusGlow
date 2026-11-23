import CoreGraphics
import Darwin
import Foundation

/// Owns a transient compositor space for this process's Dock overlays.
/// An ordinary all-Spaces panel is translated with the desktop during a swipe.
final class DockOverlaySpace {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SetLevel = @convention(c) (Int32, Int32, Int32) -> Void
    private typealias Order = @convention(c) (Int32, CFArray) -> Void
    private typealias Attach = @convention(c) (Int32, Int32, CFArray, Int32) -> Void
    private typealias Destroy = @convention(c) (Int32, UInt64) -> Void
    private typealias CopyWindows = @convention(c) (
        Int32, UInt32, CFArray, UInt32, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>
    ) -> Unmanaged<CFArray>?

    private let library: UnsafeMutableRawPointer
    private let connection: Int32
    private let create: Create
    private let setLevel: SetLevel
    private let show: Order
    private let hide: Order
    private let attach: Attach
    private let destroy: Destroy
    private let copyWindows: CopyWindows?
    private var spaceID: Int32 = 0

    init?() {
        guard let library = dlopen(
            "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW | RTLD_LOCAL
        ) else { return nil }
        func resolve<T>(_ name: String, as type: T.Type) -> T? {
            guard let symbol = dlsym(library, name) else { return nil }
            return unsafeBitCast(symbol, to: type)
        }
        guard let mainConnection = resolve("SLSMainConnectionID", as: Connection.self),
              let create = resolve("SLSSpaceCreate", as: Create.self),
              let setLevel = resolve("SLSSpaceSetAbsoluteLevel", as: SetLevel.self),
              let show = resolve("SLSShowSpaces", as: Order.self),
              let hide = resolve("SLSHideSpaces", as: Order.self),
              let attach = resolve("SLSSpaceAddWindowsAndRemoveFromSpaces", as: Attach.self),
              let destroy = resolve("SLSSpaceDestroy", as: Destroy.self) else {
            dlclose(library)
            return nil
        }
        self.library = library
        self.connection = mainConnection()
        self.create = create
        self.setLevel = setLevel
        self.show = show
        self.hide = hide
        self.attach = attach
        self.destroy = destroy
        copyWindows = resolve("SLSCopyWindowsWithOptionsAndTags", as: CopyWindows.self)
    }

    func add(windowID: CGWindowID) {
        if spaceID == 0 {
            let id = create(connection, 1, 0)
            guard id > 0 else { return }
            spaceID = id
            setLevel(connection, id, 0)
            show(connection, [NSNumber(value: id)] as CFArray)
        }
        // Reassign only our panel, removing its normal desktop memberships.
        attach(connection, spaceID, [NSNumber(value: windowID)] as CFArray, 0x7)
    }

    func contains(windowID: CGWindowID) -> Bool {
        guard spaceID > 0, let copyWindows else { return false }
        var requiredTags: UInt64 = 0
        var excludedTags: UInt64 = 0
        let result = copyWindows(
            connection, 0, [NSNumber(value: spaceID)] as CFArray, 2, &requiredTags, &excludedTags
        )
        guard let ids = result?.takeRetainedValue() as? [NSNumber] else { return false }
        return ids.contains { $0.uint32Value == windowID }
    }

    func close() {
        guard spaceID != 0 else { return }
        hide(connection, [NSNumber(value: spaceID)] as CFArray)
        destroy(connection, UInt64(spaceID))
        spaceID = 0
    }

    deinit {
        close()
        dlclose(library)
    }
}
