import ApplicationServices
import Foundation

/// Registrations live on the window-count queue. Notifications arrive on the main run loop.
final class DockWindowChangeObserver {
    private struct Registration {
        let observer: AXObserver
        var windows: Set<AXUIElement> = []
        var retryAfter: TimeInterval = 0
    }

    private let callback: AXObserverCallback
    private var registrations: [pid_t: Registration] = [:]

    init(callback: @escaping AXObserverCallback) {
        self.callback = callback
    }

    func keepProcesses(_ pids: Set<pid_t>) {
        for pid in registrations.keys where !pids.contains(pid) {
            registrations.removeValue(forKey: pid)
        }
    }

    func watch(pid: pid_t, windows: [AXUIElement]) {
        let context = UnsafeMutableRawPointer(bitPattern: Int(pid))
        if registrations[pid] == nil {
            var observer: AXObserver?
            guard AXObserverCreate(pid, callback, &observer) == .success, let observer else { return }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.1)
            AXObserverAddNotification(observer, app, kAXWindowCreatedNotification as CFString, context)
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            registrations[pid] = Registration(observer: observer)
        }
        guard var registration = registrations[pid] else { return }
        let next = Set(windows)
        guard next != registration.windows else { return }
        let destroyed = kAXUIElementDestroyedNotification as CFString
        for window in registration.windows.subtracting(next) {
            AXObserverRemoveNotification(registration.observer, window, destroyed)
            registration.windows.remove(window)
        }
        let now = ProcessInfo.processInfo.systemUptime
        if now >= registration.retryAfter {
            for window in next.subtracting(registration.windows) {
                let result = AXObserverAddNotification(registration.observer, window, destroyed, context)
                if result == .cannotComplete {
                    registration.retryAfter = now + 2
                } else {
                    // Unsupported notifications use the periodic count reconciliation.
                    registration.windows.insert(window)
                }
            }
        }
        registrations[pid] = registration
    }
}
