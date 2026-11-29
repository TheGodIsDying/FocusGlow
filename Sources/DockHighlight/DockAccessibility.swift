import ApplicationServices
import AppKit

struct DockIconInfo {
    let frame: CGRect
    let dockFrame: CGRect
    let screenFrame: CGRect
}

enum DockAppKey: Hashable {
    case url(URL)
    case name(String)
}

enum DockItemID: Hashable {
    case process(pid_t)
    case tile(DockAppKey)
}

struct RunningDockIcon {
    let id: DockItemID
    let app: NSRunningApplication?
    let icon: DockIconInfo
    let windowState: DockWindowState
    var isBeingDragged = false
}

enum DockAccessibility {
    private struct AppIdentity {
        let app: NSRunningApplication
        let pid: pid_t

        init(_ app: NSRunningApplication) {
            self.app = app
            pid = app.processIdentifier
        }
    }

    private struct RunningItem {
        let id: DockItemID
        let identity: AppIdentity?
        let element: AXUIElement
    }

    private enum Edge {
        case bottom
        case left
        case right

        func along(_ frame: CGRect) -> CGFloat {
            self == .bottom ? frame.midX : frame.midY
        }

        func alongAX(_ frame: CGRect, primaryTop: CGFloat) -> CGFloat {
            self == .bottom ? frame.midX : primaryTop - frame.midY
        }

        func visibleDepth(of dock: CGRect, on screen: CGRect) -> CGFloat {
            switch self {
            case .bottom:
                guard dock.minY <= screen.minY + dock.height / 2 else { return 0 }
                return dock.maxY - screen.minY
            case .left:
                guard dock.minX <= screen.minX + dock.width / 2 else { return 0 }
                return dock.maxX - screen.minX
            case .right:
                guard dock.maxX >= screen.maxX - dock.width / 2 else { return 0 }
                return screen.maxX - dock.minX
            }
        }

        func translate(_ frame: CGRect, by offset: CGFloat) -> CGRect {
            self == .bottom ? frame.offsetBy(dx: offset, dy: 0) : frame.offsetBy(dx: 0, dy: offset)
        }

        func outerDistance(of frame: CGRect, from screen: CGRect) -> CGFloat {
            switch self {
            case .bottom: frame.minY - screen.minY
            case .left: frame.minX - screen.minX
            case .right: screen.maxX - frame.maxX
            }
        }

        func centerDepth(of frame: CGRect, from screen: CGRect) -> CGFloat {
            switch self {
            case .bottom: frame.midY - screen.minY
            case .left: frame.midX - screen.minX
            case .right: screen.maxX - frame.midX
            }
        }

        func moveInward(_ frame: CGRect, by distance: CGFloat) -> CGRect {
            switch self {
            case .bottom: frame.offsetBy(dx: 0, dy: distance)
            case .left: frame.offsetBy(dx: distance, dy: 0)
            case .right: frame.offsetBy(dx: -distance, dy: 0)
            }
        }
    }

    private struct Rail: Equatable {
        let screen: CGRect
        let edge: Edge

        func isFullyOnRail(_ dock: CGRect) -> Bool {
            abs(edge.along(dock) - edge.along(screen)) <= 1 && edge.outerDistance(of: dock, from: screen) >= 0
        }

        func containsVisibleDock(_ dock: CGRect) -> Bool {
            let depth = edge == .bottom ? dock.height : dock.width
            return edge.visibleDepth(of: dock, on: screen) > max(2, depth * 0.12)
        }
    }

    private struct RailChange {
        let rail: Rail
        let since: TimeInterval
    }

    private struct RestingDock {
        let center: CGFloat
        let outerDistance: CGFloat
    }

