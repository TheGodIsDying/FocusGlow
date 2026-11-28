import CoreGraphics
import Darwin
import Foundation

/// A document leaving a Space can mean close, minimize, hide or transfer. Recheck
/// its owner's inventory before changing the marker.
final class DockWindowOrderObserver {
    private typealias Callback = @convention(c) (
        UInt32, UnsafeRawPointer?, Int, UnsafeMutableRawPointer?, Int32
    ) -> Void
    private typealias Connection = @convention(c) () -> Int32
    private typealias Register = @convention(c) (Int32, Callback, UInt32, UnsafeMutableRawPointer?) -> Int32

    private static let leftSpace: UInt32 = 1326
    private static let registryLock = NSLock()
    private static var observers = [UInt: WeakObserver]()
    private final class WeakObserver {
        weak var value: DockWindowOrderObserver?
        init(_ value: DockWindowOrderObserver) { self.value = value }
    }

    private static let callback: Callback = { type, data, size, context, _ in
        // SkyLight sends a packed UInt64 Space ID followed by a UInt32 window ID.
        guard type == leftSpace, let data, size >= 12, let context else { return }
        let id = data.loadUnaligned(fromByteOffset: 8, as: CGWindowID.self)
        let observer = registryLock.withLock { observers[UInt(bitPattern: context)]?.value }
        observer?.receive(id)
    }

    private let library: UnsafeMutableRawPointer
    private let connection: Int32
    private let remove: Register
    private var registered = false
    private let onChange: (pid_t) -> Void
    private let lock = NSLock()
    private var owners: [CGWindowID: pid_t] = [:]

    init?(onChange: @escaping (pid_t) -> Void) {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW | RTLD_LOCAL) else { return nil }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(library, name).map { unsafeBitCast($0, to: type) }
        }
        guard let mainConnection = symbol("SLSMainConnectionID", Connection.self),
              let register = symbol("SLSRegisterConnectionNotifyProc", Register.self),
              let remove = symbol("SLSRemoveConnectionNotifyProc", Register.self) else {
            dlclose(library)
            return nil
        }
        self.library = library
        connection = mainConnection()
        self.remove = remove
        self.onChange = onChange
        let context = Unmanaged.passUnretained(self).toOpaque()
        // Membership changes are broadcast. Filtering in-process preserves AppKit's
        // own per-window subscriptions on the shared connection.
        guard register(connection, Self.callback, Self.leftSpace, context) == 0 else { return nil }
        registered = true
        Self.registryLock.withLock { Self.observers[UInt(bitPattern: context)] = WeakObserver(self) }
    }

    func watch(_ owners: [CGWindowID: pid_t]) {
        lock.withLock { self.owners = owners }
    }

    private func receive(_ id: CGWindowID) {
        guard let pid = lock.withLock({ owners[id] }) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.onChange(pid)
        }
    }

    deinit {
        if registered {
            let context = Unmanaged.passUnretained(self).toOpaque()
            // A callback already in flight must never dereference a released object.
            _ = Self.registryLock.withLock { Self.observers.removeValue(forKey: UInt(bitPattern: context)) }
            _ = remove(connection, Self.callback, Self.leftSpace, context)
        }
        dlclose(library)
    }
}
