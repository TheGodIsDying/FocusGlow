import ApplicationServices
import AppKit

struct DockIconInfo {
    let title: String
    let frame: CGRect // AX coordinates: origin at top-left of primary screen
}

enum DockAccessibility {

    /// Find the dock icon frame for an app by its display name.
    static func findDockIcon(forAppName appName: String) -> DockIconInfo? {
        guard let pid = dockPID() else { return nil }

        let dockApp = AXUIElementCreateApplication(pid)

        guard let children: [AXUIElement] = attribute(of: dockApp, key: kAXChildrenAttribute) else {
            return nil
        }

        for child in children {
            guard let role: String = attribute(of: child, key: kAXRoleAttribute),
                  role == "AXList" else { continue }

            guard let items: [AXUIElement] = attribute(of: child, key: kAXChildrenAttribute) else {
                continue
            }

            for item in items {
                guard let title: String = attribute(of: item, key: kAXTitleAttribute) else {
                    continue
                }

                if title == appName {
                    guard let position = positionAttribute(of: item),
                          let size = sizeAttribute(of: item) else { continue }

                    return DockIconInfo(
                        title: title,
                        frame: CGRect(origin: position, size: size)
                    )
                }
            }
        }

        return nil
    }

    // MARK: - Private

    private static func dockPID() -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
            .first?.processIdentifier
    }

    private static func attribute<T>(of element: AXUIElement, key: String) -> T? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &ref) == .success else {
            return nil
        }
        return ref as? T
    }

    private static func positionAttribute(of element: AXUIElement) -> CGPoint? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &ref) == .success,
              CFGetTypeID(ref!) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        AXValueGetValue(ref as! AXValue, .cgPoint, &point)
        return point
    }

    private static func sizeAttribute(of element: AXUIElement) -> CGSize? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &ref) == .success,
              CFGetTypeID(ref!) == AXValueGetTypeID() else {
            return nil
        }
        var size = CGSize.zero
        AXValueGetValue(ref as! AXValue, .cgSize, &size)
        return size
    }
}
