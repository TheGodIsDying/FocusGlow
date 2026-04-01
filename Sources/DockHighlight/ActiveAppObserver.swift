import AppKit
import Combine

final class ActiveAppObserver {
    var onAppChanged: ((NSRunningApplication) -> Void)?
    private var cancellable: AnyCancellable?

    func start() {
        cancellable = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didActivateApplicationNotification)
            .compactMap { $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] app in
                self?.onAppChanged?(app)
            }
    }

    func stop() {
        cancellable?.cancel()
        cancellable = nil
    }
}
