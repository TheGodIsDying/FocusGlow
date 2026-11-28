import ApplicationServices
import Darwin

enum AccessibilityWindowID {
    private typealias GetID = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let getID = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow")
        .map { unsafeBitCast($0, to: GetID.self) }
    static var isAvailable: Bool { getID != nil }

    static func of(_ window: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        guard getID?(window, &id) == .success, id != 0 else { return nil }
        return id
    }
}