    // The caller reads Dock geometry on the main thread. The cached elements remain live
    // through normal Dock layout changes, so tracking does not rescan the item list.
    private static var dockList: (pid: pid_t, element: AXUIElement)?
    private static var runningItems: [RunningItem] = []
    private static var runningPIDs = Set<pid_t>()
    private static var cachedApps: [DockAppKey: [AppIdentity]] = [:]
    private static var refreshAppCacheAt: TimeInterval = 0
    private static var sampledListFrame: CGRect?
    private static var sampledItemFrames: [DockItemID: CGRect] = [:]
    private static var probeIndex = 0
    private static let windowQueryQueue = DispatchQueue(label: "DockHighlight.window-counts", qos: .utility)
    private static let windowObserver = DockWindowChangeObserver { _, _, _, context in
        if let context { windowListChanged(for: pid_t(Int(bitPattern: context))) }
    }
    private static let orderObserver = DockWindowOrderObserver(onChange: windowListChanged)
    private static var pendingWindowChanges = Set<pid_t>()
    private static var windowCheckQueued = false
    private static let windowCounter: DockSpaceWindowCounter = {
        let counter = DockSpaceWindowCounter()
        counter.onWindowElements = { pid, windows in windowObserver.watch(pid: pid, windows: windows) }
        return counter
    }()
    private static var windowQueryInFlight = false
    private static var windowStates: [pid_t: DockWindowState] = [:]
    private static var refreshItemsAt: TimeInterval = 0
    private static var membershipMayBeChangingUntil: TimeInterval = 0
    private static var lastDockLength: CGFloat?
    private static var followLayoutUntil: TimeInterval = 0
    private static var nextWindowQueryAt: TimeInterval = 0
    private static var windowOrderCheckInterval: TimeInterval?
    private static var nextWindowOrderCheckAt: TimeInterval = 0
    private static var rail: Rail?
    private static var screenFrames: [CGRect] = []
    static var primaryScreenTop: CGFloat? { screenFrames.first?.maxY }
    private(set) static var magnifiesOnHover = false
    private static var displayHandoff = DockDisplayHandoff()
    private static var pendingRail: RailChange?
    private static var restingDock: RestingDock?
    private static var pendingRestingFrame: (frame: CGRect, since: TimeInterval)?
    private static var iconSlots: [DockItemID: DockIconSlot] = [:]
    private static var visibleIcons: [RunningDockIcon] = []
    private static var drag = DockIconDrag<RunningDockIcon>()
    private static var dragGeometry: DockDragGeometryReads?
    private static var releasedIcon: (id: DockItemID, until: TimeInterval)?
    private(set) static var isDockVisible = false
    static var onWindowStatesChanged: (([pid_t: DockWindowState]) -> Void)?

    @discardableResult
    static func pointerPressed(at point: CGPoint) -> Bool {
        guard isDockVisible,
              let icon = visibleIcons.filter({ $0.icon.frame.contains(point) }).min(by: { first, second in
                  let a = first.icon.frame
                  let b = second.icon.frame
                  return hypot(a.midX - point.x, a.midY - point.y) < hypot(b.midX - point.x, b.midY - point.y)
              }) else { return false }
        drag.begin(item: icon, frame: icon.icon.frame, at: point)
        readMagnification()
        if let rail, !magnifiesOnHover {
            dragGeometry = DockDragGeometryReads(origin: rail.edge.along(icon.icon.frame))
        } else {
            dragGeometry = nil
        }
        return true
    }

    @discardableResult
    static func pointerDragged(to point: CGPoint) -> Bool {
        let began = drag.move(to: point)
        if drag.isDragging, let rail { dragGeometry?.include(rail.edge == .bottom ? point.x : point.y) }
        return began
    }

    static var draggedPlacement: (id: DockItemID, frame: CGRect, screen: CGRect)? {
        guard let source = drag.item, let rail, rail.screen == source.icon.screenFrame,
              let frame = drag.frame(near: source.icon.dockFrame, on: rail.screen) else { return nil }
        return (source.id, frame, rail.screen)
    }

    @discardableResult
    static func pointerReleased() -> Bool {
        dragGeometry = nil
        guard let icon = drag.end() else { return false }
        releasedIcon = (icon.id, ProcessInfo.processInfo.systemUptime + 0.45)
        invalidateRunningItems()
        return true
    }

    static func resetPointerTracking() {
        isDockVisible = false
        pendingWindowChanges.removeAll()
        _ = drag.end()
        dragGeometry = nil
        releasedIcon = nil
        visibleIcons.removeAll()
    }

    static func invalidateRunningItems() {
        refreshItemsAt = 0
    }

    static func dockMembershipMayChange() {
        invalidateRunningItems()
        cachedApps.removeAll(keepingCapacity: true)
        membershipMayBeChangingUntil = ProcessInfo.processInfo.systemUptime + 0.8
        followLayoutUntil = membershipMayBeChangingUntil
    }

    static func isFollowingLayout(at time: TimeInterval) -> Bool {
        time < followLayoutUntil
    }

    private static func readMagnification() {
        magnifiesOnHover = CFPreferencesGetAppBooleanValue("magnification" as CFString, "com.apple.dock" as CFString, nil)
    }

