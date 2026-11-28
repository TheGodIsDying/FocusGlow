import AppKit
import QuartzCore

/// A click-through window owned by a drawing-only WindowServer connection. The
/// independent connection keeps pointer traffic for this surface out of NSApplication.
final class TrafficLightSurface {
    let rootLayer = CALayer()
    let size: CGSize
    let scale: CGFloat
    private(set) var window: CGWindowID = 0
    private let api: SurfaceAPI
    private var connection: Int32 = 0
    private var surface: Int32 = 0
    private var context: NSObject?
    private var origin: CGPoint
    private var level: Int32

    init?(frame: CGRect, scale: CGFloat, level: Int32) {
        guard let api = SurfaceAPI.shared else { return nil }
        self.api = api
        self.size = frame.size
        self.scale = scale
        self.origin = frame.origin
        self.level = level

        var local = CGRect(origin: .zero, size: frame.size)
        var regionRef: Unmanaged<CFTypeRef>?
        guard api.newConnection(0, &connection) == 0,
              api.newRegion(&local, &regionRef) == 0, let shape = regionRef?.takeRetainedValue(),
              let empty = api.emptyRegion()?.takeRetainedValue() else { return nil }
        // No shadow, transparent to events, on all Spaces, excluded from cycling and Exposé.
        var tags: UInt64 = (1 << 3) | (1 << 9) | (1 << 11) | (1 << 18) | (1 << 39)
        // Buffered, unmanaged window. Ordering is explicitly relative to the hovered window.
        guard api.newWindow(connection, 2, shape, empty, 13 | (1 << 18), &tags,
                            Float(frame.minX), Float(frame.minY), 64, &window, nil) == 0,
              api.windowOpaque(connection, window, false) == 0,
              api.mouseEnabled(connection, window, false) == 0,
              api.setLevel(connection, window, level) == 0,
              let backing = api.backing(connection, window, nil)?.takeRetainedValue() else { return nil }
        backing.clear(local)
        backing.flush()

        guard api.addSurface(connection, window, &surface) == 0,
              let context = api.makeContext(api.contextClass, api.factorySelector, UInt32(bitPattern: connection), NSDictionary())?.takeUnretainedValue()
        else { return nil }
        self.context = context
        guard let id = (context.value(forKey: "contextId") as? NSNumber)?.uint32Value, id != 0 else { return nil }
        rootLayer.anchorPoint = .zero
        rootLayer.bounds = local
        rootLayer.contentsScale = scale
        context.setValue(rootLayer, forKey: "layer")
        guard api.bounds(connection, window, surface, local) == 0,
              api.surfaceOpaque(connection, window, surface, false) == 0,
              api.resolution(connection, window, surface, scale) == 0,
              api.bind(connection, window, surface, 4, 0, id) == 0,
              api.orderSurface(connection, window, surface, 1, 0) == 0 else { return nil }
    }

    func place(at point: CGPoint, level next: Int32) -> Bool {
        if origin != point {
            var position = point
            guard api.move(connection, window, &position) == 0 else { return false }
            origin = point
        }
        if level != next {
            guard api.setLevel(connection, window, next) == 0 else { return false }
            level = next
        }
        return true
    }

    func order(above target: CGWindowID) -> Bool { api.order(connection, window, 1, target) == 0 }
    func orderOut() { _ = api.order(connection, window, 0, 0) }

    deinit {
        if window != 0 { orderOut() }
        context?.setValue(nil, forKey: "layer")
        if let context, context.responds(to: NSSelectorFromString("invalidate")) {
            _ = context.perform(NSSelectorFromString("invalidate"))
        }
        context = nil
        if surface != 0 { _ = api.removeSurface(connection, window, surface) }
        if window != 0 { _ = api.releaseWindow(connection, window) }
        if connection != 0 { _ = api.releaseConnection(connection) }
    }
}

