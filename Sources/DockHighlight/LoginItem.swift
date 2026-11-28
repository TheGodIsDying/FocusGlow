import AppKit
import Combine
import ServiceManagement

final class LoginItem: ObservableObject {
    private let service = SMAppService.mainApp
    @Published private(set) var status: SMAppService.Status
    private var menuObserver: AnyCancellable?

    init() {
        status = service.status
        // System Settings can change the login item while the menu is closed.
        menuObserver = NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)
            .sink { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        let current = service.status
        if status != current { status = current }
    }

    func setEnabled(_ enabled: Bool) throws {
        defer { refresh() }
        let current = service.status
        if enabled {
            // A pending item is already registered. macOS requires the user to allow it.
            if current != .enabled && current != .requiresApproval { try service.register() }
        } else if current == .enabled || current == .requiresApproval {
            try service.unregister()
        }
    }
}