    // Use only cached screen geometry in mouse-move callbacks, including when
    // auto-hide or a full-screen app has retracted the Dock.
    static func edgeScreen(near point: CGPoint) -> CGRect? {
        screenFrames.first { screen in
            guard screen.contains(point) else { return false }
            switch rail?.edge {
            case .bottom: return point.y - screen.minY <= 10
            case .left: return point.x - screen.minX <= 10
            case .right: return screen.maxX - point.x <= 10
            case nil: return min(point.y - screen.minY, point.x - screen.minX, screen.maxX - point.x) <= 10
            }
        }
    }

    static func probeOtherDisplay(edgeScreen: CGRect?, at now: TimeInterval) -> Bool {
        guard let rail, screenFrames.count > 1 else { return false }
        let target = edgeScreen == rail.screen ? nil : edgeScreen
        displayHandoff.observe(edgeOf: target, at: now)
        return pendingRail != nil || displayHandoff.isProbing(at: now)
    }

    // Inspect the Dock rail, focused tile and one rotating tile. Keep the raw AX
    // snapshot from the full pass: adjusted AppKit coordinates are not comparable.
    static func layoutMayHaveChanged(frontmostPID: pid_t?) -> Bool {
        if (drag.item != nil && !drag.isDragging) || releasedIcon != nil { return true }
        guard let list = dockList?.element, let lastFrame = sampledListFrame,
              let currentFrame = frame(of: list), currentFrame == lastFrame else { return true }
        if pendingRail != nil || pendingRestingFrame != nil { return true }
        guard isDockVisible else { return false }
        if iconSlots.values.contains(where: \.needsConfirmation) { return true }
        refreshWindowCountsIfDue(at: ProcessInfo.processInfo.systemUptime)
        guard !runningItems.isEmpty else { return false }
        let activeID = frontmostPID.map(DockItemID.process)
        func changed(_ item: RunningItem) -> Bool {
            if drag.isDragging, drag.item?.id == item.id { return false }
            let current = frame(of: item.element)
            guard current != sampledItemFrames[item.id] else { return false }
            if drag.isDragging, let rail, let top = screenFrames.first?.maxY {
                // The ensuing snapshot must refresh this slot even when the
                // stationary pointer is elsewhere on the rail.
                if let cached = sampledItemFrames[item.id] { dragGeometry?.include(rail.edge.alongAX(cached, primaryTop: top)) }
                if let current { dragGeometry?.include(rail.edge.alongAX(current, primaryTop: top)) }
            }
            return true
        }
        let rotating = runningItems[probeIndex % runningItems.count]
        probeIndex = (probeIndex + 1) % runningItems.count
        if let activeID, activeID != rotating.id,
           let focused = runningItems.first(where: { $0.id == activeID }), changed(focused) {
            return true
        }
        return changed(rotating)
    }