/// Resolve the optional macOS interfaces together. If any are missing the caller uses NSPanel.
private final class SurfaceAPI {
    static let shared = try? SurfaceAPI()
    private enum Unavailable: Error { case interface }
    let contextClass: AnyClass
    let factorySelector = NSSelectorFromString("contextWithCGSConnection:options:")
    typealias ContextFactory = @convention(c) (AnyClass, Selector, UInt32, NSDictionary) -> Unmanaged<NSObject>?
    let makeContext: ContextFactory
    let newConnection: @convention(c) (Int32, UnsafeMutablePointer<Int32>) -> Int32
    let releaseConnection: @convention(c) (Int32) -> Int32
    let newRegion: @convention(c) (UnsafePointer<CGRect>, UnsafeMutablePointer<Unmanaged<CFTypeRef>?>) -> Int32
    let emptyRegion: @convention(c) () -> Unmanaged<CFTypeRef>?
    let newWindow: @convention(c) (Int32, Int32, CFTypeRef, CFTypeRef, Int32, UnsafePointer<UInt64>, Float, Float, Int32, UnsafeMutablePointer<CGWindowID>, UnsafeRawPointer?) -> Int32
    let releaseWindow: @convention(c) (Int32, CGWindowID) -> Int32
    typealias WindowFlag = @convention(c) (Int32, CGWindowID, Bool) -> Int32
    let windowOpaque: WindowFlag
    let mouseEnabled: WindowFlag
    let backing: @convention(c) (Int32, CGWindowID, CFDictionary?) -> Unmanaged<CGContext>?
    let move: @convention(c) (Int32, CGWindowID, UnsafePointer<CGPoint>) -> Int32
    let setLevel: @convention(c) (Int32, CGWindowID, Int32) -> Int32
    let order: @convention(c) (Int32, CGWindowID, Int32, CGWindowID) -> Int32
    let addSurface: @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<Int32>) -> Int32
    let removeSurface: @convention(c) (Int32, CGWindowID, Int32) -> Int32
    let bounds: @convention(c) (Int32, CGWindowID, Int32, CGRect) -> Int32
    let surfaceOpaque: @convention(c) (Int32, CGWindowID, Int32, Bool) -> Int32
    let resolution: @convention(c) (Int32, CGWindowID, Int32, CGFloat) -> Int32
    let bind: @convention(c) (Int32, CGWindowID, Int32, Int32, Int32, UInt32) -> Int32
    let orderSurface: @convention(c) (Int32, CGWindowID, Int32, Int32, Int32) -> Int32

    private init() throws {
        func symbol<T>(_ name: String) throws -> T {
            guard let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { throw Unavailable.interface }
            return unsafeBitCast(address, to: T.self)
        }
        guard let cls: AnyClass = NSClassFromString("CAContext"),
              let factory = class_getClassMethod(cls, factorySelector),
              class_getInstanceMethod(cls, NSSelectorFromString("contextId")) != nil,
              class_getInstanceMethod(cls, NSSelectorFromString("setLayer:")) != nil else { throw Unavailable.interface }
        contextClass = cls
        makeContext = unsafeBitCast(method_getImplementation(factory), to: ContextFactory.self)
        newConnection = try symbol("SLSNewConnection")
        releaseConnection = try symbol("SLSReleaseConnection")
        newRegion = try symbol("CGSNewRegionWithRect")
        emptyRegion = try symbol("CGRegionCreateEmptyRegion")
        newWindow = try symbol("SLSNewWindowWithOpaqueShapeAndContext")
        releaseWindow = try symbol("SLSReleaseWindow")
        windowOpaque = try symbol("SLSSetWindowOpacity")
        mouseEnabled = try symbol("SLSSetMouseEventEnableFlags")
        backing = try symbol("SLWindowContextCreate")
        setLevel = try symbol("SLSSetWindowLevel")
        move = try symbol("SLSMoveWindow")
        order = try symbol("SLSOrderWindow")
        addSurface = try symbol("SLSAddSurface")
        removeSurface = try symbol("SLSRemoveSurface")
        bounds = try symbol("SLSSetSurfaceBounds")
        surfaceOpaque = try symbol("SLSSetSurfaceOpacity")
        resolution = try symbol("SLSSetSurfaceResolution")
        bind = try symbol("SLSBindSurface")
        orderSurface = try symbol("SLSOrderSurface")
    }
}
