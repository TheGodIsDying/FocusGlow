import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private struct IconState {
        let frame: CGRect
        var windows: DockWindowState
        let dragged: Bool
    }

    let appState = AppState(vistaPointerTest: Bundle.main.bundleIdentifier == "com.kageetai.FocusGlow.VistaPointerTest")
    private var appearanceWindow: NSWindow?
    private let activeAppObserver = ActiveAppObserver()
    private let overlayController = HighlightOverlayController()
    private let trafficLightHover = TrafficLightHover()
    private lazy var glassPointerTheme = GlassPointerTheme(vistaAssets: VistaPointerAssets.bundled,
                                                          isTestBuild: appState.vistaPointerTest)
    private var observers = Set<AnyCancellable>()
    private var frontmostApp: NSRunningApplication?
    private var frontmostPID: pid_t?
    private var refreshTimer: Timer?
    private var refreshQueued = false
    private var screenAwake = true
    private var sessionActive = true
    private var schedule = DockRefreshSchedule()
    private var checkSurfaceUntil: TimeInterval = 0
    private var displayedIcons: [DockItemID: IconState] = [:]
    private var dockFrame: CGRect?
    private var screenFrame: CGRect?
    private var lastMouseLocation: CGPoint?
    private var pressMonitor: Any?
    private var monitorsMouseMoves = false
    private var dragMonitor: Any?
    private var retryPressMonitorAfter: TimeInterval = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        appState.hasPermission = appState.vistaPointerTest ? PermissionChecker.isTrusted : PermissionChecker.promptIfNeeded()
        trafficLightHover.onPointerMove = { [weak self] in self?.dockPointerMoved(quartz: $0) }
        activeAppObserver.onAppChanged = { [weak self] app in self?.handleAppChanged(app) }
        activeAppObserver.start()

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                self.overlayController.reduceMotion = reduceMotion
                self.trafficLightHover.setReduceMotion(reduceMotion)
                if self.appState.glassPointerEnabled { self.updateGlassPointer() }
                self.requestRefresh()
            }
            .store(in: &observers)

        workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .merge(with: NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] event in
                guard let self else { return }
                let now = ProcessInfo.processInfo.systemUptime
                self.trafficLightHover.refresh()
                if self.appState.glassPointerEnabled,
                   event.name == NSApplication.didChangeScreenParametersNotification {
                    self.updateGlassPointer()
                }
                self.checkSurfaceUntil = now + 0.45
                self.schedule.trackMotion(at: now, for: 0.45)
                self.requestRefresh()
            }
            .store(in: &observers)

        workspace.publisher(for: NSWorkspace.didLaunchApplicationNotification)
            .merge(with: workspace.publisher(for: NSWorkspace.didTerminateApplicationNotification))
            .merge(with: workspace.publisher(for: NSWorkspace.willLaunchApplicationNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                DockAccessibility.dockMembershipMayChange()
                self?.requestRefresh()
            }
            .store(in: &observers)

        workspace.publisher(for: NSWorkspace.screensDidSleepNotification)
            .merge(with: workspace.publisher(for: NSWorkspace.screensDidWakeNotification))
            .merge(with: workspace.publisher(for: NSWorkspace.sessionDidResignActiveNotification))
            .merge(with: workspace.publisher(for: NSWorkspace.sessionDidBecomeActiveNotification))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] event in
                guard let self else { return }
                switch event.name {
                case NSWorkspace.screensDidSleepNotification: self.screenAwake = false
                case NSWorkspace.screensDidWakeNotification: self.screenAwake = true
                case NSWorkspace.sessionDidResignActiveNotification: self.sessionActive = false
                default: self.sessionActive = true
                }
                if self.appState.glassPointerEnabled { self.updateGlassPointer() }
                self.requestRefresh()
            }
            .store(in: &observers)

        appState.$palette
            .removeDuplicates()
            .sink { [weak self] palette in self?.overlayController.palette = palette }
            .store(in: &observers)

        appState.$isEnabled.combineLatest(appState.$trafficLightHoverEnabled)
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.requestRefresh() }
            .store(in: &observers)

        appState.$glassPointerEnabled
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateGlassPointer() }
            .store(in: &observers)

        DockAccessibility.onWindowStatesChanged = { [weak self] changes in
            guard let self, self.appState.isEnabled, self.screenAwake, self.sessionActive else { return }
            for (pid, windows) in changes {
                let id = DockItemID.process(pid)
                if self.overlayController.updateWindowCount(windows, for: id) {
                    self.displayedIcons[id]?.windows = windows
                }
            }
        }
        if let app = NSWorkspace.shared.frontmostApplication { handleAppChanged(app) }
        requestRefresh()
    }

    func showAppearance() {
        if appearanceWindow == nil {
            let content = NSHostingController(rootView: AppearanceView(appState: appState))
            let window = NSWindow(contentViewController: content)
            window.title = "FocusGlow Appearance"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.setContentSize(content.view.fittingSize)
            window.isReleasedWhenClosed = false
            window.center()
            appearanceWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        appearanceWindow?.makeKeyAndOrderFront(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        trafficLightHover.setEnabled(false)
        glassPointerTheme.restore()
        refreshTimer?.invalidate()
        if let pressMonitor { NSEvent.removeMonitor(pressMonitor) }
        stopDragMonitor()
        DockAccessibility.onWindowStatesChanged = nil
        overlayController.shutDown()
    }

    private func updateGlassPointer() {
        guard appState.glassPointerEnabled, sessionActive, screenAwake else {
            appState.glassPointerMessage = glassPointerTheme.restore() ? nil : "Some pointers could not be restored."
            return
        }
        guard VistaPointerAssets.bundled != nil else {
            glassPointerTheme.restore()
            appState.glassPointerMessage = "Vista pointer artwork could not be loaded."
            return
        }
        if case .all = glassPointerTheme.enable(reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
            appState.glassPointerMessage = nil
        } else {
            appState.glassPointerMessage = "The three Vista pointers could not be applied."
        }
    }

    private func beginDockPress(_ event: NSEvent) {
        if dragMonitor != nil { finishDockPress() }
        guard appState.isEnabled, appState.hasPermission, screenAwake, sessionActive else { return }
        let location: CGPoint
        if let raw = event.cgEvent?.location, let primary = NSScreen.screens.first {
            location = CGPoint(x: raw.x, y: primary.frame.maxY - raw.y)
        } else {
            location = NSEvent.mouseLocation
        }
        if pointerRegion(at: location) != .away { requestRefresh() }
        guard DockAccessibility.pointerPressed(at: location) else { return }
        // Subscribe to movement only for a press that actually hit a marked tile.
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            guard let self else { return }
            let point = NSEvent.mouseLocation
            let began = DockAccessibility.pointerDragged(to: point)
            if let placement = DockAccessibility.draggedPlacement {
                self.overlayController.followDraggedIcon(placement.id, to: placement.frame, on: placement.screen, pointer: point)
                let now = ProcessInfo.processInfo.systemUptime
                // Resume neighbor tracking as soon as a parked drag moves again.
                if began || !self.schedule.isTrackingMotion(at: now, reflowing: false) { self.requestRefresh() }
                self.schedule.trackMotion(at: now, for: 0.22)
            } else if began {
                self.requestRefresh()
            }
        }
    }

    private func stopDragMonitor() {
        if let dragMonitor { NSEvent.removeMonitor(dragMonitor) }
        dragMonitor = nil
        overlayController.endPointerDrag()
    }

    private func finishDockPress() {
        stopDragMonitor()
        if DockAccessibility.pointerReleased() { requestRefresh() }
    }

    private func pointerRegion(at point: CGPoint) -> DockPointerRegion {
        if dockFrame?.insetBy(dx: -48, dy: -48).contains(point) == true { return .dock }
        if let screen = DockAccessibility.edgeScreen(near: point) { return .edge(screen) }
        return .away
    }

    private func observePointer(at point: CGPoint, now: TimeInterval) -> Bool {
        guard point != lastMouseLocation else { return false }
        lastMouseLocation = point
        return schedule.pointerMoved(to: pointerRegion(at: point), magnifies: DockAccessibility.magnifiesOnHover, at: now)
    }

    private func dockPointerMoved(quartz point: CGPoint) {
        guard let top = DockAccessibility.primaryScreenTop else { return }
        if observePointer(at: CGPoint(x: point.x, y: top - point.y), now: ProcessInfo.processInfo.systemUptime) {
            requestRefresh()
        }
    }

    private func updatePressMonitor(at now: TimeInterval) {
        // Reuse hover's pointer tap when available. With hover off, the Dock
        // still needs to wake as soon as the pointer reaches its display edge.
        let needsMoves = !appState.trafficLightHoverEnabled
        if monitorsMouseMoves != needsMoves {
            if let pressMonitor { NSEvent.removeMonitor(pressMonitor) }
            pressMonitor = nil
            monitorsMouseMoves = needsMoves
            retryPressMonitorAfter = 0
        }
        guard pressMonitor == nil, now >= retryPressMonitorAfter else { return }
        var mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseUp]
        if needsMoves { mask.insert(.mouseMoved) }
        pressMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
            guard let self else { return }
            switch event.type {
            case .mouseMoved:
                if let point = event.cgEvent?.location { self.dockPointerMoved(quartz: point) }
            case .leftMouseDown:
                self.beginDockPress(event)
            case .leftMouseUp:
                if self.dragMonitor != nil { self.finishDockPress() }
                // Dropping an item from Finder may change membership without
                // any workspace notification.
                if self.pointerRegion(at: NSEvent.mouseLocation) != .away {
                    DockAccessibility.invalidateRunningItems()
                    self.requestRefresh()
                }
            default: break
            }
        }
        retryPressMonitorAfter = now + 5
    }

    private func handleAppChanged(_ app: NSRunningApplication) {
        trafficLightHover.refresh()
        let identifier = app.bundleIdentifier
        guard identifier != Bundle.main.bundleIdentifier, identifier != "com.apple.dock" else { return }
        let pid = app.processIdentifier
        if frontmostPID != pid {
            DockAccessibility.invalidateRunningItems()
            DockAccessibility.windowListChanged(for: pid)
        }
        frontmostApp = app
        frontmostPID = pid
        appState.currentAppName = app.localizedName
        requestRefresh()
    }

    // Several workspace notifications may describe the same change.
    private func requestRefresh() {
        guard !refreshQueued else { return }
        refreshQueued = true
        refreshTimer?.invalidate()
        refreshTimer = nil
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshQueued = false
            self.refreshOverlay(force: true)
        }
    }

    private func refreshOverlay(force: Bool = false) {
        refreshTimer = nil
        guard appState.isEnabled, screenAwake, sessionActive else {
            trafficLightHover.setEnabled(false)
            if let pressMonitor { NSEvent.removeMonitor(pressMonitor) }
            pressMonitor = nil
            retryPressMonitorAfter = 0
            stopDragMonitor()
            DockAccessibility.resetPointerTracking()
            overlayController.hide()
            displayedIcons.removeAll()
            dockFrame = nil
            screenFrame = nil
            lastMouseLocation = nil
            schedule = DockRefreshSchedule()
            return
        }
        if !appState.hasPermission {
            appState.hasPermission = PermissionChecker.isTrusted
            if !appState.hasPermission {
                scheduleRefresh(after: 1)
                return
            }
        }

        trafficLightHover.setEnabled(appState.trafficLightHoverEnabled)
        let now = ProcessInfo.processInfo.systemUptime
        if force { schedule.noteActivity(at: now) }
        updatePressMonitor(at: now)
        if dragMonitor != nil && NSEvent.pressedMouseButtons & 1 == 0 {
            stopDragMonitor()
            if DockAccessibility.pointerReleased() {
                requestRefresh()
                return
            }
        }
        if overlayController.updateSurfaceVisibility(fastCheck: now < checkSurfaceUntil) {
            schedule.trackMotion(at: now, for: 0.35)
        }
        let mouse = NSEvent.mouseLocation
        let nearDock = dockFrame?.insetBy(dx: -48, dy: -48).contains(mouse) == true
        let watchDisplayEdge = DockAccessibility.probeOtherDisplay(edgeScreen: DockAccessibility.edgeScreen(near: mouse), at: now)
        _ = observePointer(at: mouse, now: now)

        let followingMotion = schedule.isTrackingMotion(at: now, reflowing: DockAccessibility.isFollowingLayout(at: now))
        let needsSnapshot = schedule.needsSnapshot(at: now, forced: force, followingMotion: followingMotion,
                                                  probingDisplay: watchDisplayEdge) {
            DockAccessibility.layoutMayHaveChanged(frontmostPID: frontmostPID)
        }
        if !needsSnapshot {
            scheduleIdleRefresh(nearDock: nearDock, watchDisplayEdge: watchDisplayEdge)
            return
        }
        schedule.didReadSnapshot(at: now)
        let items = DockAccessibility.runningDockIcons(frontmost: frontmostApp, frontmostPID: frontmostPID)
        guard let first = items.first else {
            if DockAccessibility.isDockVisible {
                overlayController.hide()
            } else {
                overlayController.sinkIntoDock()
            }
            displayedIcons.removeAll()
            dockFrame = nil
            screenFrame = nil
            if followingMotion || watchDisplayEdge { scheduleMotionRefresh(startedAt: now) }
            else { scheduleIdleRefresh(nearDock: nearDock, watchDisplayEdge: false) }
            return
        }

        var layoutChanged = items.count != displayedIcons.count || dockFrame != first.icon.dockFrame ||
            screenFrame != first.icon.screenFrame
        var styleChanged = false
        for item in items {
            let prior = displayedIcons[item.id]
            if item.isBeingDragged && prior?.dragged == true {
                if !overlayController.alreadyPlacedDraggedIcon(item.id, at: item.icon.frame, on: item.icon.screenFrame) {
                    layoutChanged = true
                }
            } else if prior?.frame != item.icon.frame { layoutChanged = true }
            if prior?.windows != item.windowState || prior?.dragged != item.isBeingDragged { styleChanged = true }
        }
        if layoutChanged { schedule.trackMotion(at: now, for: 0.35) }
        // Window count and tint transitions run in Core Animation and need no geometry polling burst.
        if layoutChanged || styleChanged || force {
            overlayController.show(items, activePID: frontmostPID)
            if layoutChanged || styleChanged {
                displayedIcons.removeAll(keepingCapacity: true)
                for item in items {
                    displayedIcons[item.id] = IconState(frame: item.icon.frame, windows: item.windowState, dragged: item.isBeingDragged)
                }
            }
            dockFrame = first.icon.dockFrame
            screenFrame = first.icon.screenFrame
        }

        if schedule.isTrackingMotion(at: now, reflowing: DockAccessibility.isFollowingLayout(at: now)) {
            scheduleMotionRefresh(startedAt: now)
        } else {
            scheduleIdleRefresh(nearDock: nearDock, watchDisplayEdge: watchDisplayEdge)
        }
    }

    private func scheduleIdleRefresh(nearDock: Bool, watchDisplayEdge: Bool) {
        scheduleRefresh(after: schedule.probeDelay(at: ProcessInfo.processInfo.systemUptime, nearDock: nearDock,
                                                   probingDisplay: watchDisplayEdge,
                                                   checkingSurface: overlayController.requiresFrequentVisibilityChecks))
    }

    private func scheduleMotionRefresh(startedAt start: TimeInterval) {
        scheduleRefresh(after: DockRefreshSchedule.motionDelay(start: start, finish: ProcessInfo.processInfo.systemUptime))
    }

    private func scheduleRefresh(after interval: TimeInterval) {
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            self?.refreshOverlay()
        }
        timer.tolerance = interval / 10
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }
}