    static func runningDockIcons(frontmost: NSRunningApplication?, frontmostPID: pid_t? = nil) -> [RunningDockIcon] {
        let wasVisible = isDockVisible
        isDockVisible = false
        let now = ProcessInfo.processInfo.systemUptime
        let mouseLocation = NSEvent.mouseLocation
        if drag.item != nil {
            if NSEvent.pressedMouseButtons & 1 == 0 {
                pointerReleased()
            } else {
                pointerDragged(to: mouseLocation)
            }
        }
        if let releasedIcon, now >= releasedIcon.until { self.releasedIcon = nil }
        let screens = NSScreen.screens.map(\.frame)
        screenFrames = screens
        guard let primary = screens.first, let (list, listFrame) = resolveDockList() else {
            return heldIconWhileDockIsUnavailable(on: screens)
        }
        let sameListFrame = sampledListFrame == listFrame
        sampledListFrame = listFrame
        let activePID = frontmostPID ?? frontmost?.processIdentifier
        let dock = appKitFrame(listFrame, primaryTop: primary.maxY)
        guard let rail = visibleRail(for: dock, screens: screens, now: now) else {
            return heldIconWhileDockIsUnavailable(on: screens)
        }
        isDockVisible = true
        if !wasVisible { nextWindowQueryAt = 0 }

        // During insertion/removal the AX item frames contain the intermediate
        // positions. A change of rail length also catches pinned/recent items
        // that appear without a workspace launch notification.
        let length = rail.edge == .bottom ? dock.width : dock.height
        if let previous = lastDockLength, abs(length - previous) > 0.1 {
            followLayoutUntil = max(followLayoutUntil, now + 0.35)
            // Lifting the held tile changes the rail length without introducing
            // an app. Its identity is already retained until mouse-up.
            if !drag.isDragging { refreshItemsAt = min(refreshItemsAt, now + 0.12) }
        }
        lastDockLength = length

        // Refresh membership separately from geometry. A Dock rearrangement or
        // delayed running-state update may happen without a workspace notification.
        let refreshingMembership = now >= refreshItemsAt
        if refreshingMembership {
            readMagnification()
            if let items: [AXUIElement] = attribute(of: list, key: kAXChildrenAttribute) {
                let previousPIDs = runningPIDs
                runningItems = applicationItems(in: items, frontmostPID: activePID, now: now)
                runningPIDs = Set(runningItems.compactMap { $0.identity?.pid })
                var ids = Set(runningItems.map(\.id))
                if let source = drag.item {
                    ids.insert(source.id)
                    if let pid = source.app?.processIdentifier { runningPIDs.insert(pid) }
                }
                if let releasedIcon {
                    ids.insert(releasedIcon.id)
                    if case let .process(pid) = releasedIcon.id { runningPIDs.insert(pid) }
                }
                pendingWindowChanges.formUnion(runningPIDs.subtracting(previousPIDs))
                windowStates = windowStates.filter { runningPIDs.contains($0.key) }
                iconSlots = iconSlots.filter { ids.contains($0.key) }
            }
            let recheckSoon = now < membershipMayBeChangingUntil || releasedIcon != nil ||
                (!drag.isDragging && isFollowingLayout(at: now))
            refreshItemsAt = now + (recheckSoon ? 0.12 : 3)
        }
        refreshWindowCountsIfDue(at: now)

        let source = drag.isDragging ? drag.item : nil
        var liveRegion: ClosedRange<CGFloat>?
        if let source, source.icon.screenFrame == rail.screen {
            let stable = sameListFrame && !refreshingMembership && !isFollowingLayout(at: now) &&
                pendingRail == nil && pendingRestingFrame == nil && rail.isFullyOnRail(dock) &&
                drag.frame(near: dock, on: rail.screen) != nil
            liveRegion = dragGeometry?.liveRegion(at: now, tileSize: source.icon.frame.width, stableRail: stable)
        }
        if source == nil || refreshingMembership { sampledItemFrames.removeAll(keepingCapacity: true) }
        var sentinel: DockItemID?
        if liveRegion != nil, !runningItems.isEmpty {
            sentinel = runningItems[probeIndex % runningItems.count].id
            probeIndex = (probeIndex + 1) % runningItems.count
        }
        var icons = runningItems.compactMap { item -> RunningDockIcon? in
            guard item.id != source?.id else { return nil }
            let itemFrame: CGRect
            let cached = sampledItemFrames[item.id]
            if let liveRegion, item.id != sentinel, let cached,
               !liveRegion.contains(rail.edge.alongAX(cached, primaryTop: primary.maxY)),
               iconSlots[item.id]?.needsConfirmation != true {
                itemFrame = cached
            } else if let fresh = frame(of: item.element) {
                itemFrame = fresh
                // Unexpected movement found by the sentinel or periodic pass
                // stays under observation, including its settling animation.
                if source != nil, sameListFrame, !isFollowingLayout(at: now), let cached, cached != fresh {
                    dragGeometry?.include(rail.edge.alongAX(fresh, primaryTop: primary.maxY))
                }
                sampledItemFrames[item.id] = fresh
            } else {
                sampledItemFrames.removeValue(forKey: item.id)
                if source != nil { refreshItemsAt = min(refreshItemsAt, now + 0.12) }
                return nil
            }
            let cell = appKitFrame(itemFrame, primaryTop: primary.maxY)
            guard let icon = iconInfo(cell: cell, dock: dock, rail: rail, id: item.id,
                                      now: now, mouseLocation: mouseLocation) else { return nil }
            let windows = item.identity.flatMap { windowStates[$0.pid] } ?? .unknown
            return RunningDockIcon(id: item.id, app: item.identity?.app, icon: icon, windowState: windows)
        }
        if let source, source.icon.screenFrame == rail.screen {
            let offset = (restingDock?.center ?? rail.edge.along(rail.screen)) - rail.edge.along(dock)
            let anchoredDock = rail.edge.translate(dock, by: offset)
            // AX reads can span a mouse sample. Place the held icon from the
            // latest pointer, independent of how long its neighbors took to read.
            drag.move(to: NSEvent.mouseLocation)
            if let frame = drag.frame(near: anchoredDock, on: rail.screen) {
                let icon = DockIconInfo(frame: frame, dockFrame: anchoredDock, screenFrame: rail.screen)
                let windows: DockWindowState
                if case let .process(pid) = source.id { windows = windowStates[pid] ?? source.windowState }
                else { windows = source.windowState }
                icons.append(RunningDockIcon(id: source.id, app: source.app, icon: icon,
                                            windowState: windows, isBeingDragged: true))
            }
        }
        visibleIcons = icons
        return icons
    }

