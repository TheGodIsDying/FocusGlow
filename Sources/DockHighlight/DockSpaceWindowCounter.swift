import AppKit
import ApplicationServices
import Darwin

/// Accessed only on the serial window-query queue.
final class DockSpaceWindowCounter {
    var onWindowElements: ((pid_t, [AXUIElement]) -> Void)?
    private(set) var unobservedDocumentIDs = Set<CGWindowID>()
    private(set) var windowOwners: [CGWindowID: pid_t] = [:]

    private struct ProcessWindows {
        var documents: [CGWindowID: AXUIElement] = [:]
        var minimized = Set<CGWindowID>()
        var excluded = Set<CGWindowID>()
        var inferred = Set<CGWindowID>()
        var withoutObserver = Set<CGWindowID>()
    }

    private static let appAttributes = [kAXWindowsAttribute, kAXFocusedWindowAttribute, kAXMainWindowAttribute] as CFArray
    private static let windowAttributes = [kAXRoleAttribute, kAXSubroleAttribute, kAXMinimizedAttribute, kAXModalAttribute] as CFArray
    private let tags = WindowServerDocumentTags()
    private var processes: [pid_t: ProcessWindows] = [:]
    private var orderedDocuments = Set<CGWindowID>()
    private var lastOffSpaceIDs = Set<CGWindowID>()
    private var offSpaceDocuments: [pid_t: Set<CGWindowID>] = [:]
    private var unclassifiedByPID: [pid_t: Set<CGWindowID>]? = [:]
    private var retryInventoryAfter = TimeInterval.infinity

    /// Closing a retained NSWindow need not destroy its AX element. Detect
    /// disappearances with one WindowServer read, including on inactive Spaces.
    func ownersOfMissingWindows() -> Set<pid_t> {
        guard !windowOwners.isEmpty,
              let numbers = NSWindow.windowNumbers(options: [.allApplications, .allSpaces]) else { return [] }
        let present = Set(numbers.lazy.map(\.uint32Value)).intersection(windowOwners.keys)
        let missing = orderedDocuments.subtracting(present)
        orderedDocuments = present
        return Set(missing.compactMap { windowOwners[$0] })
    }