    private static func heldIconWhileDockIsUnavailable(on screens: [CGRect]) -> [RunningDockIcon] {
        // A full-screen Dock can retract or temporarily lose its AX list before
        // mouse-up. The native drag image still follows the pointer on that rail.
        visibleIcons.removeAll(keepingCapacity: true)
        if let source = drag.item, screens.contains(source.icon.screenFrame),
           let placement = draggedPlacement {
            let info = DockIconInfo(frame: placement.frame, dockFrame: source.icon.dockFrame, screenFrame: placement.screen)
            let windows = source.app.flatMap { windowStates[$0.processIdentifier] } ?? source.windowState
            visibleIcons.append(RunningDockIcon(id: source.id, app: source.app, icon: info,
                                                windowState: windows, isBeingDragged: true))
        }
        return visibleIcons
    }

    // AX and WindowServer can both report the same close. Collect one run-loop
    // turn of changes and keep newly arriving events while a read is in flight.
    static func windowListChanged(for pid: pid_t) {
        guard runningPIDs.contains(pid), isDockVisible else { return }
        pendingWindowChanges.insert(pid)
        queueWindowCheck()
    }

    private static func queueWindowCheck() {
        guard !windowQueryInFlight, !windowCheckQueued, !pendingWindowChanges.isEmpty else { return }
        windowCheckQueued = true
        DispatchQueue.main.async {
            windowCheckQueued = false
            if isDockVisible { refreshWindowCountsIfDue(at: ProcessInfo.processInfo.systemUptime) }
        }
    }

    private static func refreshWindowCountsIfDue(at now: TimeInterval) {
        guard !windowQueryInFlight, !runningPIDs.isEmpty else { return }
        let pids = runningPIDs
        let requested = pendingWindowChanges.intersection(pids)
        pendingWindowChanges.removeAll(keepingCapacity: true)
        // Give a signalled app first turn, while bounding how long a stream of
        // events can postpone the full reconciliation.
        let fullQuery = now >= nextWindowQueryAt && (requested.isEmpty || now - nextWindowQueryAt > 0.25)
        let checkOrder = windowOrderCheckInterval != nil && now >= nextWindowOrderCheckAt
        guard fullQuery || !requested.isEmpty || checkOrder else { return }
        if fullQuery {
            nextWindowQueryAt = now + 10
        }
        if fullQuery || requested.isEmpty { nextWindowOrderCheckAt = now + (windowOrderCheckInterval ?? 0.65) }
        windowQueryInFlight = true
        let orderSignals = orderObserver
        windowQueryQueue.async(qos: requested.isEmpty ? .utility : .userInitiated) {
            var targets = requested
            if !fullQuery && targets.isEmpty {
                targets = windowCounter.ownersOfMissingWindows()
                if targets.isEmpty {
                    DispatchQueue.main.async {
                        windowQueryInFlight = false
                        queueWindowCheck()
                    }
                    return
                }
            }
            windowObserver.keepProcesses(pids)
            let results = windowCounter.states(for: pids, refreshing: fullQuery ? nil : targets)
            orderSignals?.watch(windowCounter.windowOwners)
            let quickFallback = orderSignals == nil && !windowCounter.unobservedDocumentIDs.isEmpty
            let interval: TimeInterval? = windowCounter.windowOwners.isEmpty ? nil : (quickFallback ? 0.25 : 0.65)
            DispatchQueue.main.async {
                windowOrderCheckInterval = interval
                var changed: [pid_t: DockWindowState] = [:]
                for (pid, state) in results where runningPIDs.contains(pid) && state != .unknown && state != windowStates[pid] {
                    // A signal received during a background sweep gets its own
                    // fresh inventory. Avoid briefly drawing the older snapshot.
                    if fullQuery && pendingWindowChanges.contains(pid) { continue }
                    windowStates[pid] = state
                    changed[pid] = state
                }
                windowQueryInFlight = false
                if !changed.isEmpty { onWindowStatesChanged?(changed) }
                queueWindowCheck()
            }
        }
    }

    private static func resolveDockList() -> (AXUIElement, CGRect)? {
        if let dockList, let dockFrame = frame(of: dockList.element) {
            return (dockList.element, dockFrame)
        }

        dockList = nil
        runningItems.removeAll()
        runningPIDs.removeAll()
        sampledListFrame = nil
        sampledItemFrames.removeAll()
        invalidateRunningItems()
        guard let dockPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
            .first?.processIdentifier else { return nil }
        let dock = AXUIElementCreateApplication(dockPID)
        AXUIElementSetMessagingTimeout(dock, 0.12)

        guard let children: [AXUIElement] = attribute(of: dock, key: kAXChildrenAttribute) else { return nil }
        for list in children {
            guard attribute(of: list, key: kAXRoleAttribute) == kAXListRole else { continue }
            AXUIElementSetMessagingTimeout(list, 0.12)
            guard let dockFrame = frame(of: list) else { continue }
            dockList = (dockPID, list)
            return (list, dockFrame)
        }
        return nil
    }

    private static let itemAttributes = [
        kAXSubroleAttribute, kAXIsApplicationRunningAttribute, kAXURLAttribute, kAXTitleAttribute
    ] as CFArray

    private static func applicationItems(
        in items: [AXUIElement], frontmostPID: pid_t?, now: TimeInterval
    ) -> [RunningItem] {
        // Resolve metadata only for Dock applications. Workspace lifecycle events
        // clear this cache immediately; the deadline also recovers missed events.
        if now >= refreshAppCacheAt {
            cachedApps.removeAll(keepingCapacity: true)
            refreshAppCacheAt = now + 15
        }
        var matched = Set<pid_t>()
        var unmatchedTiles = Set<DockAppKey>()
        return items.compactMap { item in
            AXUIElementSetMessagingTimeout(item, 0.12)
            guard let metadata = dockAppMetadata(item), metadata.running != false,
                  let key = metadata.url.map({ DockAppKey.url($0.standardizedFileURL) }) ?? metadata.title.map(DockAppKey.name)
            else { return nil }
            // AX reports whether the app is running even when the user hides
            // native indicators. If AX omits the flag, verify the process itself
            // before attributing a background marker to a pinned copy.
            let available = matchingApps(key: key, title: metadata.title).filter { candidate in
                guard !matched.contains(candidate.pid), !candidate.app.isTerminated else { return false }
                if metadata.running == true { return true }
                if case let .url(url) = key { return candidate.app.bundleURL?.standardizedFileURL == url }
                return candidate.pid == frontmostPID
            }
            if let identity = available.first(where: { $0.pid == frontmostPID }) ?? available.first {
                matched.insert(identity.pid)
                return RunningItem(id: .process(identity.pid), identity: identity, element: item)
            }
            // Some running tiles have no resolvable main process. They retain a
            // marker with an unknown window count and cannot receive the glow.
            guard metadata.running == true, unmatchedTiles.insert(key).inserted else { return nil }
            return RunningItem(id: .tile(key), identity: nil, element: item)
        }
    }

    private static func dockAppMetadata(_ item: AXUIElement) -> (running: Bool?, url: URL?, title: String?)? {
        var values: CFArray?
        let status = AXUIElementCopyMultipleAttributeValues(item, itemAttributes, [], &values)
        if status == .success, let fields = values as? [AnyObject], fields.count == 4 {
            guard fields[0] as? String == kAXApplicationDockItemSubrole else { return nil }
            return (fields[1] as? Bool, fields[2] as? URL, fields[3] as? String)
        }
        guard status == .notImplemented || status == .attributeUnsupported,
              attribute(of: item, key: kAXSubroleAttribute) == kAXApplicationDockItemSubrole else { return nil }
        return (attribute(of: item, key: kAXIsApplicationRunningAttribute),
                attribute(of: item, key: kAXURLAttribute), attribute(of: item, key: kAXTitleAttribute))
    }