    func states(for pids: Set<pid_t>, refreshing requested: Set<pid_t>? = nil) -> [pid_t: DockWindowState] {
        processes = processes.filter { pids.contains($0.key) }
        let ordered = NSWindow.windowNumbers(options: [.allApplications, .allSpaces]).map { Set($0.map(\.uint32Value)) }
        var inventoryComplete = false
        var unclassified: [pid_t: Set<CGWindowID>]?
        if let ordered, let current = NSWindow.windowNumbers(options: [.allApplications]) {
            inventoryComplete = updateOffSpaceDocuments(ordered.subtracting(current.lazy.map(\.uint32Value)))
            unclassified = unclassifiedByPID
        }
        var results: [pid_t: DockWindowState] = [:]
        for pid in requested?.intersection(pids) ?? pids {
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.10)
            var process = processes[pid] ?? ProcessWindows()
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(app, Self.appAttributes, [], &values) == .success,
                  let attributes = values as? [AnyObject], attributes.count == 3 else {
                if let ordered {
                    process.withoutObserver.formIntersection(ordered)
                    processes[pid] = process
                }
                continue
            }
            let listed = attributes[0] as? [AXUIElement]
            let extras = attributes.dropFirst().compactMap(Self.element)
            let listedElements = Set(listed ?? [])
            var seen = Set<AXUIElement>()
            var published: [CGWindowID: AXUIElement] = [:]
            var minimized = Set<CGWindowID>()
            var unorderedButOpen = Set<CGWindowID>()
            var withoutID: [AXUIElement] = []
            var liveNumbered = Set<CGWindowID>()
            var liveUnnumbered = 0
            var uncertain = false
            // Minimized windows may disappear from the ordered list. Keep a
            // previously minimized document only while its AX state still agrees.
            let formerMinimized = process.minimized.compactMap { process.documents[$0] }
            for window in (listed ?? []) + extras + formerMinimized {
                guard seen.insert(window).inserted else { continue }
                AXUIElementSetMessagingTimeout(window, 0.10)
                let id = AccessibilityWindowID.of(window)
                guard let info = Self.classification(window) else {
                    if listedElements.contains(window) { uncertain = true }
                    continue
                }
                guard info.document else {
                    if let id { process.excluded.insert(id) }
                    continue
                }
                if let id {
                    process.excluded.remove(id)
                    published[id] = window
                    if info.minimized { minimized.insert(id) }
                    else if let ordered, !ordered.contains(id), listedElements.contains(window),
                            NSRunningApplication(processIdentifier: pid)?.isHidden == true {
                        unorderedButOpen.insert(id)
                    }
                    if ordered?.contains(id) == true || minimized.contains(id) || unorderedButOpen.contains(id) {
                        liveNumbered.insert(id)
                    }
                } else {
                    withoutID.append(window)
                    if info.minimized || listedElements.contains(window) { liveUnnumbered += 1 }
                }
                if liveNumbered.count + liveUnnumbered >= DockWindowState.fiveOrMore.rawValue {
                    // No more role queries can change a 5+ marker. Keep unseen
                    // minimized handles for the next pass that needs an exact count.
                    for id in process.minimized {
                        if let previous = process.documents[id], !seen.contains(previous) { minimized.insert(id) }
                    }
                    break
                }
            }
            let unordered = minimized.union(unorderedButOpen)
            let inferred = inventoryComplete && AccessibilityWindowID.isAvailable && withoutID.isEmpty ? offSpaceDocuments[pid] ?? [] : []
            // A failed style query leaves the identity of previously verified
            // documents intact. The ordered list still detects their closure.
            var remembered = Set(process.documents.keys)
            if !inventoryComplete { remembered.formUnion(process.inferred) }
            let unresolved = unclassified?[pid]?.subtracting(remembered)
                .subtracting(published.keys).subtracting(process.excluded)
            if unclassified == nil || unresolved?.isEmpty == false { uncertain = true }
            let state = DockWindowState.reconciled(
                published: Set(published.keys), minimized: unordered, remembered: remembered,
                inferred: inferred, excluded: process.excluded, ordered: ordered, unnumbered: withoutID.count,
                complete: !uncertain && (listed != nil || !published.isEmpty || !inferred.isEmpty || !remembered.isEmpty)
            )
            results[pid] = state
            process.documents.merge(published) { _, fresh in fresh }
            if let ordered {
                process.excluded.formIntersection(ordered)
                process.documents = process.documents.filter {
                    (ordered.contains($0.key) || unordered.contains($0.key)) && !process.excluded.contains($0.key)
                }
                process.inferred = (inventoryComplete ? inferred : process.inferred)
                    .intersection(ordered).subtracting(process.excluded)
                process.withoutObserver = process.inferred.subtracting(process.documents.keys)
            }
            process.minimized = minimized
            processes[pid] = process
            onWindowElements?(pid, Array(process.documents.values) + withoutID)
        }
        // A targeted read updates one process. Keep the other processes' signal
        // subscriptions and fallback checks live until their own reconciliation.
        var owners: [CGWindowID: pid_t] = [:]
        var unobserved = Set<CGWindowID>()
        for (pid, process) in processes {
            for id in process.documents.keys { owners[id] = pid }
            for id in process.inferred { owners[id] = pid }
            unobserved.formUnion(process.withoutObserver)
        }
        windowOwners = owners
        // A targeted inventory must not consume another app's pending close.
        // Minimized or hidden windows can stay unordered across many probes.
        orderedDocuments.formIntersection(owners.keys)
        if let ordered { orderedDocuments.formUnion(ordered.intersection(owners.keys)) }
        unobservedDocumentIDs = unobserved
        return results
    }

    private static func element(_ value: AnyObject) -> AXUIElement? {
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func flag(_ value: AnyObject) -> Bool? {
        if let flag = value as? Bool { return flag }
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var error = AXError.failure
        guard AXValueGetValue(value as! AXValue, .axError, &error) else { return nil }
        return error == .noValue || error == .attributeUnsupported ? false : nil
    }

    private static func classification(_ window: AXUIElement) -> (document: Bool, minimized: Bool)? {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(window, windowAttributes, [], &values) == .success,
              let fields = values as? [AnyObject], fields.count == 4,
              let role = fields[0] as? String else { return nil }
        guard role == kAXWindowRole else { return (false, false) }
        guard let subrole = fields[1] as? String else { return nil }
        if subrole == kAXStandardWindowSubrole { return (true, flag(fields[2]) == true) }
        guard subrole == kAXDialogSubrole else { return (false, false) }
        guard let minimized = flag(fields[2]) else { return nil }
        guard minimized else { return (false, false) }
        return flag(fields[3]).map { (!$0, true) }
    }

    /// Only ordered windows on inactive Spaces need a WindowServer fallback.
    /// Cache the batch while that set is unchanged; ordinary AX state stays live.
    private func updateOffSpaceDocuments(_ ids: Set<CGWindowID>) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        guard ids != lastOffSpaceIDs || now >= retryInventoryAfter else { return unclassifiedByPID?.isEmpty == true }
        let sameIDs = ids == lastOffSpaceIDs
        lastOffSpaceIDs = ids
        let eligible = ids.isEmpty ? [] : tags?.documents(in: ids)
        if let eligible, let owners = Self.normalWindowOwners(eligible) {
            offSpaceDocuments = owners
            unclassifiedByPID = [:]
            retryInventoryAfter = .infinity
            return true
        }
        // A public descriptor identifies the owner, but cannot distinguish an
        // inactive document from a toolbar. Only that owner's count is partial.
        if !sameIDs || unclassifiedByPID == nil { unclassifiedByPID = Self.normalWindowOwners(ids) }
        offSpaceDocuments = [:]
        retryInventoryAfter = tags == nil && unclassifiedByPID != nil ? .infinity : now + 2
        return unclassifiedByPID?.isEmpty == true
    }

    private static func normalWindowOwners(_ ids: Set<CGWindowID>) -> [pid_t: Set<CGWindowID>]? {
        if ids.isEmpty { return [:] }
        // CoreGraphics takes raw window IDs; SkyLight's query takes boxed numbers.
        guard let raw = CFArrayCreateMutable(nil, ids.count, nil) else { return nil }
        for id in ids { CFArrayAppendValue(raw, UnsafeRawPointer(bitPattern: UInt(id))) }
        guard let info = CGWindowListCreateDescriptionFromArray(raw) as? [[String: Any]],
              info.count == ids.count else { return nil }
        var owners: [pid_t: Set<CGWindowID>] = [:]
        for row in info where row[kCGWindowLayer as String] as? Int == 0 {
            guard let id = row[kCGWindowNumber as String] as? CGWindowID,
                  let pid = row[kCGWindowOwnerPID as String] as? pid_t else { return nil }
            owners[pid, default: []].insert(id)
        }
        return owners
    }
}