    private static func matchingApps(key: DockAppKey, title: String?) -> [AppIdentity] {
        if let cached = cachedApps[key] { return cached }
        let apps: [NSRunningApplication]
        switch key {
        case let .url(url):
            if let identifier = Bundle(url: url)?.bundleIdentifier {
                let candidates = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
                let exact = candidates.filter { $0.bundleURL?.standardizedFileURL == url }
                if candidates.isEmpty {
                    apps = NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.standardizedFileURL == url }
                } else {
                    apps = exact.isEmpty ? candidates : exact
                }
            } else {
                // Unusual bundles may lack an identifier. Prefer a path match,
                // then fall back to the Dock item's localized title.
                let all = NSWorkspace.shared.runningApplications
                let exact = all.filter { $0.bundleURL?.standardizedFileURL == url }
                apps = exact.isEmpty ? all.filter { title != nil && $0.localizedName == title } : exact
            }
        case let .name(name):
            apps = NSWorkspace.shared.runningApplications.filter { $0.localizedName == name }
        }
        let identities = apps.map(AppIdentity.init)
        if !identities.isEmpty { cachedApps[key] = identities }
        return identities
    }

    private static func visibleRail(for dock: CGRect, screens: [CGRect], now: TimeInterval) -> Rail? {
        let edges: [Edge] = dock.width >= dock.height ? [.bottom] : [.left, .right]
        let candidates = screens.flatMap { screen in edges.map { Rail(screen: screen, edge: $0) } }
        let settled = candidates.first { candidate in
            candidate.containsVisibleDock(dock) &&
                abs(candidate.edge.along(candidate.screen) - candidate.edge.along(dock)) <= 12
        }

        guard let current = rail, candidates.contains(current) else {
            rail = settled
            pendingRail = nil
            if let settled { recordRestingDock(dock, on: settled) }
            return settled
        }

        if let settled, settled != current {
            pendingRestingFrame = nil
            // During a Space swipe, AX can travel across an adjacent screen.
            // Keep the settling interval unless the pointer actually visited
            // the destination's Dock edge and AX independently agrees.
            if !displayHandoff.confirms(settled.screen, at: now) {
                if pendingRail?.rail != settled {
                    pendingRail = RailChange(rail: settled, since: now)
                }
                guard let pendingRail, now - pendingRail.since >= 0.16 else { return nil }
            }
            rail = settled
            self.pendingRail = nil
            recordRestingDock(dock, on: settled)
            return settled
        }

        pendingRail = nil
        // At launch we may have seen only part of the Dock. Reacquire its
        // reference once the complete rail holds still on the physical screen.
        let distance = current.edge.outerDistance(of: dock, from: current.screen)
        let center = current.edge.along(dock)
        if let baseline = restingDock, current.isFullyOnRail(dock),
           abs(distance - baseline.outerDistance) > 0.5 || abs(center - baseline.center) > 0.5 {
            if let pending = pendingRestingFrame, pending.frame == dock {
                if now - pending.since >= 0.24 {
                    restingDock = RestingDock(center: center, outerDistance: distance)
                    pendingRestingFrame = nil
                }
            } else { pendingRestingFrame = (dock, now) }
        } else { pendingRestingFrame = nil }
        return current.containsVisibleDock(dock) ? current : nil
    }

    private static func recordRestingDock(_ dock: CGRect, on rail: Rail) {
        lastDockLength = nil
        refreshItemsAt = 0
        displayHandoff = DockDisplayHandoff()
        // AX items now belong to this rail. Seed their slots from this same
        // snapshot rather than waiting for each one to settle independently.
        followLayoutUntil = max(followLayoutUntil, ProcessInfo.processInfo.systemUptime + 0.25)
        pendingRestingFrame = nil
        restingDock = RestingDock(
            center: rail.edge.along(dock),
            outerDistance: rail.edge.outerDistance(of: dock, from: rail.screen)
        )
        iconSlots.removeAll(keepingCapacity: true)
    }

    private static func iconInfo(
        cell: CGRect, dock: CGRect, rail: Rail, id: DockItemID,
        now: TimeInterval, mouseLocation: CGPoint
    ) -> DockIconInfo? {
        // Accessibility reports the whole Dock moving sideways during a Space swipe.
        // Take the item's slot relative to the Dock, then place that slot on the
        // physical rail. Keep depth changes so the glow follows a sinking Dock.
        let offset = (restingDock?.center ?? rail.edge.along(rail.screen)) - rail.edge.along(dock)
        let anchoredDock = rail.edge.translate(dock, by: offset)
        let anchoredCell = rail.edge.translate(cell, by: offset)

        let side = min(anchoredCell.width, anchoredCell.height)
        let indicatorStrip = max(anchoredCell.width, anchoredCell.height) - side
        let iconInset = min(2.5, indicatorStrip * 0.20)
        let iconOrigin: CGPoint
        // A bottom Dock cell includes artwork padding above the icon as well as
        // room for the running dot below it. Its midpoint aligns with the artwork.
        switch rail.edge {
        case .bottom:
            iconOrigin = CGPoint(x: anchoredCell.midX - side / 2, y: anchoredCell.midY - side / 2)
        case .left:
            iconOrigin = CGPoint(x: anchoredCell.maxX - side - iconInset, y: anchoredCell.midY - side / 2)
        case .right:
            iconOrigin = CGPoint(x: anchoredCell.minX + iconInset, y: anchoredCell.midY - side / 2)
        }

        let reportedIcon = CGRect(origin: iconOrigin, size: CGSize(width: side, height: side))
        if releasedIcon?.id == id {
            guard anchoredDock.insetBy(dx: -2, dy: -2)
                .contains(CGPoint(x: reportedIcon.midX, y: reportedIcon.midY)) else { return nil }
            iconSlots[id, default: DockIconSlot()].accept(.init(
                center: rail.edge.along(reportedIcon),
                depth: rail.edge.centerDepth(of: reportedIcon, from: rail.screen),
                side: reportedIcon.width
            ))
            releasedIcon = nil
            return DockIconInfo(frame: reportedIcon, dockFrame: anchoredDock, screenFrame: rail.screen)
        }
        let pointerNearDock = anchoredDock.insetBy(dx: -36, dy: -36).contains(mouseLocation)
        guard let icon = stabilizeIcon(
            reportedIcon, dock: dock, rail: rail, id: id, now: now,
            trackHover: pointerNearDock && abs(offset) <= 12
        ), icon.intersects(rail.screen) else { return nil }
        return DockIconInfo(frame: icon, dockFrame: anchoredDock, screenFrame: rail.screen)
    }

    private static func stabilizeIcon(
        _ icon: CGRect, dock: CGRect, rail: Rail, id: DockItemID, now: TimeInterval, trackHover: Bool
    ) -> CGRect? {
        guard let restingDock else { return icon }
        let edge = rail.edge
        let retreat = restingDock.outerDistance - edge.outerDistance(of: dock, from: rail.screen)
        let iconDepth = edge.centerDepth(of: icon, from: rail.screen)
        let center = edge.along(icon)
        let previousDepth = iconSlots[id]?.restingDepth(for: icon.width)
        let sample = DockIconSlot.Sample(center: center, depth: iconDepth, side: icon.width)
        guard let proposedCenter = iconSlots[id, default: DockIconSlot()].center(
            for: sample, at: now, retreat: retreat, aligned: abs(restingDock.center - edge.along(dock)) <= 12,
            fullyOnRail: rail.isFullyOnRail(dock), reflowing: isFollowingLayout(at: now), hovering: trackHover
        ) else { return nil }
        let positioned = edge.translate(icon, by: proposedCenter - center)
        guard retreat > 1 else { return positioned }
        // The AX item can stay at its resting depth while the AX Dock list sinks.
        // Limit it to the translated resting slot, without applying retreat twice
        // when both Accessibility frames already move together.
        let dockInnerEdge = edge.visibleDepth(of: dock, on: rail.screen)
        let maximumDepth = previousDepth.map { $0 - retreat } ?? (dockInnerEdge - icon.width / 2)
        return edge.moveInward(positioned, by: min(0, maximumDepth - iconDepth))
    }

    private static func appKitFrame(_ frame: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: primaryTop - frame.maxY, width: frame.width, height: frame.height)
    }

    private static func attribute<T>(of element: AXUIElement, key: String) -> T? {
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &ref) == .success else { return nil }
        return ref as? T
    }

    private static let frameAttributes = [kAXPositionAttribute, kAXSizeAttribute] as CFArray

    private static func frame(of element: AXUIElement) -> CGRect? {
        var result: CFArray?
        let status = AXUIElementCopyMultipleAttributeValues(element, frameAttributes, [], &result)
        let values: [CFTypeRef]
        if status == .success, let batch = result as? [AnyObject], batch.count == 2 {
            values = batch
        } else {
            guard status == .notImplemented || status == .attributeUnsupported,
                  let position: CFTypeRef = attribute(of: element, key: kAXPositionAttribute),
                  let size: CFTypeRef = attribute(of: element, key: kAXSizeAttribute) else { return nil }
            values = [position, size]
        }

        guard CFGetTypeID(values[0]) == AXValueGetTypeID(),
              CFGetTypeID(values[1]) == AXValueGetTypeID() else { return nil }

        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(values[0] as! AXValue, .cgPoint, &origin),
              AXValueGetValue(values[1] as! AXValue, .cgSize, &size),
              origin.x.isFinite, origin.y.isFinite,
              size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0 else { return nil }

        return CGRect(origin: origin, size: size)
    }
}