/// Window styles are used only for windows missing from the public per-app
/// accessibility list. Toolbar surfaces can be ordered on layer zero as well.
private final class WindowServerDocumentTags {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Query = @convention(c) (Int32, CFArray, Int32) -> Unmanaged<CFTypeRef>?
    private typealias Iterator = @convention(c) (CFTypeRef) -> Unmanaged<CFTypeRef>?
    private typealias Advance = @convention(c) (CFTypeRef) -> Bool
    private typealias ReadID = @convention(c) (CFTypeRef) -> UInt32
    private typealias ReadFlags = @convention(c) (CFTypeRef) -> UInt64
    private typealias ReadLevel = @convention(c) (CFTypeRef) -> Int32

    private let library: UnsafeMutableRawPointer
    private let connection: Int32
    private let query: Query
    private let iterator: Iterator
    private let advance: Advance
    private let windowID: ReadID
    private let parentID: ReadID
    private let flags: ReadFlags
    private let level: ReadLevel

    init?() {
        guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW | RTLD_LOCAL) else { return nil }
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(library, name).map { unsafeBitCast($0, to: type) }
        }
        guard let connect = symbol("SLSMainConnectionID", Connection.self),
              let query = symbol("SLSWindowQueryWindows", Query.self),
              let iterator = symbol("SLSWindowQueryResultCopyWindows", Iterator.self),
              let advance = symbol("SLSWindowIteratorAdvance", Advance.self),
              let windowID = symbol("SLSWindowIteratorGetWindowID", ReadID.self),
              let parentID = symbol("SLSWindowIteratorGetParentID", ReadID.self),
              let flags = symbol("SLSWindowIteratorGetTags", ReadFlags.self),
              let level = symbol("SLSWindowIteratorGetLevel", ReadLevel.self) else {
            dlclose(library)
            return nil
        }
        self.library = library
        self.connection = connect()
        self.query = query
        self.iterator = iterator
        self.advance = advance
        self.windowID = windowID
        self.parentID = parentID
        self.flags = flags
        self.level = level
    }

    func documents(in ids: Set<CGWindowID>) -> Set<CGWindowID>? {
        let boxed = ids.map { NSNumber(value: $0) } as CFArray
        guard let query = query(connection, boxed, Int32(ids.count))?.takeRetainedValue(),
              let rows = iterator(query)?.takeRetainedValue() else { return nil }
        var documents = Set<CGWindowID>()
        let document: UInt64 = 1
        let floatingAttachedOrModal: UInt64 = (1 << 1) | (1 << 7) | (1 << 31)
        while advance(rows) {
            let tags = flags(rows)
            if level(rows) == 0 && parentID(rows) == 0 && tags & document != 0 && tags & floatingAttachedOrModal == 0 {
                documents.insert(windowID(rows))
            }
        }
        return documents
    }

    deinit { dlclose(library) }
}
