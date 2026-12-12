#if os(macOS)
import AppKit
import SwiftUI
import NotesCore

/// Optional fixture instrumentation. The shipped environment is nil, so normal
/// windows create no probe views or retained diagnostic action closures.
@MainActor
final class WorkspaceDiagnosticControls {
    @MainActor
    final class Control {
        fileprivate weak var view: NSView?
        fileprivate var action: (() -> Void)?
        fileprivate(set) var hover: ((CGPoint?) -> Void)?
        fileprivate(set) var source: (() -> NSItemProvider)?
        fileprivate(set) var drop: (([NSItemProvider], CGPoint) -> Bool)?
        fileprivate var setText: ((String) -> Void)?
        fileprivate(set) var isEnabled: Bool
        fileprivate(set) var value: String?
        fileprivate let mountOrder: Int

        fileprivate init(view: NSView, enabled: Bool, value: String?, action: (() -> Void)?, mountOrder: Int) {
            self.view = view; self.isEnabled = enabled; self.value = value; self.action = action
            self.mountOrder = mountOrder
        }

        func frame(in root: NSView) -> NSRect? {
            guard let view, view.window != nil, view.window === root.window,
                  !view.isHiddenOrHasHiddenAncestor else { return nil }
            return view.convert(view.bounds, to: root)
        }

        @discardableResult
        func perform() -> Bool {
            guard isEnabled, let view, view.window != nil, view.superview != nil,
                  !view.isHiddenOrHasHiddenAncestor, view.bounds.width > 0, view.bounds.height > 0,
                  let action else { return false }
            action()
            return true
        }

        @discardableResult
        func replaceText(with text: String) -> Bool {
            guard isEnabled, let view, view.window != nil, !view.isHiddenOrHasHiddenAncestor, let setText else { return false }
            setText(text)
            return true
        }

        fileprivate func clearActions() {
            action = nil
            hover = nil
            source = nil
            drop = nil
            setText = nil
        }
    }

    private var mounted: [String: [ObjectIdentifier: Control]] = [:]
    private var nextMountOrder = 0
    let rendersOpaqueWorkspaceChrome: Bool

    init(rendersOpaqueWorkspaceChrome: Bool = false) {
        self.rendersOpaqueWorkspaceChrome = rendersOpaqueWorkspaceChrome
    }

    func removeAll() {
        for entries in mounted.values { for control in entries.values { control.clearActions() } }
        mounted.removeAll()
    }

    func control(_ identifier: String) -> Control? {
        mounted[identifier]?.values.filter { control in
            guard let view = control.view else { return false }
            return view.window != nil && view.superview != nil && !view.isHiddenOrHasHiddenAncestor
        }.max { $0.mountOrder < $1.mountOrder }
    }

    fileprivate func register(_ identifier: String, view: NSView, enabled: Bool, value: String?, action: (() -> Void)?,
                              source: (() -> NSItemProvider)?, drop: (([NSItemProvider], CGPoint) -> Bool)?,
                              hover: ((CGPoint?) -> Void)?, setText: ((String) -> Void)?) {
        let ownerID = ObjectIdentifier(view)
        let control: Control
        if let existing = mounted[identifier]?[ownerID] {
            control = existing
            control.isEnabled = enabled; control.value = value; control.action = action
        } else {
            nextMountOrder += 1
            control = Control(view: view, enabled: enabled,
                value: value, action: action, mountOrder: nextMountOrder)
            mounted[identifier, default: [:]][ownerID] = control
        }
        control.hover = hover
        control.source = source
        control.drop = drop
        control.setText = setText
    }

    fileprivate func remove(_ identifier: String, owner: NSView) {
        // Updates and dismantles from two sheet-ID subtrees can interleave.
        // Retain each actual view independently so an outgoing late update and
        // removal cannot displace or erase its already mounted successor.
        mounted[identifier]?.removeValue(forKey: ObjectIdentifier(owner))?.clearActions()
        if mounted[identifier]?.isEmpty == true { mounted.removeValue(forKey: identifier) }
    }
}

private struct WorkspaceDiagnosticControlsKey: EnvironmentKey {
    static let defaultValue: WorkspaceDiagnosticControls? = nil
}

extension EnvironmentValues {
    var workspaceDiagnosticControls: WorkspaceDiagnosticControls? {
        get { self[WorkspaceDiagnosticControlsKey.self] }
        set { self[WorkspaceDiagnosticControlsKey.self] = newValue }
    }
}

/// A noninteractive background on the real SwiftUI control records its actual
/// native allocation and the very same action/enablement supplied to Button.
/// It neither changes layout nor simulates mouse/AX delivery by the OS.
struct WorkspaceDiagnosticControlProbe: NSViewRepresentable {
    let controls: WorkspaceDiagnosticControls
    let identifier: String
    var enabled = true
    var value: String? = nil
    var action: (() -> Void)? = nil
    var source: (() -> NSItemProvider)? = nil
    var drop: (([NSItemProvider], CGPoint) -> Bool)? = nil
    var hover: ((CGPoint?) -> Void)? = nil
    var setText: ((String) -> Void)? = nil

    func makeNSView(context: Context) -> ProbeView {
        let view = ProbeView(frame: .zero)
        configure(view)
        return view
    }

    func updateNSView(_ view: ProbeView, context: Context) { configure(view) }

    static func dismantleNSView(_ view: ProbeView, coordinator: ()) { view.detach() }

    private func configure(_ view: ProbeView) {
        if view.controls !== controls || view.registeredID != identifier { view.detach() }
        view.controls = controls; view.registeredID = identifier
        controls.register(identifier, view: view, enabled: enabled, value: value, action: action,
                          source: source, drop: drop, hover: hover, setText: setText)
    }

    @MainActor
    final class ProbeView: NSView {
        weak var controls: WorkspaceDiagnosticControls?
        var registeredID: String?
        override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override init(frame: NSRect) {
            super.init(frame: frame)
            setAccessibilityElement(false)
            setAccessibilityHidden(true)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
        func detach() {
            if let registeredID { controls?.remove(registeredID, owner: self) }
            controls = nil; registeredID = nil
        }
    }
}

/// Exercises the real workspace hierarchy with isolated storage and an
/// offscreen window. No user preferences, global events, or pointer moves.
@MainActor
enum WorkspaceDiagnostics {
    struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    /// Observe callback state after real run-loop turns. Geometry is deliberately
    /// absent from readiness: the caller must assess the first completed state.
    private static func observeCallbackCompletion<Snapshot>(
        start: TimeInterval, timeout: TimeInterval = 5,
        clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        advanceTurn: ((TimeInterval) -> Void)? = nil,
        snapshot: () -> Snapshot, isReady: (Snapshot) -> Bool,
        observe: (Snapshot, TimeInterval, TimeInterval, Bool) -> Void
    ) -> (snapshot: Snapshot, elapsed: TimeInterval, completed: Bool) {
        let deadline = start + timeout
        var previous = start
        var value = snapshot()
        let initialTime = clock()
        observe(value, initialTime - start, initialTime - previous, false)
        previous = initialTime
        while clock() < deadline {
            let remaining = deadline - clock()
            if let advanceTurn { advanceTurn(remaining) }
            else { RunLoop.main.run(until: Date(timeIntervalSinceNow: min(0.016, max(0, remaining)))) }
            let now = clock()
            value = snapshot()
            observe(value, now - start, now - previous, true)
            previous = now
            if now < deadline && isReady(value) { return (value, now - start, true) }
        }
        return (value, clock() - start, false)
    }

    /// Exercise the mounted Mac drag source without starting a system drag session
    /// that would track the desktop pointer. The release is replayed from its
    /// actual pasteboard item against the mounted destination.
    static func runReorderPointerChecks() throws -> String {
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-pointer-\(UUID())")
        let suite = "io.inotes.pointer-check.\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer {
            try? FileManager.default.removeItem(at: temporary)
            preferences.removePersistentDomain(forName: suite)
        }
        preferences.set(false, forKey: "autoSaveEnabled")
        preferences.set("pinned", forKey: "pageNavigationMode")
        preferences.set("classic", forKey: "workspaceTheme")
        let store = NotesStore(directory: temporary, preferences: preferences)
        try store.selectWelcomePageForDiagnostics()
        guard let first = store.selectedSheet, let chapter = first.parentID,
              let book = store.library.node(id: chapter)?.parentID else { throw LibraryError.nodeNotFound }
        store.create(.sheet, title: "Second", parent: chapter)
        guard let second = store.sheetID else { throw LibraryError.nodeNotFound }
        store.create(.sheet, title: "Third", parent: chapter)
        guard let third = store.sheetID else { throw LibraryError.nodeNotFound }
        store.create(.chapter, title: "Other", parent: book)
        guard let other = store.folderID else { throw LibraryError.nodeNotFound }
        store.chooseFolder(chapter)
        store.sheetID = third
        guard store.flush() else { throw Failure(description: "Cannot save initial pointer fixture.") }
        let initial = try LibraryArchive.read(from: store.libraryURL)

        _ = NSApplication.shared
        let controls = WorkspaceDiagnosticControls()
        let host = NSHostingController(rootView: ContentView().environmentObject(store)
            .environmentObject(InputDeviceMonitor()).defaultAppStorage(preferences)
            .environment(\.workspaceDiagnosticControls, controls))
        let bounds = NSRect(x: -6000, y: -6000, width: 1200, height: 800)
        let window = NSWindow(contentRect: bounds, styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = host
        window.makeKeyAndOrderFront(nil)
        window.setFrame(bounds, display: false)
        defer { controls.removeAll(); window.orderOut(nil); window.close() }

        func wait(_ reason: String, for predicate: () -> Bool) throws {
            let end = ProcessInfo.processInfo.systemUptime + 2
            while !predicate(), ProcessInfo.processInfo.systemUptime < end {
                host.view.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
            }
            guard predicate() else { throw Failure(description: reason) }
        }
        func control(_ surface: String, _ id: UUID) throws -> WorkspaceDiagnosticControls.Control {
            let key = "reorder-\(surface)-\(id)"
            try wait("Cannot locate \(key).") { controls.control(key)?.view?.bounds.isEmpty == false }
            return controls.control(key)!
        }
        func location(_ surface: String, _ id: UUID) throws -> (NSWindow, NSPoint) {
            guard let view = try control(surface, id).view, let owner = view.window else { throw Failure(description: "Drag target has no window.") }
            return (owner, view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))
        }
        var sequence = 1000
        func event(_ owner: NSWindow, _ type: NSEvent.EventType, _ point: NSPoint, _ timestamp: TimeInterval) throws -> NSEvent {
            sequence += 1
            guard let e = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: timestamp,
                                             windowNumber: owner.windowNumber, context: nil, eventNumber: sequence,
                                             clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)
            else { throw Failure(description: "Could not create fixture mouse event.") }
            return e
        }
        let (_, firstPoint) = try location("strip", first.id)
        var picked: [(id: UUID, item: NSDraggingItem, eventNumber: Int)] = []
        func source(_ id: UUID, down: NSEvent) throws -> MacSiblingDragSourceView {
            func find(_ view: NSView) -> MacSiblingDragSourceView? {
                if let row = view as? MacSiblingDragSourceView, row.sourceID == id, row.acceptsMouseDown(down) {
                    return row
                }
                for child in view.subviews {
                    if let row = find(child) { return row }
                }
                return nil
            }
            guard let root = down.window?.contentView, let row = find(root) else {
                throw Failure(description: "Missing mounted native drag source at pointer.")
            }
            row.previewSessionForTesting = { item, event, anchor in
                if let id = anchor.sourceID { picked.append((id, item, event.eventNumber)) }
            }
            return row
        }

        // Send each event to the label's own window, including a browser
        // popover. No desktop events, global queue injection or dwell time.
        func send(_ down: NSEvent, followedBy events: [NSEvent]) {
            for event in [down] + events { down.window?.sendEvent(event) }
        }
        let start = ProcessInfo.processInfo.systemUptime
        let jitter = NSPoint(x: firstPoint.x + 2, y: firstPoint.y)
        let clickDown = try event(window, .leftMouseDown, firstPoint, start)
        let clickSource = try source(first.id, down: clickDown)
        defer { clickSource.previewSessionForTesting = nil }
        try send(clickDown, followedBy: [
            event(window, .leftMouseDragged, jitter, start + 0.0005), event(window, .leftMouseUp, jitter, start + 0.001)])
        try wait("2-point pointer jitter did not select the page.") { store.sheetID == first.id }
        guard picked.isEmpty else { throw Failure(description: "2-point pointer jitter triggered pickup.") }

        func pickup(_ surface: String, _ id: UUID) throws -> (NSItemProvider, MacSiblingDragSourceView) {
            let (owner, origin) = try location(surface, id)
            let time = ProcessInfo.processInfo.systemUptime
            let count = picked.count
            let down = try event(owner, .leftMouseDown, origin, time)
            let row = try source(id, down: down)
            defer { row.previewSessionForTesting = nil }
            func point(_ distance: CGFloat) -> NSPoint {
                let horizontal = surface == "strip"
                return NSPoint(x: origin.x + (horizontal ? distance : 0), y: origin.y + (horizontal ? 0 : distance))
            }
            let jitter = try event(owner, .leftMouseDragged, point(2), time + 0.0005)
            let threshold = try event(owner, .leftMouseDragged, point(3), time + 0.001)
            try send(down, followedBy: [jitter, threshold,
                                       event(owner, .leftMouseDragged, point(12), time + 0.002), event(owner, .leftMouseUp, point(12), time + 0.003)])
            guard picked.count == count + 1, let pickup = picked.last, pickup.id == id, pickup.eventNumber == threshold.eventNumber,
                  !pickup.item.draggingFrame.isEmpty, let pasteboard = pickup.item.item as? NSPasteboardItem,
                  let type = pasteboard.types.first, let data = pasteboard.data(forType: type) else {
                throw Failure(description: "\(surface) did not start one native drag at 3 points (observed \(picked.map(\.eventNumber)), expected \(threshold.eventNumber)).")
            }
            let provider = NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier: type.rawValue, visibility: .ownProcess) { reply in
                reply(data, nil); return nil
            }
            return (provider, row)
        }
        func travel(_ surface: String, _ target: UUID, after: Bool?) throws -> CGPoint {
            let row = try control(surface, target)
            guard let bounds = row.view?.bounds, let hover = row.hover else { throw Failure(description: "Missing target indicator hook.") }
            let fraction = after == true ? 0.75 : 0.25
            let point = CGPoint(x: bounds.width * (surface == "strip" ? fraction : 0.5),
                                y: bounds.height * (surface == "strip" ? 0.5 : fraction))
            hover(after == nil ? nil : point)
            let expected = after.map { $0 ? "after" : "before" } ?? "none"
            try wait("The \(surface) indicator did not reach \(expected).") {
                controls.control("reorder-\(surface)-\(target)")?.value == expected
            }
            return point
        }
        let original = store.library
        let (cancelled, pageSource) = try pickup("strip", first.id)
        _ = try travel("strip", second, after: false)
        _ = try travel("strip", second, after: true)
        _ = try travel("strip", second, after: nil)
        _ = try travel("strip", third, after: false)
        _ = try travel("strip", third, after: nil)
        pageSource.finishDrag(operation: [])
        guard try control("strip", third).drop?([cancelled], .zero) == false,
              !store.hasUnsavedChanges, store.library == original else { throw Failure(description: "Pointer travel or cancellation changed the archive.") }

        let (chapterProvider, _) = try pickup("chapter", chapter)
        let point = try travel("chapter", other, after: true)
        guard try control("chapter", other).drop?([chapterProvider], point) == true else { throw Failure(description: "Native drag item was rejected.") }
        try wait("Mounted chapter failed to reorder.") { store.children(book).map(\.id) == [other, chapter] }
        guard store.sheetID == first.id, try LibraryArchive.read(from: store.libraryURL) == initial else {
            throw Failure(description: "Manual-save drag wrote to disk or lost the selected page.")
        }
        guard controls.control("page-browser-button")?.perform() == true else { throw Failure(description: "Cannot open Browse pages.") }
        let (browserProvider, _) = try pickup("browser", third)
        let before = try travel("browser", second, after: false)
        guard try control("browser", second).drop?([browserProvider], before) == true else { throw Failure(description: "Browser rejected its drag.") }
        try wait("Browser page failed to move.") { store.library.children(of: chapter).map(\.id) == [first.id, third, second] }
        guard controls.control("page-browser-button")?.value == "open", store.sheetID == first.id else {
            throw Failure(description: "Browser drag dismissed the popover or changed the selected page.")
        }
        return "Mac pointer fixture passed: page selection at 2pt jitter, one 3pt pickup at 1ms synthetic timestamps on page strip, chapter and Browse pages, mapped insertion indicators across rows, cancellation, native pasteboard drop and manual-save isolation."
    }

    static func runDockWindowChecks() throws -> String {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        guard delegate.applicationDockMenu(application)?.items.first?.isEnabled == false else {
            throw Failure(description: "Dock menu enabled New Window before the SwiftUI scene registered.")
        }

        var windowsRequested = 0
        delegate.openWorkbooksWindow = { windowsRequested += 1 }
        guard let menu = delegate.applicationDockMenu(application), menu.items.count == 1,
              let item = menu.items.first, item.title == "New Window", item.isEnabled,
              item.target === delegate, let action = item.action else {
            throw Failure(description: "Dock menu is missing its enabled native New Window command.")
        }
        for count in 1...2 {
            guard application.sendAction(action, to: item.target, from: item), windowsRequested == count else {
                throw Failure(description: "Dock New Window did not request one fresh Workbooks window per selection.")
            }
        }
        return "Dock window checks passed: native New Window menu item routes each selection to the Workbooks opener."
    }

    static func runWorkbookWindowChecks() throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-workbook-windows-\(UUID())")
        let suite = "io.inotes.workbook-window-checks.\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            preferences.removePersistentDomain(forName: suite)
        }
        preferences.set(false, forKey: "autoSaveEnabled")
        preferences.set(PageNavigationMode.pinned.rawValue, forKey: "pageNavigationMode")
        var fixture = NoteLibrary()
        let first = try fixture.create(kind: .workbook, title: "First notebook")
        let second = try fixture.create(kind: .workbook, title: "Second notebook")
        let firstChapter = try fixture.create(kind: .chapter, title: "Chapter A", parentID: first)
        let secondChapter = try fixture.create(kind: .chapter, title: "Chapter B", parentID: second)
        let topic = try fixture.create(kind: .topic, title: "Résumé Exposé", parentID: firstChapter)
        let firstPage = try fixture.create(kind: .sheet, title: "Shared title", parentID: firstChapter)
        let secondPage = try fixture.create(kind: .sheet, title: "Shared title", parentID: secondChapter)
        let firstTrash = try fixture.create(kind: .sheet, title: "First Trash", parentID: firstChapter)
        let secondTrash = try fixture.create(kind: .sheet, title: "Second Trash", parentID: secondChapter)
        guard var deleted = fixture.node(id: firstTrash) else { throw LibraryError.nodeNotFound }
        deleted.tags = ["archived"]
        try fixture.update(deleted)
        try fixture.trash(id: firstTrash)
        try fixture.trash(id: secondTrash)
        for (id, text) in [(firstPage, "First notebook page"), (secondPage, "Second notebook page")] {
            guard var page = fixture.node(id: id) else { throw LibraryError.nodeNotFound }
            page.body = text
            page.isFavorite = true
            page.paperStyle = .blank
            page.tags = ["Weekly review"]
            try fixture.update(page)
        }
        let repository = LibraryRepository(url: directory.appendingPathComponent("Library.json"))
        try repository.save(fixture)
        let store = NotesStore(directory: directory, preferences: preferences)

        func require(_ condition: Bool, _ reason: String) throws {
            guard condition else { throw Failure(description: "Workbook window: " + reason) }
        }
        func wait(_ reason: String, until predicate: () -> Bool) throws {
            let deadline = ProcessInfo.processInfo.systemUptime + 3
            while !predicate(), ProcessInfo.processInfo.systemUptime < deadline {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
            }
            try require(predicate(), reason)
        }
        func visible(_ filter: LibraryFilter, search: String = "", in workbook: UUID) -> [UUID] {
            store.visibleSheets(filter: filter, search: search, folderID: nil, in: workbook).map(\.id)
        }
        try require(visible(.all, in: first) == [firstPage] && visible(.all, in: second) == [secondPage], "All pages crossed workbook boundaries")
        try require(visible(.all, search: "Shared", in: first) == [firstPage]
                    && visible(.all, search: "Shared", in: second) == [secondPage], "Search crossed workbook boundaries")
        try require(visible(.favorites, in: first) == [firstPage]
                    && visible(.favorites, in: second) == [secondPage], "Favorites crossed workbook boundaries")
        try require(visible(.trash, in: first) == [firstTrash] && visible(.trash, in: second) == [secondTrash], "Trash crossed workbook boundaries")

        func navigationIDs(_ query: String, filter: LibraryFilter = .all,
                           in workbook: UUID? = nil, kind: NoteKind? = nil) -> [UUID] {
            store.navigationSearch(query, filter: filter, in: workbook, kind: kind).map(\.id)
        }
        try require(navigationIDs("notebook", kind: .workbook) == [first, second]
                    && navigationIDs("chapter a", in: first) == [firstChapter]
                    && navigationIDs("resume expo", in: first) == [topic]
                    && navigationIDs("resume expo", in: second).isEmpty,
                    "name search must find only the matching hierarchy items in scope")
        try require(navigationIDs("  WEEKLY review ", in: first) == [firstPage]
                    && navigationIDs("weekly review", filter: .favorites, in: second) == [secondPage]
                    && navigationIDs("shared title", in: first).isEmpty
                    && navigationIDs("notebook page", in: first).isEmpty,
                    "navigation search should use page tags and keep page titles and body out of the index")
        try require(navigationIDs("archived", in: first).isEmpty
                    && navigationIDs("archived", filter: .trash, in: first) == [firstTrash]
                    && navigationIDs("archived", filter: .trash, in: second).isEmpty,
                    "tagged deleted pages must remain in the owning workbook's Trash")
        store.rename(topic, to: "Révisions expérimentales")
        try require(navigationIDs("resume expo", in: first).isEmpty && navigationIDs("revisions exp", in: first) == [topic],
                    "a rename did not refresh the warm index")
        let owner = UUID()
        store.stageTags("new checkpoint", for: firstPage, owner: owner)
        try require(navigationIDs("new checkpoint", in: first).isEmpty, "unaccepted tag drafts entered the index")
        try require(store.finishTagEditing(for: firstPage, owner: owner)
                    && navigationIDs("weekly review", in: first).isEmpty && navigationIDs("new checkpoint", in: first) == [firstPage],
                    "accepted tag replacement did not update the warm index")
        try require(store.move(topic, to: secondChapter, selectInLegacyWorkspace: false)
                    && navigationIDs("revisions exp", in: first).isEmpty && navigationIDs("revisions exp", in: second) == [topic]
                    && store.move(topic, to: firstChapter, selectInLegacyWorkspace: false),
                    "an accepted move did not update search across workbooks")

        _ = NSApplication.shared
        func mounted(_ book: UUID, color: ColorScheme, offset: CGFloat,
                     opaqueChrome: Bool = false) -> (NSWindow, WorkspaceDiagnosticControls) {
            let controls = WorkspaceDiagnosticControls(rendersOpaqueWorkspaceChrome: opaqueChrome)
            let host = NSHostingController(rootView: WorkbookWindow(workbookID: .constant(book))
                .environmentObject(store).environmentObject(InputDeviceMonitor()).defaultAppStorage(preferences)
                .environment(\.colorScheme, color)
                .environment(\.workspaceDiagnosticControls, controls))
            let bounds = NSRect(x: -6400 + offset, y: -6400, width: 1300, height: 800)
            let window = NSWindow(contentRect: bounds, styleMask: [.titled, .resizable, .closable],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentViewController = host
            window.makeKeyAndOrderFront(nil)
            window.setFrame(bounds, display: false)
            return (window, controls)
        }
        func findPage(in view: NSView) -> UnifiedMacPageView? {
            if let page = view as? UnifiedMacPageView { return page }
            return view.subviews.lazy.compactMap { findPage(in: $0) }.first
        }
        let (firstWindow, firstControls) = mounted(first, color: .light, offset: 0)
        let (secondWindow, secondControls) = mounted(second, color: .dark, offset: 1300)
        defer {
            for (window, controls) in [(firstWindow, firstControls), (secondWindow, secondControls)] {
                controls.removeAll(); window.orderOut(nil); window.close()
            }
        }
        try wait("workbook chapters did not mount") {
            firstControls.control("workspace-folder-\(firstChapter)") != nil
                && secondControls.control("workspace-folder-\(secondChapter)") != nil
        }
        try require(firstControls.control("workspace-folder-\(secondChapter)") == nil
                    && secondControls.control("workspace-folder-\(firstChapter)") == nil, "another workbook appeared in a window's sidebar")
        func verifySidebar(in window: NSWindow, controls: WorkspaceDiagnosticControls, appearance: String) throws {
            guard let root = window.contentView,
                  let panel = controls.control("workspace-sidebar-panel")?.frame(in: root),
                  let well = controls.control("workspace-sidebar-well")?.frame(in: root) else {
                throw Failure(description: "Missing mounted \(appearance) sidebar panel")
            }
            let gutters = [panel.minX - well.minX, well.maxX - panel.maxX,
                           panel.minY - well.minY, well.maxY - panel.maxY]
            try require(gutters.allSatisfy { abs($0 - 11) <= 1 }, "\(appearance) sidebar gutters: \(gutters)")
            guard controls.rendersOpaqueWorkspaceChrome else { return }

            guard let image = root.bitmapImageRepForCachingDisplay(in: well) else {
                throw Failure(description: "Missing rendered \(appearance) sidebar")
            }
            root.cacheDisplay(in: well, to: image)
            func sample(x: CGFloat, y: CGFloat) throws -> NSColor {
                let column = Int(x * CGFloat(image.pixelsWide) / well.width)
                let row = Int(y * CGFloat(image.pixelsHigh) / well.height)
                guard let color = image.colorAt(x: column, y: row)?.usingColorSpace(.sRGB) else {
                    throw Failure(description: "Missing \(appearance) sidebar pixel (\(column), \(row))")
                }
                return color
            }
            func distance(_ a: NSColor, _ b: NSColor) -> CGFloat {
                max(abs(a.redComponent - b.redComponent), abs(a.greenComponent - b.greenComponent),
                    abs(a.blueComponent - b.blueComponent))
            }
            let outside = try sample(x: 3, y: well.height / 2)
            let edge = try sample(x: gutters[0] + 3, y: well.height / 2)
            let corner = try sample(x: gutters[0] + 3, y: gutters[2] + 2)
            let edgeContrast = distance(edge, outside)
            let cornerContrast = distance(corner, outside)
            try require(edgeContrast >= 0.035 && cornerContrast < edgeContrast * 0.75,
                        "\(appearance) sidebar does not visibly round away into its gutter: edge=\(edgeContrast) corner=\(cornerContrast)")
        }
        try verifySidebar(in: firstWindow, controls: firstControls, appearance: "light")
        try verifySidebar(in: secondWindow, controls: secondControls, appearance: "dark")
        try require(firstControls.control("workspace-folder-\(firstChapter)")?.perform() == true
                    && secondControls.control("workspace-folder-\(secondChapter)")?.perform() == true, "a mounted chapter could not be selected")
        try wait("selecting a chapter in a second window replaced an editor") {
            firstWindow.contentView.flatMap(findPage(in:))?.textView.string == "First notebook page"
                && secondWindow.contentView.flatMap(findPage(in:))?.textView.string == "Second notebook page"
        }
        func verifyFloatingPanes(in window: NSWindow, controls: WorkspaceDiagnosticControls, appearance: String) throws {
            try wait("\(appearance) panes did not settle over the paper") {
                guard let root = window.contentView, let scroll = findPage(in: root)?.enclosingScrollView else { return false }
                return controls.control("floating-page-heading") != nil && controls.control("floating-page-tools") != nil
                    && controls.control("page-carousel") != nil && scroll.contentInsets.top > 0
            }
            guard let root = window.contentView, let page = findPage(in: root),
                  let scroll = page.enclosingScrollView as? PageZoomScrollView,
                  let sidebar = controls.control("workspace-sidebar-panel")?.frame(in: root),
                  let heading = controls.control("floating-page-heading")?.frame(in: root),
                  let tools = controls.control("floating-page-tools")?.frame(in: root),
                  let footer = controls.control("page-carousel")?.frame(in: root),
                  let addPage = controls.control("page-carousel-add")?.frame(in: root) else {
                throw Failure(description: "Missing mounted \(appearance) floating panes")
            }
            let clip = scroll.contentView
            let viewport = clip.convert(clip.bounds, to: root).insetBy(dx: -1, dy: -1)
            try require([sidebar, heading, tools, footer].allSatisfy(viewport.contains),
                        "\(appearance) pane replaces part of the editor viewport (page=\(viewport), sidebar=\(sidebar), heading=\(heading), tools=\(tools), footer=\(footer))")
            try require(controls.control("page-navigation-reservation") == nil && scroll.contentInsets.bottom > footer.height,
                        "\(appearance) pinned pages should float and let the paper end scroll into view")
            let paperAtOpen = page.convert(page.bounds, to: root)
            try require(paperAtOpen.minX >= sidebar.maxX - 1 && !paperAtOpen.intersects(tools),
                        "\(appearance) first-open paper starts under a pane (paper=\(paperAtOpen), sidebar=\(sidebar), tools=\(tools))")

            scroll.applyZoom(.scale(2.5))
            clip.scroll(to: NSPoint(x: 64, y: 64))
            scroll.reflectScrolledClipView(clip)
            let paper = page.convert(page.bounds, to: root)
            try require([sidebar, heading, tools, footer].allSatisfy { paper.contains(NSPoint(x: $0.midX, y: $0.midY)) },
                        "\(appearance) paper cannot scroll beneath the floating panes")

            func hit(at point: NSPoint) -> NSView? { root.hitTest(root.convert(point, to: root.superview)) }
            let sidebarGutter = NSPoint(x: sidebar.minX - 4, y: sidebar.midY)
            let topSeam = NSPoint(x: heading.midX,
                y: heading.midY < tools.midY ? (heading.maxY + tools.minY) / 2 : (tools.maxY + heading.minY) / 2)
            let aboveFooter = NSPoint(x: footer.midX, y: tools.midY < footer.midY ? footer.minY - 4 : footer.maxY + 4)
            for (name, point) in [("sidebar gutter", sidebarGutter), ("title/toolbar seam", topSeam), ("footer gutter", aboveFooter)] {
                let target = hit(at: point)
                try require(target === page.inkView,
                            "\(appearance) \(name) blocks ink input (hit=\(String(describing: target.map { type(of: $0) })))")
            }
            let addTarget = hit(at: NSPoint(x: addPage.midX, y: addPage.midY))
            try require(addTarget != nil && addTarget !== page.inkView, "\(appearance) Add Page control passed its hit through to the paper")
        }
        try verifyFloatingPanes(in: firstWindow, controls: firstControls, appearance: "light")
        try verifyFloatingPanes(in: secondWindow, controls: secondControls, appearance: "dark")

        func verifyPageShadows(in window: NSWindow, appearance: String, scale: Double) throws {
            guard let root = window.contentView, let page = findPage(in: root), page.paperView.paper == .blank,
                  let scroll = page.enclosingScrollView as? PageZoomScrollView else {
                throw Failure(description: "Missing blank \(appearance) sheet for the edge check")
            }
            scroll.applyZoom(.scale(scale))
            let clip = scroll.contentView
            clip.scroll(to: NSPoint(x: -1000, y: 100))
            scroll.reflectScrolledClipView(clip)
            let viewport = clip.convert(clip.bounds, to: root)
            let paper = page.convert(page.bounds, to: root)
            let strip = NSRect(x: floor(paper.minX) - 6, y: floor(viewport.midY),
                               width: ceil(paper.width) + 13, height: 4)
            guard viewport.contains(strip), paper.minY < strip.minY, paper.maxY > strip.maxY,
                  let image = root.bitmapImageRepForCachingDisplay(in: strip) else {
                throw Failure(description: "Both \(appearance) page edges should be exposed at \(scale) zoom")
            }
            root.cacheDisplay(in: strip, to: image)
            func tone(at x: CGFloat) throws -> CGFloat {
                let pixel = Int((x - strip.minX) * CGFloat(image.pixelsWide) / strip.width)
                guard let color = image.colorAt(x: pixel, y: image.pixelsHigh / 2)?.usingColorSpace(.sRGB) else {
                    throw Failure(description: "Missing \(appearance) paper-edge pixel")
                }
                return (color.redComponent + color.greenComponent + color.blueComponent) / 3
            }
            for (edge, inward) in [(paper.minX, 1.0), (paper.maxX, -1.0)] {
                let inside = try tone(at: edge + inward * 1.25)
                let body = try tone(at: edge + inward * 18)
                let outside = try tone(at: edge - inward * 4)
                let contrast = page.theme.isDark ? inside - body : body - inside
                try require(contrast > 0.04,
                            "\(appearance) shadow misses the actual blank paper edge (contrast=\(contrast), body=\(body), outside=\(outside), edge=\(edge), zoom=\(scale))")
            }
        }
        func verifyRoundedEnds(in window: NSWindow, appearance: String, samplePixels: Bool) throws {
            guard let root = window.contentView, let page = findPage(in: root),
                  let scroll = page.enclosingScrollView as? PageZoomScrollView else {
                throw Failure(description: "Missing blank \(appearance) sheet for the corner check")
            }
            try require(page.layer?.cornerRadius == 28 && page.layer?.masksToBounds == true
                        && page.layer?.shouldRasterize == false && !page.paperView.isOpaque,
                        "\(appearance) paper and its content do not share a native rounded clip")
            scroll.applyZoom(.scale(0.38))
            let clip = scroll.contentView
            func tone(at local: NSPoint) throws -> CGFloat {
                let point = page.convert(local, to: root)
                let sample = NSRect(x: point.x - 1, y: point.y - 1, width: 2, height: 2)
                guard clip.convert(clip.bounds, to: root).contains(sample),
                      let image = root.bitmapImageRepForCachingDisplay(in: sample) else {
                    throw Failure(description: "\(appearance) page edge is obscured at \(local)")
                }
                root.cacheDisplay(in: sample, to: image)
                guard let color = image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh / 2)?.usingColorSpace(.sRGB) else {
                    throw Failure(description: "Missing \(appearance) page corner pixel")
                }
                return (color.redComponent + color.greenComponent + color.blueComponent) / 3
            }
            for bottom in [false, true] {
                let edge = bottom ? page.bounds.maxY : page.bounds.minY
                let inward: CGFloat = bottom ? -1 : 1
                clip.scroll(to: NSPoint(x: -1000, y: bottom ? page.bounds.maxY : -1000))
                scroll.reflectScrolledClipView(clip)
                let body: CGFloat = samplePixels ? try tone(at: NSPoint(x: page.bounds.midX, y: edge + inward * 27)) : 0
                if samplePixels {
                    let shade = try tone(at: NSPoint(x: page.bounds.midX, y: edge + inward * 3))
                    let contrast = page.theme.isDark ? shade - body : body - shade
                    try require(contrast > 0.04, "\(appearance) paper is missing its \(bottom ? "bottom" : "top") shadow (contrast=\(contrast))")
                }
                for right in [false, true] {
                    let side = right ? page.bounds.maxX : page.bounds.minX
                    let across: CGFloat = right ? -1 : 1
                    let cutout = NSPoint(x: side + across * 2.5, y: edge + inward * 2.5)
                    let inside = NSPoint(x: side + across * 12, y: edge + inward * 12)
                    if samplePixels {
                        let outside = NSPoint(x: cutout.x, y: edge - inward * 6)
                        let cutoutTone = try tone(at: cutout)
                        let outsideTone = try tone(at: outside)
                        try require(abs(cutoutTone - outsideTone) < 0.02 && abs(cutoutTone - body) > 0.025,
                                    "\(appearance) corner at \(cutout) did not round into the gutter (cutout=\(cutoutTone), desk=\(outsideTone), paper=\(body))")
                        let bend = try tone(at: NSPoint(x: side + across * 10.5, y: edge + inward * 10.5))
                        let bendContrast = page.theme.isDark ? bend - body : body - bend
                        try require(bendContrast > 0.04,
                                    "\(appearance) shadow does not follow the rounded corner at \(cutout) (contrast=\(bendContrast))")
                    }
                    try require(page.inputView(at: cutout, event: nil) == nil
                                && page.isInPaperGutter(at: page.convert(cutout, to: nil))
                                && page.inputView(at: inside, event: nil) === page.inkView,
                                "\(appearance) rounded corner at \(cutout) disagrees with the ink and cursor boundary")
                }
            }
        }
        func verifyClippedContent(in window: NSWindow, appearance: String) throws {
            guard let page = window.contentView.flatMap(findPage(in:)),
                  let scroll = page.enclosingScrollView as? PageZoomScrollView else {
                throw Failure(description: "Missing \(appearance) paper for the content clip")
            }
            final class CornerSample: NSView {
                override func draw(_ dirtyRect: NSRect) {
                    NSColor.systemRed.setFill()
                    dirtyRect.intersection(bounds).fill()
                }
            }
            scroll.contentView.scroll(to: NSPoint(x: -1000, y: -1000))
            let mark = CornerSample(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
            page.addSubview(mark, positioned: .above, relativeTo: page.selectionView)
            defer { mark.removeFromSuperview() }
            func pixel(in rect: NSRect) throws -> NSColor {
                guard let image = page.bitmapImageRepForCachingDisplay(in: rect) else {
                    throw Failure(description: "Missing \(appearance) local content sample")
                }
                page.cacheDisplay(in: rect, to: image)
                guard let pixel = image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh / 2)?.usingColorSpace(.sRGB) else {
                    throw Failure(description: "Missing \(appearance) local content pixel")
                }
                return pixel
            }
            let cutout = try pixel(in: NSRect(x: 0, y: 0, width: 4, height: 4))
            let interior = try pixel(in: NSRect(x: 16, y: 16, width: 4, height: 4))
            try require(cutout.alphaComponent < 0.05 && interior.alphaComponent > 0.95
                        && interior.redComponent - interior.blueComponent > 0.45,
                        "\(appearance) rounded paper did not clip only the part of a native layer outside the curve")
        }
        try verifyRoundedEnds(in: firstWindow, appearance: "light", samplePixels: false)
        try verifyRoundedEnds(in: secondWindow, appearance: "dark", samplePixels: false)

        // Native Liquid Glass uses the window compositor. AppKit's offscreen
        // bitmap cache can return transparent pixels even outside those panes.
        // Use a separate opaque workspace for the same strict pixel assertions.
        func verifyOpaqueWorkspace(_ book: UUID, chapter: UUID, color: ColorScheme, appearance: String, offset: CGFloat) throws {
            let (window, controls) = mounted(book, color: color, offset: offset, opaqueChrome: true)
            defer { controls.removeAll(); window.orderOut(nil); window.close() }
            try wait("\(appearance) opaque sidebar did not mount") { controls.control("workspace-folder-\(chapter)") != nil }
            try verifySidebar(in: window, controls: controls, appearance: appearance)
            try require(controls.control("workspace-folder-\(chapter)")?.perform() == true, "\(appearance) opaque page did not open")
            try wait("\(appearance) opaque paper did not mount") { window.contentView.flatMap(findPage(in:)) != nil }
            for scale in [0.50, 0.63] { try verifyPageShadows(in: window, appearance: appearance, scale: scale) }
            try verifyRoundedEnds(in: window, appearance: appearance, samplePixels: true)
            try verifyClippedContent(in: window, appearance: appearance)
        }
        try verifyOpaqueWorkspace(first, chapter: firstChapter, color: .light, appearance: "light", offset: 2600)
        try verifyOpaqueWorkspace(second, chapter: secondChapter, color: .dark, appearance: "dark", offset: 3900)

        // Exercise the same regular workbook on both sides of horizontal
        // overflow at the user's zoom, with the actual floating footer mounted.
        guard let root = firstWindow.contentView, let page = findPage(in: root),
              let scroll = page.enclosingScrollView as? PageZoomScrollView else {
            throw Failure(description: "Missing workbook scrollbar")
        }
        let handle = "page-navigation-handle"
        let carousel = "page-carousel"
        let pin = "page-navigation-pin"
        let narrowSize = root.bounds.size
        func frameInWindow(_ id: String) -> NSRect? {
            firstControls.control(id)?.frame(in: root).map { root.convert($0, to: nil) }
        }
        func press(_ id: String) throws {
            try require(firstControls.control(id)?.perform() == true, "could not activate \(id)")
        }
        func waitForScrollRoom(_ overflowing: Bool) throws {
            // The zoom session publishes the scroller clearance on a later
            // run-loop turn. Observe its propagation to the paper scroll limit
            // before measuring the independent control and scrollbar frames.
            let lane = scroll.horizontalScroller.map {
                NSScroller.scrollerWidth(for: $0.controlSize, scrollerStyle: scroll.scrollerStyle)
            } ?? 0
            let expected = 80 + (overflowing ? lane : 0)
            try wait("paper scroll room did not settle to \(expected) points") {
                abs(scroll.contentInsets.bottom - expected) <= 1
            }
        }
        func checkBottom(_ id: String, aboveScroller: Bool = true) throws {
            guard let control = frameInWindow(id), let scroller = scroll.horizontalScroller else {
                throw Failure(description: "Missing compact workbook control \(id)")
            }
            let editor = scroll.convert(scroll.bounds, to: nil)
            let track = scroller.convert(scroller.bounds, to: nil)
            if aboveScroller {
                try require(abs(track.minY - editor.minY) <= 1,
                            "scrollbar floats above the bottom edge (track=\(track), editor=\(editor))")
            }
            let gap = control.minY - (aboveScroller ? track.maxY : editor.minY)
            try require(abs(gap - 11) <= 1,
                        "\(id) needs an 11-point bottom gutter (gap=\(gap), track=\(track), editor=\(editor))")
        }
        scroll.scrollerStyle = .overlay
        scroll.applyZoom(.scale(0.75))
        guard let horizontal = scroll.horizontalScroller else { throw Failure(description: "Missing overlay scrollbar") }
        try wait("narrow workbook did not overflow at 75 percent") {
            horizontal.knobProportion < 0.99 && frameInWindow(carousel) != nil
        }
        try waitForScrollRoom(true)
        try checkBottom(carousel)
        let clip = scroll.contentView
        clip.scroll(to: CGPoint(x: 0, y: page.bounds.maxY))
        scroll.reflectScrolledClipView(clip)
        let paperEnd = page.convert(page.bounds, to: nil).minY
        try require(paperEnd >= (frameInWindow(carousel)?.maxY ?? .infinity) + 5,
                    "the bottom of the paper cannot scroll clear of the pinned footer")

        try press(pin)
        try wait("unpinning does not show the collapsed handle") {
            frameInWindow(handle) != nil && frameInWindow(carousel) == nil
        }
        try checkBottom(handle)
        func hoverTracker(in view: NSView) -> PageNavigationHoverRegion.TrackingView? {
            if let tracker = view as? PageNavigationHoverRegion.TrackingView { return tracker }
            return view.subviews.lazy.compactMap { hoverTracker(in: $0) }.first
        }
        guard let tracker = hoverTracker(in: root) else { throw Failure(description: "Missing workbook hover tracker") }
        let hoverFrame = tracker.convert(tracker.bounds, to: nil)
        let trackFrame = horizontal.convert(horizontal.bounds, to: nil)
        try require(abs(hoverFrame.minY - trackFrame.maxY) <= 1, "hover tracking starts at the top of the scrollbar")
        func hover(_ type: NSEvent.EventType, y: CGFloat) throws {
            guard let event = NSEvent.enterExitEvent(with: type, location: CGPoint(x: hoverFrame.midX, y: y),
                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: firstWindow.windowNumber,
                context: nil, eventNumber: 1, trackingNumber: 0, userData: nil) else {
                throw Failure(description: "Could not create a workbook footer tracking event")
            }
            if type == .mouseEntered { tracker.mouseEntered(with: event) }
            else { tracker.mouseExited(with: event) }
        }
        try hover(.mouseEntered, y: hoverFrame.minY + 3)
        try wait("hover does not reveal the workbook footer") { frameInWindow(carousel) != nil }
        try checkBottom(carousel)
        try hover(.mouseExited, y: hoverFrame.maxY + 10)
        try wait("leaving the footer does not collapse it") { frameInWindow(carousel) == nil }

        let wideWidth = narrowSize.width + 300
        firstWindow.setContentSize(NSSize(width: wideWidth, height: narrowSize.height))
        try wait("widening the same window did not fit the 75-percent page") {
            scroll.bounds.width >= wideWidth - 1 && page.visibleRect.width >= page.bounds.width - 1
        }
        try waitForScrollRoom(false)
        try checkBottom(handle, aboveScroller: false)
        firstWindow.setContentSize(narrowSize)
        scroll.scrollerStyle = .legacy
        try wait("narrowing did not restore a persistent scrollbar") {
            scroll.bounds.width <= narrowSize.width + 1 && (scroll.horizontalScroller?.knobProportion ?? 1) < 0.99
        }
        try waitForScrollRoom(true)
        func dragScrollbar(_ mode: String) throws {
            guard let scroller = scroll.horizontalScroller, !scroller.isHiddenOrHasHiddenAncestor else {
                throw Failure(description: "Missing native workbook scrollbar in \(mode)")
            }
            let knob = scroller.rect(for: .knob)
            let start = scroller.convert(CGPoint(x: knob.midX, y: knob.midY), to: nil)
            let hit = root.hitTest(root.superview?.convert(start, from: nil) ?? start)
            try require(!knob.isEmpty && (hit === scroller || hit?.isDescendant(of: scroller) == true),
                        "\(mode) footer covers the scrollbar knob")
            let end = CGPoint(x: start.x + (scroller.doubleValue > 0.5 ? -36 : 36), y: start.y)
            func event(_ type: NSEvent.EventType, _ location: CGPoint) throws -> NSEvent {
                guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: firstWindow.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1) else {
                    throw Failure(description: "Could not create a workbook scrollbar drag event")
                }
                return event
            }
            let before = scroll.documentVisibleRect.minX
            NSApp.postEvent(try event(.leftMouseUp, end), atStart: true)
            NSApp.postEvent(try event(.leftMouseDragged, end), atStart: true)
            firstWindow.sendEvent(try event(.leftMouseDown, start))
            try require(abs(scroll.documentVisibleRect.minX - before) > 1, "\(mode) scrollbar drag did not pan the paper")
        }
        try checkBottom(handle)
        try dragScrollbar("collapsed")
        try press(handle)
        try wait("handle action does not show the workbook footer") { frameInWindow(carousel) != nil }
        try checkBottom(carousel)
        try dragScrollbar("revealed")
        try press(pin)
        try wait("pinning the workbook footer did not hide the hover handle") {
            frameInWindow(handle) == nil && frameInWindow(carousel) != nil
        }
        try checkBottom(carousel)
        try dragScrollbar("pinned")

        let searchInput = "workspace-search"
        let topicResult = "navigation-search-result-\(topic)"
        let firstResult = "navigation-search-result-\(firstPage)"
        let secondResult = "navigation-search-result-\(secondPage)"
        func searchWorkbook(_ query: String) throws {
            try require(firstControls.control(searchInput)?.replaceText(with: query) == true,
                        "the workbook search input is unavailable")
        }
        try searchWorkbook("new checkpoint")
        try wait("the search bar did not show the local tag result") { frameInWindow(firstResult) != nil }
        try require(frameInWindow(secondResult) == nil && findPage(in: root) === page,
                    "search exposed a result from another workbook or replaced the editor while typing")
        try searchWorkbook("Shared title")
        try wait("a title-only result appeared in the tag search") {
            firstControls.control(searchInput)?.value == "Shared title" && frameInWindow(firstResult) == nil
        }
        try searchWorkbook("revisions exp")
        try wait("the search bar did not show the matching nested topic") { frameInWindow(topicResult) != nil }
        try press(topicResult)
        try wait("the topic result did not open its folder and clear the query") {
            firstControls.control(searchInput)?.value == ""
                && firstControls.control("workspace-folder-\(topic)") != nil && findPage(in: root) == nil
        }
        try searchWorkbook("new checkpoint")
        try wait("the tag result was lost after opening an empty topic") { frameInWindow(firstResult) != nil }
        try press(firstResult)
        try wait("selecting the tag result did not open the matching page") {
            firstControls.control(searchInput)?.value == "" && findPage(in: root)?.textView.string == "First notebook page"
        }
        try wait("the bottom bar did not expose Browse pages") { frameInWindow("page-browser-button") != nil }
        try press("page-browser-button")
        let browseSearch = "browse-pages-search"
        let browseResult = "browse-pages-result-\(firstPage)"
        try wait("the page browser did not open its own search field") { firstControls.control(browseSearch) != nil }
        try require(firstControls.control(browseSearch)?.replaceText(with: "unmatched body query") == true,
                    "the page browser rejected its query")
        try wait("a nonmatching page stayed in Browse pages") {
            firstControls.control(browseSearch)?.value == "unmatched body query" && firstControls.control(browseResult) == nil
        }
        try require(firstControls.control(browseSearch)?.replaceText(with: "first notebook page") == true,
                    "the page browser rejected the content query")
        try wait("the page browser did not retain full-text matching") { firstControls.control(browseResult) != nil }
        try press(browseResult)

        try require(store.folderID == nil && store.sheetID == nil, "window selection mutated global navigation")
        let reopened = NotesStore(directory: directory, preferences: preferences)
        try require(reopened.cachedWorkspacePage(for: first) == firstPage
                    && reopened.cachedWorkspacePage(for: second) == secondPage, "last-page caches did not restore independently")
        try require(reopened.clearWorkspacePage(for: first)
                    && reopened.cachedWorkspacePage(for: first) == nil
                    && reopened.cachedWorkspacePage(for: second) == secondPage, "clearing a cached page affected another workbook")
        store.emptyTrash(in: first)
        try require(store.library.node(id: firstTrash) == nil && store.library.node(id: secondTrash)?.isTrashed == true,
                    "emptying one workbook's Trash changed another workbook")
        return "Workbook window checks passed: independent editors, rounded blank-paper edges and ink bounds, native scrollbar drags, indexed names and tags, Browse pages full text, Favorites, Trash, and per-workbook last-page cache."
    }

    static func runWorkspaceCacheChecks() throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-page-cache-\(UUID())")
        let suite = "io.inotes.workspace-cache-checks.\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            preferences.removePersistentDomain(forName: suite)
        }
        preferences.set(false, forKey: "autoSaveEnabled")
        var fixture = NoteLibrary()
        let otherWorkbook = try fixture.create(kind: .workbook, title: "Unrelated")
        let book = try fixture.create(kind: .workbook, title: "Notebook")
        let chapter = try fixture.create(kind: .chapter, title: "Chapter", parentID: book)
        let sibling = try fixture.create(kind: .chapter, title: "Sibling", parentID: book)
        let topic = try fixture.create(kind: .topic, title: "Topic", parentID: chapter)
        let nested = try fixture.create(kind: .topic, title: "Nested", parentID: topic)
        _ = try fixture.create(kind: .sheet, title: "Earlier", parentID: nested)
        let last = try fixture.create(kind: .sheet, title: "Last", parentID: nested)
        guard var lastPage = fixture.node(id: last) else { throw LibraryError.nodeNotFound }
        lastPage.body = "Restored workspace fixture"
        try fixture.update(lastPage)
        let inTrash = try fixture.create(kind: .sheet, title: "Removed", parentID: sibling)
        try fixture.trash(id: inTrash)
        let libraryURL = directory.appendingPathComponent("Library.json")
        try LibraryRepository(url: libraryURL).save(fixture)
        let initial = try LibraryArchive.read(from: libraryURL)
        let open = { NotesStore(directory: directory, preferences: preferences) }

        func require(_ condition: Bool, _ reason: String) throws {
            guard condition else { throw Failure(description: "Workspace cache: " + reason) }
        }
        func mounted(_ store: NotesStore, _ test: (WorkspaceDiagnosticControls) throws -> Void) throws {
            let controls = WorkspaceDiagnosticControls()
            let host = NSHostingController(rootView: ContentView().environmentObject(store)
                .environmentObject(InputDeviceMonitor()).defaultAppStorage(preferences)
                .environment(\.workspaceDiagnosticControls, controls))
            let bounds = NSRect(x: -6400, y: -6400, width: 1300, height: 800)
            let window = NSWindow(contentRect: bounds, styleMask: [.titled, .resizable, .closable],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentViewController = host
            window.makeKeyAndOrderFront(nil)
            window.setFrame(bounds, display: false)
            defer { controls.removeAll(); window.orderOut(nil); window.close() }
            try test(controls)
        }
        func wait(_ reason: String, until predicate: () -> Bool) throws {
            let deadline = ProcessInfo.processInfo.systemUptime + 3
            while !predicate(), ProcessInfo.processInfo.systemUptime < deadline {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
            }
            try require(predicate(), reason)
        }
        func blank(_ store: NotesStore, _ controls: WorkspaceDiagnosticControls) throws {
            try wait("expected the empty workspace and collapsed workbook rows") {
                store.sheetID == nil && store.folderID == nil
                    && controls.control("workspace-empty-page")?.value == "Choose a chapter or topic"
                    && [book, otherWorkbook].allSatisfy { controls.control("folder-disclosure-\($0)")?.value == "collapsed" }
            }
        }
        func pageBody(in view: NSView) -> String? {
            if let page = view as? UnifiedMacPageView { return page.textView.string }
            return view.subviews.lazy.compactMap { pageBody(in: $0) }.first
        }

        _ = NSApplication.shared
        let first = open()
        try mounted(first) { controls in
            try blank(first, controls)
            first.chooseFolder(nested, directPagesOnly: true)
            first.sheetID = last
        }
        try require(first.prepareForQuit(), "closing a clean fixture failed")
        first.handleSceneDeactivation(background: true)
        try require(first.prepareForQuit(), "repeated background and quit callbacks failed after caching the page")
        let restored = open()
        try require(restored.sheetID == last && restored.folderID == nested, "wrong page or containing folder on reopen")
        try mounted(restored) { controls in
            try wait("the nested path did not open independently of unrelated folders") {
                [book, chapter, topic, nested].allSatisfy { controls.control("folder-disclosure-\($0)")?.value == "expanded" }
                    && [otherWorkbook, sibling].allSatisfy { controls.control("folder-disclosure-\($0)")?.value == "collapsed" }
            }
            try wait("the saved page body did not appear in the native editor") {
                guard let root = controls.control("folder-disclosure-\(book)")?.view?.window?.contentView else { return false }
                return pageBody(in: root) == lastPage.body
            }
            try require(restored.update(last) { $0.body = "Pending manual edit" }, "fixture edit failed")
            try wait("clear button did not appear in the workspace toolbar") { controls.control("clear-workspace-cache") != nil }
            try require(controls.control("clear-workspace-cache")?.perform() == true, "clear button did not run its action")
            try blank(restored, controls)
        }
        try require(restored.library.node(id: last)?.body == "Pending manual edit" && restored.hasUnsavedChanges,
                    "clearing navigation lost or saved a pending note edit")
        try require(try LibraryArchive.read(from: libraryURL) == initial, "navigation or clear rewrote note contents")
        let cacheURL = restored.workspaceCacheURL
        try require(!FileManager.default.fileExists(atPath: cacheURL.path), "clear left the cache on disk")
        let cleared = open()
        try require(cleared.folderID == nil && cleared.sheetID == nil, "a cleared page returned on relaunch")

        let savedLibrary = try LibraryArchive.decode(initial)
        for (kind, invalid) in [("malformed", "malformed"), ("unknown", UUID().uuidString),
                                ("chapter", chapter.uuidString), ("trashed", inTrash.uuidString)] {
            try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(invalid.utf8).write(to: cacheURL, options: .atomic)
            let stale = open()
            try require(stale.sheetID == nil && stale.folderID == nil, "\(kind) cache opened a page or folder")
            try require(stale.library == savedLibrary, "\(kind) cache changed the loaded notebook")
            try require(try LibraryArchive.read(from: libraryURL) == initial, "\(kind) cache changed the saved archive")
        }
        return "Workspace cache checks passed: empty launch, nested last-page restore, collapsed siblings, toolbar clear, unsaved edit preservation, relaunch and stale IDs."
    }

    static func run() throws -> String {
        var checks = try autoreleasepool { try FloatingToolbarDiagnostics.run() }
        var geometryHistory: [String] = []
        var failureContext: (() -> String)?
        func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
            guard condition() else {
                // The failed condition is already captured. Context queries
                // cannot repair it or turn this check into a later pass.
                if let failureContext { print(failureContext()) }
                geometryHistory.forEach { print($0) }
                throw Failure(description: "Workspace diagnostic failed: \(message)")
            }
            checks += 1
        }
        WorkspaceNavigationProbe.beginDiagnosticCapture()
        defer { WorkspaceNavigationProbe.endDiagnosticCapture() }

        // Deterministically exercise callback readiness later than the former
        // 0.4-second wait, then reject incorrect geometry at that first boundary.
        var policyClock: TimeInterval = 0
        var delayedCallbackReady = false
        var observedPendingOriginalWindow = false
        let delayed = observeCallbackCompletion(start: 0, clock: { policyClock }, advanceTurn: { _ in
            policyClock += 0.1
            delayedCallbackReady = policyClock >= 0.55
        }, snapshot: { (ready: delayedCallbackReady, width: CGFloat(policyClock >= 0.8 ? 582 : 813)) }, isReady: { $0.ready }) { state, elapsed, _, afterTurn in
                if afterTurn && elapsed >= 0.4 && !state.ready { observedPendingOriginalWindow = true }
            }
        try check(delayed.completed && delayed.elapsed >= 0.55 && observedPendingOriginalWindow,
                  "passive completion policy never treats the old 0.4-second window as a callback completion")
        struct WrongCompletedGeometry: Error {}
        var rejectedWrongCompletedGeometry = false
        do {
            // The fixture would recover at 0.8 seconds. Its first completed
            // observation at 0.6 remains wrong and cannot be replaced by recovery.
            guard abs(delayed.snapshot.width - CGFloat(582)) < 5 else { throw WrongCompletedGeometry() }
        } catch is WrongCompletedGeometry { rejectedWrongCompletedGeometry = true }
        try check(rejectedWrongCompletedGeometry && delayed.elapsed < 0.8,
                  "incorrect geometry remains a failure at the first callback-completed observation")
        var stalledClock: TimeInterval = 0
        let stalled = observeCallbackCompletion(start: 0, clock: { stalledClock }, advanceTurn: { _ in
            stalledClock = 5.1
        }, snapshot: { stalledClock > 5 }, isReady: { $0 }, observe: { _, _, _, _ in })
        try check(!stalled.completed && stalled.elapsed > 5,
                  "callback readiness after a first-turn stall cannot pass the absolute five-second timeout")
        var neverReadyClock: TimeInterval = 0
        let neverReady = observeCallbackCompletion(start: 0, clock: { neverReadyClock }, advanceTurn: { remaining in
            neverReadyClock += min(0.1, remaining)
        }, snapshot: { false }, isReady: { $0 }, observe: { _, _, _, _ in })
        try check(!neverReady.completed && neverReady.elapsed >= 5,
                  "permanently pending callbacks fail within the absolute observation deadline")
        geometryHistory.append("Completion policy deterministic virtual-clock callback elapsed=\(delayed.elapsed) originalWindowPending=\(observedPendingOriginalWindow) wrongCompletedGeometryRejected=\(rejectedWrongCompletedGeometry)")

        // Exercise the installed resource lookup, not a source-tree path. This
        // catches missing SwiftPM bundles and Xcode resource-phase omissions.
        try check(WorkspaceTheme(rawValue: "forest") == nil
                  && WorkspaceTheme(preferenceValue: "forest") == .nature
                  && WorkspaceTheme(preferenceValue: "unrecognized") == .classic,
                  "removed Forest preferences resolve to Nature and unknown preferences fall back to Classic")
        try check(WorkspaceTheme.photographicThemes.count == 6
                  && WorkspaceTheme.openSkyscape.title == "Open Skyscape"
                  && WorkspaceTheme.rubyHills.title == "Ruby Hills",
                  "the six scenery choices use their displayed names")
        try check(WorkspaceArtwork.url(theme: .classic, isDark: false) == nil
                  && WorkspaceArtwork.url(theme: .classic, isDark: true) == nil,
                  "Classic does not load a photographic background")
        for theme in WorkspaceTheme.photographicThemes {
            var variants: [Data] = []
            for dark in [false, true] {
                guard let url = WorkspaceArtwork.url(theme: theme, isDark: dark) else {
                    throw Failure(description: "Missing bundled \(theme.rawValue) \(dark ? "dark" : "light") artwork")
                }
                let bytes = try Data(contentsOf: url)
                let bitmap = NSBitmapImageRep(data: bytes)
                try check(bitmap?.pixelsWide == 1672 && bitmap?.pixelsHigh == 941,
                          "\(theme.rawValue) \(dark ? "dark" : "light") artwork decodes at its original resolution")
                try check(WorkspaceArtwork.image(theme: theme, isDark: dark) != nil,
                          "the workspace can load the bundled \(theme.rawValue) appearance")
                variants.append(bytes)
            }
            try check(variants[0] != variants[1], "\(theme.rawValue) has distinct light and dark photographs")
        }

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-workspace-check-\(UUID())")
        let suite = "io.inotes.workspace-diagnostics.\(UUID())"
        guard let preferences = UserDefaults(suiteName: suite) else {
            throw Failure(description: "Cannot create isolated workspace preferences")
        }
        preferences.set("text", forKey: "inkTool")
        // These retained geometry fixtures measure the space reserved by the pinned carousel.
        preferences.set("pinned", forKey: "pageNavigationMode")
        preferences.set("classic", forKey: "workspaceTheme")
        preferences.set("system", forKey: "pageColorScheme")
        let store = NotesStore(directory: directory, preferences: preferences)
        let presentation = EditorPresentation()
        let inputDevice = InputDeviceMonitor()
        defer {
            _ = store.prepareForQuit()
            try? FileManager.default.removeItem(at: directory)
            preferences.removePersistentDomain(forName: suite)
        }
        try check(store.errorMessage == nil, "temporary library opens without recovery or permission errors")
        try store.selectWelcomePageForDiagnostics()
        guard let sheetID = store.selectedSheet?.id else {
            throw Failure(description: "Temporary workspace has no selected sheet")
        }
        let originalText = "Workspace typing — café 日本語"
        store.update(sheetID) {
            $0.body = originalText
            $0.richTextRTF = nil
            $0.strokes = []
            $0.pencilKitData = nil
            $0.textBoxes = []
            $0.equations = []
        }

        _ = NSApplication.shared
        let diagnosticControls = WorkspaceDiagnosticControls()
        let host = NSHostingController(rootView: ContentView(presentation: presentation)
            .environmentObject(store)
            .environmentObject(inputDevice)
            .defaultAppStorage(preferences)
            .environment(\.workspaceDiagnosticControls, diagnosticControls)
            .preferredColorScheme(.light))
        let window = NSWindow(contentRect: NSRect(x: -6000, y: -6000, width: 1226, height: 800),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .unified
        window.contentViewController = host
        window.makeKeyAndOrderFront(nil)
        window.setFrame(NSRect(x: -6000, y: -6000, width: 1226, height: 800), display: false)
        defer {
            diagnosticControls.removeAll()
            window.orderOut(nil); window.close()
        }

        // NavigationSplitView mounts its detail asynchronously. Give AppKit and
        // SwiftUI complete layout turns before inspecting or changing state.
        func settle(_ duration: TimeInterval = 0.4) {
            let deadline = Date(timeIntervalSinceNow: duration)
            repeat {
                host.view.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
            } while Date() < deadline
            host.view.layoutSubtreeIfNeeded()
        }
        func waitPassively(until condition: () -> Bool, timeout: TimeInterval = 1) {
            let deadline = Date(timeIntervalSinceNow: timeout)
            repeat {
                RunLoop.main.run(until: min(deadline, Date(timeIntervalSinceNow: 0.016)))
            } while !condition() && Date() < deadline
        }
        func findPage(_ view: NSView) -> UnifiedMacPageView? {
            if let page = view as? UnifiedMacPageView, page.window === window,
               !page.isHiddenOrHasHiddenAncestor, page.bounds.width > 100 { return page }
            return view.subviews.lazy.compactMap(findPage).first
        }
        let mountDeadline = Date(timeIntervalSinceNow: 3)
        repeat { settle(0.1) } while findPage(host.view) == nil && Date() < mountDeadline
        guard let page = findPage(host.view), let scroll = page.enclosingScrollView,
              let undo = page.textView.undoManager else {
            throw Failure(description: "Full ContentView did not mount a visible native page and undo manager")
        }
        let editor = page.textView
        try check(page.activeTool == .text && editor.isEditable, "isolated workspace preferences reach the mounted editor")
        let penFine = 0.45 * 72 / 25.4
        try check(abs(page.inkView.lineWidth - penFine) < 0.000001, "fresh workspace uses the 0.45 mm Fine pen nib")
        for tool in [InkTool.pen, .line, .pencil, .marker, .highlighter] {
            let widestPreset: InkNibPreset = tool == .highlighter ? .broad : .extraBroad
            preferences.set(widestPreset.width(for: tool), forKey: "inkWidth")
            preferences.set("#B14D55", forKey: "inkColor")
            settle(0.1)
            NotificationCenter.default.post(name: .noteToolShortcut, object: tool)
            let fine = InkNibPreset.defaultWidth(for: tool)
            waitPassively { page.activeTool == tool && abs(page.inkView.lineWidth - fine) < 0.000001 }
            try check(page.activeTool == tool && abs(page.inkView.lineWidth - fine) < 0.000001
                      && abs(preferences.double(forKey: "inkWidth") - fine) < 0.000001,
                      "selecting \(tool.rawValue) resets \(widestPreset.title) to that tool's Fine preset")
            let expectedColor = tool == .line ? "#30343B" : tool == .highlighter ? "#E2B84D" : "#B14D55"
            try check(page.inkView.colorHex == expectedColor && !editor.isEditable && !editor.isSelectable,
                      "selecting \(tool.rawValue) preserves its original color policy and native ink routing")
            let expectedPresets: [InkNibPreset] = tool == .highlighter
                ? [.fine, .medium, .broad, .highlighter] : [.extraFine, .fine, .medium, .broad, .extraBroad]
            try check(InkNibPreset.presets(for: tool) == expectedPresets,
                      "\(tool.rawValue) keeps the requested nib menu order and Highlighter choices")
            let expectedMillimeters: [Double] = tool == .marker
                ? [0.5, 0.7, 1, 1.5, 2] : [0.3, 0.45, 0.7, 1, tool == .pen ? 1.5 : 1.3]
            for (index, preset) in InkNibPreset.presets(for: tool).enumerated() {
                let width = preset.width(for: tool)
                preferences.set(width, forKey: "inkWidth")
                waitPassively { abs(page.inkView.lineWidth - width) < 0.000001 }
                try check(abs(page.inkView.lineWidth - width) < 0.000001 && findPage(host.view) === page,
                          "\(tool.rawValue) \(preset.label(for: tool)) reaches the same native page without clamping")
                if tool != .highlighter {
                    let style = InkStyle(rawValue: tool.rawValue) ?? .pen
                    let stroke = InkStroke(points: [InkPoint(x: 20, y: 20)], width: page.inkView.lineWidth, style: style)
                    let actualMillimeters = (InkRenderer.bounds(of: stroke)?.width ?? 0) * 25.4 / 72
                    try check(abs(actualMillimeters - expectedMillimeters[index]) < 0.000001,
                              "\(tool.rawValue) \(preset.title) renders the requested nominal millimetres after its style multiplier")
                }
            }
        }
        var defaults = NotebookDefaults()
        defaults.widths[InkTool.pen.rawValue] = InkNibPreset.storedWidth(millimeters: 0.93, tool: .pen)
        defaults.colors[InkTool.pen.rawValue] = "#3869B2"
        defaults.paper = .ruled; defaults.template = .leftMargin; defaults.guideStyle = .dashed
        let legacyDefaults = Data("""
            {"widths":{"pen":1.75},"colors":{"pen":"#3869B2"},"paper":"ruled","template":"leftMargin","guideStyle":"dashed"}
            """.utf8)
        let migrated = try JSONDecoder().decode(NotebookDefaults.self, from: legacyDefaults)
        try check(migrated.zoom == .scale(1) && migrated.width(for: .pen) == 1.75 && migrated.colors == defaults.colors
                  && migrated.paper == .ruled && migrated.template == .leftMargin && migrated.guideStyle == .dashed,
                  "Pre-zoom preferences keep custom pens and paper and default to 100 percent")
        defaults.zoom = .scale(0.73)
        let oldPage = store.selectedSheet
        store.saveNotebookDefaults(defaults)
        NotificationCenter.default.post(name: .noteToolShortcut, object: InkTool.pen)
        waitPassively { page.activeTool == .pen && abs(page.inkView.lineWidth - defaults.width(for: .pen)) < 0.000001 }
        try check(page.inkView.colorHex == "#3869B2" && abs(InkNibPreset.millimeters(width: page.inkView.lineWidth, tool: .pen) - 0.93) < 0.000001,
                  "A custom pen width and ink color reach the active native tool")
        try check(store.selectedSheet == oldPage && findPage(host.view) === page,
                  "Saving notebook defaults preserves the current page and native editor")
        do {
            let defaultsDirectory = directory.appendingPathComponent("defaults-relaunch")
            let reopened = NotesStore(directory: defaultsDirectory, preferences: preferences)
            try check(reopened.notebookDefaults == defaults, "Tool, paper and custom zoom defaults survive a new store instance")
            try reopened.selectWelcomePageForDiagnostics()
            reopened.create(.sheet, parent: reopened.selectedSheet?.parentID)
            try check(reopened.selectedSheet?.paperStyle == .ruled && reopened.selectedSheet?.pageTemplate == .leftMargin
                      && reopened.selectedSheet?.templateLinePattern == .dashed && reopened.selectedSheet?.title.isEmpty == true,
                      "Adding a blank page applies the chosen paper, template, and guide style")
            var invalid = defaults
            invalid.widths["pen"] = -1
            reopened.saveNotebookDefaults(invalid)
            try check(reopened.notebookDefaults == defaults, "Invalid nib widths cannot replace valid settings")
            for invalidScale in [0.249, 4.001, Double.infinity, Double.nan] {
                var invalidZoom = defaults
                invalidZoom.zoom = .scale(invalidScale)
                reopened.saveNotebookDefaults(invalidZoom)
                try check(reopened.notebookDefaults == defaults, "A zoom outside the manual range cannot replace saved defaults")
            }
            for zoom in [PageZoomSetting.fitPage, .fitWidth] {
                var fitted = defaults
                fitted.zoom = zoom
                reopened.saveNotebookDefaults(fitted)
                try check(NotebookDefaults.load(from: preferences) == fitted, "Automatic zoom modes survive saving and reloading defaults")
            }
            _ = reopened.prepareForQuit()
        }
        store.saveNotebookDefaults(NotebookDefaults())
        waitPassively { abs(page.inkView.lineWidth - penFine) < 0.000001 }
        try check(abs(page.inkView.lineWidth - penFine) < 0.000001, "Restoring built-in defaults restores the Fine pen")
        let customWidth = 1.2345
        preferences.set(customWidth, forKey: "inkWidth")
        NotificationCenter.default.post(name: .noteToolShortcut, object: InkTool.text)
        waitPassively { page.activeTool == .text && editor.isEditable && page.inkView.lineWidth == customWidth }
        try check(page.activeTool == .text && editor.isEditable && page.inkView.lineWidth == customWidth,
                  "returning to Text restores typing and preserves a custom nib value")
        preferences.set(penFine, forKey: "inkWidth")
        preferences.set("#30343B", forKey: "inkColor")
        try check(window.makeFirstResponder(editor), "workspace native text accepts keyboard focus")
        editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
        editor.breakUndoCoalescing()
        undo.removeAllActions()
        undo.beginUndoGrouping()
        editor.insertText(" · retained 📝", replacementRange: editor.selectedRange())
        editor.breakUndoCoalescing()
        undo.endUndoGrouping()
        settle()
        let typedText = editor.string
        try check(typedText != originalText && store.selectedSheet?.body == typedText && undo.canUndo,
                  "real workspace typing persists and creates native undo history")
        let caret = NSRange(location: 3, length: 6)
        editor.setSelectedRange(caret)
        scroll.magnification = 1.25
        scroll.contentView.scroll(to: NSPoint(x: 100, y: 180))
        scroll.reflectScrolledClipView(scroll.contentView)
        settle()

        func checkEditorSurvives(_ transition: String) throws {
            try check(findPage(host.view) === page && scroll.documentView === page && page.textView === editor,
                      "\(transition) retains the native page, scroll document, and text view")
            try check(editor.undoManager === undo && undo.canUndo,
                      "\(transition) retains the native typing undo history")
            try check(editor.selectedRange() == caret && editor.string == typedText && store.selectedSheet?.body == typedText,
                      "\(transition) retains the caret and persisted Unicode content")
            try check(abs(scroll.magnification - 1.25) < 0.001 && scroll.documentCursor === NSCursor.iBeam,
                      "\(transition) retains zoom and native text cursor ownership")
        }

        func navigationController() -> NSSplitViewController? {
            var ancestor: NSView? = page
            while let view = ancestor {
                if let split = view as? NSSplitView, split.isVertical,
                   let controller = split.delegate as? NSSplitViewController,
                   controller.splitViewItems.count == 2,
                   let detail = controller.splitViewItems.last,
                   page.isDescendant(of: detail.viewController.view) { return controller }
                ancestor = view.superview
            }
            return nil
        }
        guard let navigation = navigationController(),
              let sidebarItem = navigation.splitViewItems.first else {
            throw Failure(description: "Workspace has no native sidebar/detail navigation controller")
        }
        try check(navigation.splitViewItems.count == 2,
                  "workspace contains exactly sidebar and detail columns, with no hidden sheets column")
        let sidebarWasCollapsed = sidebarItem.isCollapsed
        // Exercise a user-resized sidebar in a fresh isolated window,
        // never accessibility frame overrides or user-app interaction.
        let split = navigation.splitView
        window.setFrame(NSRect(x: -6000, y: -6000, width: 1226, height: 800), display: false)
        settle()
        split.setPosition(189.5, ofDividerAt: 0)
        split.adjustSubviews()
        settle()
        geometryHistory.append("Workspace requested sidebar width189.5; native hosting width=\(sidebarItem.viewController.view.bounds.width) columnCount=\(navigation.splitViewItems.count)")
        for (index, item) in navigation.splitViewItems.enumerated() {
            geometryHistory.append("Workspace native item\(index): frame=\(NSStringFromRect(item.viewController.view.frame)) minimum=\(item.minimumThickness) maximum=\(item.maximumThickness) preferred=\(item.preferredThicknessFraction) fitting=\(item.viewController.view.fittingSize)")
        }
        for (index, view) in split.subviews.enumerated() {
            geometryHistory.append("Workspace split child\(index) \(type(of: view)) frame=\(NSStringFromRect(view.frame)) bounds=\(NSStringFromRect(view.bounds)) hidden=\(view.isHidden)")
        }
        let normalWidth = scroll.bounds.width
        let normalHeight = scroll.bounds.height
        let expectedTagHeight = MacTagFieldMetrics.current.height
        let expectedTitleHeight = MacSheetTitleFieldMetrics.current.height
        let detailView = navigation.splitViewItems[navigation.splitViewItems.count - 1].viewController.view
        let initialDetailRect = detailView.convert(detailView.bounds, to: host.view)
        let initialViewportRect = scroll.convert(scroll.bounds, to: host.view)
        let initialNavigationRight = navigation.splitViewItems.dropLast().filter { !$0.isCollapsed }
            .map { $0.viewController.view.convert($0.viewController.view.bounds, to: host.view).maxX }.max()
            ?? initialDetailRect.minX
        let expectedLeadingInset = initialViewportRect.minX - max(initialDetailRect.minX, initialNavigationRight)
        let expectedTrailingInset = initialDetailRect.maxX - initialViewportRect.maxX
        let normalSidebarWidth = max(0, initialNavigationRight - split.convert(split.bounds, to: host.view).minX)

        func headingNativeFields(in view: NSView) -> [NSTextField] {
            let own = (view as? NSTextField).map { [$0] } ?? []
            return own + view.subviews.flatMap { headingNativeFields(in: $0) }
        }

        failureContext = {
            var context = ["Workspace captured failure context: checksCompleted=\(checks) baselineViewport=\(normalWidth)x\(normalHeight) originalSidebarCollapsed=\(sidebarWasCollapsed)"]
            context.append("Failure asserted references controller=\(ObjectIdentifier(navigation)) sidebarItem=\(ObjectIdentifier(sidebarItem)) sidebarCollapsed=\(sidebarItem.isCollapsed) columnCount=\(navigation.splitViewItems.count) currentSidebarMatches=\(navigation.splitViewItems.first === sidebarItem)")
            context.append("Failure presentation fullPage=\(presentation.fullPage) headingVisible=\(presentation.headingVisible) sheetsVisible=\(presentation.sheetsVisible) toolsVisible=\(presentation.toolsVisible) selectedSheet=\(String(describing: store.sheetID))")
            context.append("Failure window frame=\(NSStringFromRect(window.frame)) contentLayout=\(NSStringFromRect(window.contentLayoutRect)) contentMin=\(NSStringFromSize(window.contentMinSize)) contentMax=\(NSStringFromSize(window.contentMaxSize)) hostFrame=\(NSStringFromRect(host.view.frame)) hostBounds=\(NSStringFromRect(host.view.bounds)) hostingSizingOptions=\(host.sizingOptions.rawValue)")
            for (index, item) in navigation.splitViewItems.enumerated() {
                let view = item.viewController.view
                var policy = "Failure native pane\(index) id=\(ObjectIdentifier(item)) collapsed=\(item.isCollapsed) canCollapse=\(item.canCollapse) canCollapseFromWindowResize=\(item.canCollapseFromWindowResize) collapseBehavior=\(item.collapseBehavior) springLoaded=\(item.isSpringLoaded) minimum=\(item.minimumThickness) maximum=\(item.maximumThickness) preferred=\(item.preferredThicknessFraction) automaticMaximum=\(item.automaticMaximumThickness)"
                    + " frame=\(NSStringFromRect(view.frame)) bounds=\(NSStringFromRect(view.bounds)) inHost=\(NSStringFromRect(view.convert(view.bounds, to: host.view))) attached=\(view.window === window)"
                if #available(macOS 26.0, *) { policy += " automaticallyAdjustsSafeArea=\(item.automaticallyAdjustsSafeAreaInsets)" }
                context.append(policy)
            }
            if let activePage = findPage(host.view), let activeScroll = activePage.enclosingScrollView,
               let activeDetail = navigation.splitViewItems.last?.viewController.view {
                let detailRect = activeDetail.convert(activeDetail.bounds, to: host.view)
                let viewport = activeScroll.convert(activeScroll.bounds, to: host.view)
                let chrome = NSRect(x: viewport.minX, y: detailRect.minY, width: viewport.width,
                                    height: max(0, viewport.minY - detailRect.minY))
                context.append("Failure active page id=\(ObjectIdentifier(activePage)) frame=\(NSStringFromRect(activePage.frame)) bounds=\(NSStringFromRect(activePage.bounds)) detail=\(NSStringFromRect(detailRect)) chrome=\(NSStringFromRect(chrome)) viewport=\(NSStringFromRect(viewport))")
                context.append("Failure active scroll frame=\(NSStringFromRect(activeScroll.frame)) bounds=\(NSStringFromRect(activeScroll.bounds)) clipFrame=\(NSStringFromRect(activeScroll.contentView.frame)) clipBounds=\(NSStringFromRect(activeScroll.contentView.bounds)) magnification=\(activeScroll.magnification) fitsPageWidth=\(String(describing: (activeScroll as? PageZoomScrollView)?.fitsPageWidth))")
            } else { context.append("Failure active page unavailable") }
            func currentProbes(in view: NSView) -> [WorkspaceNavigationProbe] {
                let own = (view as? WorkspaceNavigationProbe).map { [$0] } ?? []
                return own + view.subviews.flatMap { currentProbes(in: $0) }
            }
            for (index, probe) in currentProbes(in: host.view).enumerated() {
                context.append("Failure navigation probe\(index) uptime=\(probe.diagnosticsSnapshot().uptime) id=\(ObjectIdentifier(probe)) \(probe.diagnosticsState())")
            }
            let retainedOwners = WorkspaceNavigationProbe.diagnosticsRestorationOwners()
            context.append("Failure retained restoration owners count=\(retainedOwners.count)")
            context.append(contentsOf: retainedOwners)
            let navigationEvents = WorkspaceNavigationProbe.diagnosticsEventTrace()
            context.append("Failure navigation event trace count=\(navigationEvents.count) limit=512")
            context.append(contentsOf: navigationEvents)
            let fields = headingNativeFields(in: host.view)
            context.append("Failure native fields count=\(fields.count)")
            // Preserve every native frame before asking any field for a font,
            // intrinsic size, fitting size or cell measurement.
            for (index, field) in fields.enumerated() {
                context.append("Failure native field\(index) id=\(ObjectIdentifier(field)) placeholder=\(field.placeholderString ?? "nil") frame=\(NSStringFromRect(field.frame)) bounds=\(NSStringFromRect(field.bounds)) inHost=\(NSStringFromRect(field.convert(field.bounds, to: host.view)))")
            }
            // Emit the immutable frame/state snapshot before any metric query
            // can alter native sizing caches or fail on a damaged fixture.
            print(context.joined(separator: "\n"))
            context = ["Failure native metrics below are queried only after the complete initial snapshot"]
            for (index, field) in fields.enumerated() {
                let fontName = field.font?.fontName ?? "nil"
                let pointSize = field.font?.pointSize ?? 0
                let intrinsic = field.intrinsicContentSize
                let fitting = field.fittingSize
                let cellSize = field.cell?.cellSize
                context.append("Failure native field metrics\(index) id=\(ObjectIdentifier(field)) placeholder=\(field.placeholderString ?? "nil") font=\(fontName) pointSize=\(pointSize) intrinsic=\(NSStringFromSize(intrinsic)) fitting=\(NSStringFromSize(fitting)) cellSize=\(String(describing: cellSize)) frameAfterMetrics=\(NSStringFromRect(field.frame))")
            }
            return context.joined(separator: "\n")
        }

        func currentNavigationProbes(in view: NSView) -> [WorkspaceNavigationProbe] {
            let own = (view as? WorkspaceNavigationProbe).map { [$0] } ?? []
            return own + view.subviews.flatMap { currentNavigationProbes(in: $0) }
        }

        func navigatePassively(_ label: String, expectedSheets: Bool? = nil, preservesSidebar: Bool = false,
                               action: () throws -> Void) throws {
            let initialProbes = currentNavigationProbes(in: host.view)
            guard initialProbes.count == 1, let probe = initialProbes.first else {
                throw Failure(description: "Missing unique navigation probe before \(label)")
            }
            let initial = probe.diagnosticsSnapshot()
            let initialPage = findPage(host.view)
            var start = ProcessInfo.processInfo.systemUptime
            var collapseChanges: [String] = []
            let observations = [sidebarItem].enumerated().map { index, item in
                item.observe(\.isCollapsed, options: [.new]) { item, _ in
                    MainActor.assumeIsolated {
                        collapseChanges.append("elapsed=\(ProcessInfo.processInfo.systemUptime - start) pane\(index) id=\(ObjectIdentifier(item)) collapsed=\(item.isCollapsed)")
                    }
                }
            }
            defer { observations.forEach { $0.invalidate() } }
            start = ProcessInfo.processInfo.systemUptime
            try action()
            let requestedFullPage = presentation.fullPage
            let requestedSheets = expectedSheets ?? presentation.sheetsVisible
            var trace: [String] = []
            var originalObservation: String?
            var stableIdentity = true
            let result = observeCallbackCompletion(start: start, snapshot: { probe.diagnosticsSnapshot() },
                isReady: { state in
                    state.isQuiescent(expectedFullPage: requestedFullPage, expectedSheetsVisible: requestedSheets)
                }) { state, elapsed, gap, afterTurn in
                    let current = currentNavigationProbes(in: host.view)
                    stableIdentity = stableIdentity && current.count == 1 && current.first === probe
                        && state.probeID == initial.probeID && state.controllerID == initial.controllerID
                        && findPage(host.view) === initialPage
                    let detail = detailView.convert(detailView.bounds, to: host.view)
                    let viewport = findPage(host.view)?.enclosingScrollView.map { $0.convert($0.bounds, to: host.view) }
                    let entry = "Navigation passive [\(label)] uptime=\(start + elapsed) elapsed=\(elapsed) gap=\(gap) postTurn=\(afterTurn) generation=\(state.generation) idle=\(state.isQuiescent(expectedFullPage: requestedFullPage, expectedSheetsVisible: requestedSheets)) identity=\(stableIdentity) sidebarCollapsed=\(sidebarItem.isCollapsed) pageNavigationVisible=\(presentation.sheetsVisible) detail=\(NSStringFromRect(detail)) viewport=\(viewport.map(NSStringFromRect) ?? "none") state={\(probe.diagnosticsState())}"
                    trace.append(entry)
                    if afterTurn && elapsed >= 0.4 && originalObservation == nil { originalObservation = entry }
                }
            geometryHistory.append(contentsOf: trace)
            let completionLog = "Navigation completion [\(label)] elapsed=\(result.elapsed) completed=\(result.completed) original0.4=\(originalObservation ?? "completed before original observation window") nativeCollapseChanges=\(collapseChanges) firstCompleted={\(trace.last ?? "none")}"
            geometryHistory.append(completionLog)
            print(completionLog)
            try check(result.completed && result.elapsed < 5 && stableIdentity,
                      "\(label) reaches callback quiescence on the same native owner within five seconds")
            if preservesSidebar {
                try check(collapseChanges.isEmpty && result.snapshot.generation == initial.generation,
                          "\(label) never collapses a native column or starts a sidebar animation")
            }
            // Return at the first callback-idle observation, even if its geometry
            // is wrong. Existing callers assert the unchanged geometry thresholds.
        }

        func logHeadingGeometry(_ phase: String) {
            let detailRect = detailView.convert(detailView.bounds, to: host.view)
            let viewportRect = scroll.convert(scroll.bounds, to: host.view)
            let message = "Heading geometry [\(phase)] baselineViewport=\(normalWidth)x\(normalHeight)"
                + " window=\(NSStringFromRect(window.frame)) contentLayout=\(NSStringFromRect(window.contentLayoutRect))"
                + " hostFrame=\(NSStringFromRect(host.view.frame)) hostBounds=\(NSStringFromRect(host.view.bounds))"
                + " detailFrame=\(NSStringFromRect(detailView.frame)) detailBounds=\(NSStringFromRect(detailView.bounds)) detailInHost=\(NSStringFromRect(detailRect))"
                + " scrollFrame=\(NSStringFromRect(scroll.frame)) scrollBounds=\(NSStringFromRect(scroll.bounds)) viewport=\(NSStringFromRect(viewportRect))"
                + " clipFrame=\(NSStringFromRect(scroll.contentView.frame)) clipBounds=\(NSStringFromRect(scroll.contentView.bounds))"
                + " magnification=\(scroll.magnification) fitsPageWidth=\(String(describing: (scroll as? PageZoomScrollView)?.fitsPageWidth))"
                + " headingVisible=\(presentation.headingVisible) sidebarCollapsed=\(sidebarItem.isCollapsed) pageNavigationVisible=\(presentation.sheetsVisible)"
            geometryHistory.append(message)
            print(message)
            // Include Tags as well as Title: they use different font sizes,
            // and a stale native field height can shift the whole heading.
            // Avoid font and sizing getters here: even a nominally read-only
            // native font lookup could perturb a cached layout measurement.
            let fields = headingNativeFields(in: detailView)
            let countMessage = "Heading native fields [\(phase)] count=\(fields.count)"
            geometryHistory.append(countMessage)
            print(countMessage)
            for (index, field) in fields.enumerated() {
                let fieldMessage = "Heading native field [\(phase)] index=\(index) id=\(ObjectIdentifier(field))"
                    + " placeholder=\(field.placeholderString ?? "nil")"
                    + " frame=\(NSStringFromRect(field.frame)) bounds=\(NSStringFromRect(field.bounds)) inHost=\(NSStringFromRect(field.convert(field.bounds, to: host.view)))"
                geometryHistory.append(fieldMessage)
                print(fieldMessage)
            }
        }

        func checkHeadingFieldAllocations(_ phase: String) throws {
            for (placeholder, expected) in [("Page title", expectedTitleHeight), ("Add tags, separated by commas", expectedTagHeight)] {
                let fields = headingNativeFields(in: detailView).filter {
                    $0.placeholderString == placeholder && !$0.isHiddenOrHasHiddenAncestor
                }
                let heights = fields.map { $0.frame.height }
                try check(fields.count == 1 && heights.allSatisfy { $0.isFinite && abs($0 - expected) < 0.5 },
                          "\(phase) allocates one \(placeholder) field at its native font height (actual=\(heights), expected=\(expected))")
            }
        }

        func recordFailedHeadingRestore(_ phase: String, initialHeight: CGFloat, initialResult: Bool) {
            guard !initialResult else { return }
            let start = ProcessInfo.processInfo.systemUptime
            let deadline = start + 1
            var previousSample = start
            var sampleCount = 0
            var maximumGap: TimeInterval = 0
            repeat {
                let remaining = deadline - ProcessInfo.processInfo.systemUptime
                guard remaining > 0 else { break }
                // Observe only normal run-loop work. Later recovery is evidence,
                // never a replacement for the failed initial observation.
                RunLoop.main.run(until: Date(timeIntervalSinceNow: min(0.016, remaining)))
                let now = ProcessInfo.processInfo.systemUptime
                let gap = now - previousSample
                maximumGap = max(maximumGap, gap)
                previousSample = now
                sampleCount += 1
                logHeadingGeometry("\(phase) passive sample\(sampleCount) elapsed=\(now - start) gap=\(gap)")
            } while ProcessInfo.processInfo.systemUptime < deadline
            let summary = "Heading restore passive summary [\(phase)] samples=\(sampleCount) elapsed=\(ProcessInfo.processInfo.systemUptime - start) maximumSampleGap=\(maximumGap)"
                + " initialHeight=\(initialHeight) baselineHeight=\(normalHeight) finalHeight=\(scroll.bounds.height) initialResult=\(initialResult)"
            geometryHistory.append(summary)
            print(summary)
            // Only after preserving a failed result and all passive evidence
            // may the diagnostic ask for metrics that can initiate layout.
            for (index, field) in headingNativeFields(in: detailView).enumerated() {
                let observedFrame = field.frame
                let intrinsic = field.intrinsicContentSize
                let fitting = field.fittingSize
                let cellSize = field.cell?.cellSize
                let metrics = "Heading failed native metrics [\(phase)] index=\(index) id=\(ObjectIdentifier(field))"
                    + " placeholder=\(field.placeholderString ?? "nil") font=\(field.font?.fontName ?? "nil") pointSize=\(field.font?.pointSize ?? 0)"
                    + " observedFrame=\(NSStringFromRect(observedFrame)) intrinsic=\(NSStringFromSize(intrinsic)) fitting=\(NSStringFromSize(fitting)) cellSize=\(String(describing: cellSize)) frameAfterMetrics=\(NSStringFromRect(field.frame))"
                geometryHistory.append(metrics)
                print(metrics)
            }
        }

        func checkDetailGeometry(_ transition: String) throws {
            let detailRect = detailView.convert(detailView.bounds, to: host.view)
            let viewportRect = scroll.convert(scroll.bounds, to: host.view)
            let visibleViewport = scroll.convert(scroll.visibleRect, to: host.view)
            let splitRect = split.convert(split.bounds, to: host.view)
            let visibleNavigationRight = navigation.splitViewItems.dropLast().filter { !$0.isCollapsed }
                .map { $0.viewController.view.convert($0.viewController.view.bounds, to: host.view).maxX }
                .max() ?? splitRect.minX
            let tolerance: CGFloat = 2
            let contained = viewportRect.minX >= detailRect.minX - tolerance
                && viewportRect.maxX <= detailRect.maxX + tolerance
            let unclipped = visibleViewport.minX <= viewportRect.minX + tolerance
                && visibleViewport.maxX >= viewportRect.maxX - tolerance
            let stableInsets = abs(viewportRect.minX - max(detailRect.minX, visibleNavigationRight) - expectedLeadingInset) < tolerance
                && abs(detailRect.maxX - viewportRect.maxX - expectedTrailingInset) < tolerance
            let besideNavigation = viewportRect.minX >= visibleNavigationRight - tolerance
                && viewportRect.maxX <= splitRect.maxX + tolerance
            var automaticSafeArea = "unavailable"
            if #available(macOS 26.0, *) {
                automaticSafeArea = String(navigation.splitViewItems.last!.automaticallyAdjustsSafeAreaInsets)
            }
            geometryHistory.append("Workspace geometry [\(transition)] window=\(NSStringFromRect(window.frame)) host=\(NSStringFromRect(host.view.bounds)) split=\(NSStringFromRect(splitRect)) sidebar=\(NSStringFromRect(sidebarItem.viewController.view.convert(sidebarItem.viewController.view.bounds, to: host.view))) columnCount=\(navigation.splitViewItems.count) detail=\(NSStringFromRect(detailRect)) viewport=\(NSStringFromRect(viewportRect)) visible=\(NSStringFromRect(visibleViewport)) safeArea=\(detailView.safeAreaInsets) autoSafeArea=\(automaticSafeArea)")
            if !besideNavigation || !contained || !unclipped || !stableInsets {
                var ancestor: NSView? = scroll
                var depth = 0
                while let view = ancestor, depth < 16 {
                    geometryHistory.append("Workspace geometry ancestor\(depth) \(type(of: view)) frame=\(NSStringFromRect(view.frame)) bounds=\(NSStringFromRect(view.bounds)) inHost=\(NSStringFromRect(view.convert(view.bounds, to: host.view))) attached=\(view.window === window)")
                    if view === detailView { break }
                    ancestor = view.superview
                    depth += 1
                }
            }
            try check(besideNavigation,
                      "\(transition) keeps actual editor content beside visible navigation, not underneath it")
            try check(contained, "\(transition) keeps the editor viewport inside the native detail frame")
            try check(unclipped, "\(transition) keeps both editor viewport edges visible without parent clipping")
            try check(stableInsets, "\(transition) aligns editor content with the measured unobscured detail edges")
        }

        func checkPassiveSidebarCycle(sheetsVisible: Bool, tool: InkTool) throws {
            let initialCollapsed = sidebarItem.isCollapsed
            let savedCaret = editor.selectedRange()
            let savedContent = store.selectedSheet?.pageContent
            let savedText = editor.string
            let savedZoom = scroll.magnification
            let savedCursor = scroll.documentCursor
            for collapsed in [!initialCollapsed, initialCollapsed] {
                let transition = "passive native sidebar \(collapsed ? "hide" : "show") with page navigation \(sheetsVisible ? "visible" : "hidden") in \(tool.rawValue)"
                // Use the same animated AppKit action as the standard sidebar
                // control. No model change or page click may repair its layout.
                navigation.toggleSidebar(nil)
                let deadline = Date(timeIntervalSinceNow: 0.8)
                repeat {
                    RunLoop.main.run(until: min(deadline, Date(timeIntervalSinceNow: 0.02)))
                } while Date() < deadline
                // Deliberately do NOT call settle(), layoutSubtreeIfNeeded(),
                // adjustSubviews(), display(), or updateWindows() here. The old
                // forced-layout fixture masked a stale leading inset until the
                // user clicked the page after hiding the native sidebar.
                try check(sidebarItem.isCollapsed == collapsed
                          && presentation.sheetsVisible == sheetsVisible
                          && navigation.splitViewItems.count == 2,
                          "\(transition) changes only the requested native sidebar state")
                try checkDetailGeometry(transition)
                try check(findPage(host.view) === page && scroll.documentView === page
                          && page.textView === editor && editor.undoManager === undo && undo.canUndo,
                          "\(transition) retains the native editor and typing undo history without a click")
                try check(editor.selectedRange() == savedCaret && editor.string == savedText
                          && store.selectedSheet?.pageContent == savedContent
                          && abs(scroll.magnification - savedZoom) < 0.001,
                          "\(transition) retains caret, exact page content, and zoom without a click")
                if tool == .text {
                    try check(page.activeTool == .text && editor.isEditable && editor.isSelectable
                              && scroll.documentCursor === NSCursor.iBeam,
                              "\(transition) retains native text editing and cursor ownership")
                } else {
                    try check(page.activeTool == tool && !editor.isEditable && !editor.isSelectable
                              && scroll.documentCursor === savedCursor && page.activePageCursor === savedCursor
                              && page.inputView(at: NSPoint(x: 100, y: 100), event: nil) === page.inkView,
                              "\(transition) retains the pen cursor and ink routing without a click")
                }
            }
        }
        try checkDetailGeometry("resized sidebar and bottom page navigation")
        try check(presentation.headingVisible && presentation.sheetsVisible,
                  "heading and bottom page navigation begin independently visible")
        try checkPassiveSidebarCycle(sheetsVisible: true, tool: .text)
        try checkHeadingFieldAllocations("initial heading")

        logHeadingGeometry("before hide")
        presentation.toggleHeading()
        settle()
        logHeadingGeometry("after hide")
        try checkEditorSurvives("hiding the heading independently")
        try check(!presentation.headingVisible && presentation.sheetsVisible
                  && sidebarItem.isCollapsed == sidebarWasCollapsed,
                  "hiding the heading preserves sidebar and bottom page navigation")
        try check(scroll.bounds.height > normalHeight + 50,
                  "hiding the heading gives its vertical space to the same native editor")
        presentation.toggleHeading()
        settle()
        // Capture the original observation before diagnostic metric reads or
        // any additional run-loop turns can change its pass/fail outcome.
        let restoredHeadingHeight = scroll.bounds.height
        let restoredHeadingMatchesBaseline = abs(restoredHeadingHeight - normalHeight) < 5
        logHeadingGeometry("restored initial")
        try checkEditorSurvives("restoring the heading independently")
        recordFailedHeadingRestore("restored initial", initialHeight: restoredHeadingHeight, initialResult: restoredHeadingMatchesBaseline)
        try check(restoredHeadingMatchesBaseline,
                  "restoring the heading restores its previous layout height (initial=\(restoredHeadingHeight), baseline=\(normalHeight), delta=\(restoredHeadingHeight - normalHeight), tolerance<5)")
        try checkHeadingFieldAllocations("restored heading")

        // Repeat real heading transitions without forced layout, preference
        // changes, or page clicks. Every restore uses the original baseline;
        // a later successful cycle cannot erase an earlier mismatch.
        func waitForPassiveHeadingTurn() {
            let deadline = Date(timeIntervalSinceNow: 0.4)
            repeat {
                RunLoop.main.run(until: min(deadline, Date(timeIntervalSinceNow: 0.016)))
            } while Date() < deadline
        }
        for cycle in 1...100 {
            let phase = "repeated cycle\(cycle)"
            logHeadingGeometry("\(phase) before hide")
            presentation.toggleHeading()
            waitForPassiveHeadingTurn()
            let hiddenHeight = scroll.bounds.height
            logHeadingGeometry("\(phase) after hide")
            try checkEditorSurvives("\(phase) hiding heading passively")
            try check(!presentation.headingVisible && presentation.sheetsVisible
                      && sidebarItem.isCollapsed == sidebarWasCollapsed,
                      "\(phase) hiding heading preserves sidebar and page navigation")
            try check(hiddenHeight > normalHeight + 50,
                      "\(phase) hiding heading gives its vertical space to the editor (height=\(hiddenHeight), baseline=\(normalHeight))")
            presentation.toggleHeading()
            waitForPassiveHeadingTurn()
            let restoredHeight = scroll.bounds.height
            let matchesBaseline = abs(restoredHeight - normalHeight) < 5
            logHeadingGeometry("\(phase) restored initial")
            try checkEditorSurvives("\(phase) restoring heading passively")
            try check(presentation.headingVisible && presentation.sheetsVisible
                      && sidebarItem.isCollapsed == sidebarWasCollapsed,
                      "\(phase) restoring heading preserves sidebar and page navigation")
            recordFailedHeadingRestore("\(phase) restored initial", initialHeight: restoredHeight, initialResult: matchesBaseline)
            try check(matchesBaseline,
                      "\(phase) restored heading matches the original viewport height (initial=\(restoredHeight), baseline=\(normalHeight), delta=\(restoredHeight - normalHeight), tolerance<5)")
            try checkHeadingFieldAllocations(phase)
        }

        try navigatePassively("hide bottom page navigation", preservesSidebar: true) { presentation.toggleSheets() }
        try checkEditorSurvives("hiding only bottom page navigation")
        try check(!presentation.sheetsVisible && presentation.headingVisible
                  && sidebarItem.isCollapsed == sidebarWasCollapsed,
                  "the page-navigation toggle leaves the native sidebar and heading unchanged")
        try checkDetailGeometry("hiding bottom page navigation")
        try check(abs(scroll.bounds.width - normalWidth) < 5 && scroll.bounds.height > normalHeight + 30,
                  "hiding the bottom carousel frees vertical space without changing editor width")
        try checkPassiveSidebarCycle(sheetsVisible: false, tool: .text)
        try navigatePassively("restore bottom page navigation", preservesSidebar: true) { presentation.toggleSheets() }
        try checkEditorSurvives("restoring only bottom page navigation")
        try checkDetailGeometry("restoring bottom page navigation")
        try check(presentation.sheetsVisible && abs(scroll.bounds.width - normalWidth) < 5
                  && abs(scroll.bounds.height - normalHeight) < 5,
                  "restoring bottom navigation restores its original viewport height without a native middle pane")

        try navigatePassively("hide heading and sheets before full page") {
            presentation.headingVisible = false
            presentation.sheetsVisible = false
        }
        func checkWindowButtons(_ context: String) throws {
            guard let frameView = window.contentView?.superview else { throw Failure(description: context + " missing window frame") }
            for type: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
                guard let button = window.standardWindowButton(type) else { throw Failure(description: context + " missing native button \(type.rawValue)") }
                let center = CGPoint(x: button.bounds.midX, y: button.bounds.midY)
                let hit = frameView.hitTest(button.convert(center, to: frameView.superview))
                try check(button.window === window && button.isEnabled && button.action != nil
                          && !button.isHiddenOrHasHiddenAncestor && button.visibleRect.contains(center)
                          && (hit === button || hit?.isDescendant(of: button) == true),
                          "\(context) exposes the enabled native window button \(type.rawValue) at its center")
            }
        }
        try checkWindowButtons("Before Full Page")
        try navigatePassively("enter full page with hidden heading and sheets") { presentation.fullPage = true }
        try checkWindowButtons("In windowed Full Page")
        try checkEditorSurvives("full page with independently hidden heading and sheets")
        try check(navigation.splitViewItems.dropLast().allSatisfy(\.isCollapsed),
                  "full page still collapses every native navigation pane")
        try navigatePassively("exit full page with hidden heading and sheets") { presentation.fullPage = false }
        try checkWindowButtons("After leaving Full Page")
        try checkEditorSurvives("leaving full page with independently hidden chrome")
        try check(!presentation.headingVisible && !presentation.sheetsVisible
                  && sidebarItem.isCollapsed == sidebarWasCollapsed,
                  "full-page exit preserves the separately hidden heading and bottom navigation")
        try navigatePassively("re-enter full page before heading restore") { presentation.fullPage = true }
        try navigatePassively("restore only heading from full page") { presentation.toggleHeading() }
        try checkEditorSurvives("restoring only heading from full page")
        try check(!presentation.fullPage && presentation.headingVisible
                  && !presentation.sheetsVisible,
                  "heading restore exits full page without reopening hidden bottom navigation")
        try navigatePassively("enter full page before sheets restore") {
            presentation.headingVisible = false
            presentation.fullPage = true
        }
        try navigatePassively("restore only sheets from full page", preservesSidebar: true) { presentation.toggleSheets() }
        try checkEditorSurvives("restoring only sheets from full page")
        try check(presentation.fullPage && presentation.sheetsVisible && sidebarItem.isCollapsed
                  && !presentation.headingVisible && diagnosticControls.control("page-carousel") != nil,
                  "pinned page navigation appears in full page with sidebar and heading still hidden")
        try navigatePassively("leave full page with restored page navigation") { presentation.fullPage = false }
        presentation.headingVisible = true
        settle()

        try navigatePassively("enter full page with visible sheets") { presentation.fullPage = true }
        try checkEditorSurvives("entering full page")
        try check(abs(scroll.bounds.width - (normalWidth + normalSidebarWidth)) < 5,
                  "full page gives the measured visible sidebar width to the same editor")
        let toolsHeight = scroll.bounds.height
        presentation.toolsVisible = false
        settle()
        try checkEditorSurvives("hiding drawing tools")
        try check(scroll.bounds.height > toolsHeight + 30,
                  "hiding tools gives their vertical space to the native editor")
        try navigatePassively("exit full page with tools hidden") { presentation.fullPage = false }
        try checkEditorSurvives("restoring navigation with tools hidden")
        try check(abs(scroll.bounds.width - normalWidth) < 5,
                  "full-page exit restores the previous width at its first callback-idle boundary before tools change")
        presentation.toolsVisible = true
        settle()
        try checkEditorSurvives("restoring drawing tools")
        try check(abs(scroll.bounds.width - normalWidth) < 5,
                  "leaving full page restores the previous navigation layout")
        try check(window.makeFirstResponder(editor), "typing undo can regain its original responder")
        undo.undo()
        settle()
        try check(editor.string == originalText && store.selectedSheet?.body == originalText && undo.canRedo,
                  "typing undo still restores native text and storage after all chrome transitions")
        undo.redo()
        settle()
        try check(editor.string == typedText && store.selectedSheet?.body == typedText,
                  "typing redo still restores Unicode content after all chrome transitions")

        preferences.set("pen", forKey: "inkTool")
        settle()
        try check(page.activeTool == .pen, "workspace tool preference selects the mounted native pen")
        let tipCursor = page.inkView.tipCursor()
        for fullPage in [true, false] {
            try navigatePassively("pen full page \(fullPage)") {
                presentation.fullPage = fullPage
                presentation.toolsVisible = !fullPage
            }
            try check(findPage(host.view) === page && scroll.documentCursor === tipCursor
                      && page.activePageCursor === tipCursor,
                      "pen cursor ownership and native page survive full page \(fullPage)")
            try check(page.inputView(at: NSPoint(x: 100, y: 100), event: nil) === page.inkView,
                      "pen input still reaches ink over the text layer after full page \(fullPage)")
        }

        for visible in [true, false] {
            try navigatePassively("establish pen sheets visibility \(visible)") { presentation.sheetsVisible = visible }
            try checkPassiveSidebarCycle(sheetsVisible: visible, tool: .pen)
        }
        try navigatePassively("restore pen sheets fixture") { presentation.sheetsVisible = true }

        let contentBeforeScenery = store.selectedSheet?.pageContent
        let caretBeforePaperChanges = editor.selectedRange()
        for theme in [WorkspaceTheme.classic] + WorkspaceTheme.photographicThemes {
            preferences.set(theme.rawValue, forKey: "workspaceTheme")
            for appearance in [ColorScheme.light, .dark] {
                host.rootView = ContentView(presentation: presentation)
                    .environmentObject(store)
                    .environmentObject(inputDevice)
                    .defaultAppStorage(preferences)
                    .environment(\.workspaceDiagnosticControls, diagnosticControls)
                    .preferredColorScheme(appearance)
                settle(0.25)
                let activeTip = page.inkView.tipCursor()
                try check(findPage(host.view) === page && page.textView === editor
                          && store.selectedSheet?.pageContent == contentBeforeScenery
                          && abs(scroll.magnification - 1.25) < 0.001
                          && editor.undoManager === undo && undo.canUndo
                          && editor.selectedRange() == caretBeforePaperChanges,
                          "\(theme.rawValue) \(appearance) preserves the editor, notes, caret, undo, and zoom")
                let expectedPaper = PageColorScheme.system.resolved(isDark: appearance == .dark, scenery: theme.rawValue)
                try check(page.theme == expectedPaper && page.paperView.theme == expectedPaper
                          && page.inkView.theme == expectedPaper
                          && editor.appearance?.name == (expectedPaper.isDark ? .darkAqua : .aqua),
                          "\(theme.rawValue) \(appearance) matches native paper, ink, and text appearance to the scenery")
                try check(page.activeTool == .pen && !editor.isEditable && !editor.isSelectable
                          && scroll.documentCursor === activeTip && page.activePageCursor === activeTip
                          && page.inputView(at: NSPoint(x: 100, y: 100), event: nil) === page.inkView,
                          "\(theme.rawValue) \(appearance) keeps pen cursor ownership and routes input to ink")
            }
        }

        // Explicit papers must remain fixed when both the surrounding scenery
        // and system appearance change. Exercise the mounted editor so this
        // catches accidental view replacement as well as preference wiring.
        for choice in PageColorScheme.allCases where choice != .system {
            preferences.set(choice.rawValue, forKey: "pageColorScheme")
            let expectedPaper = choice.resolved(isDark: false)
            for appearance in [ColorScheme.light, .dark] {
                preferences.set(appearance == .light ? "ruby-hills" : "nature", forKey: "workspaceTheme")
                host.rootView = ContentView(presentation: presentation)
                    .environmentObject(store)
                    .environmentObject(inputDevice)
                    .defaultAppStorage(preferences)
                    .environment(\.workspaceDiagnosticControls, diagnosticControls)
                    .preferredColorScheme(appearance)
                settle(0.25)
                try check(page.theme == expectedPaper && page.paperView.theme == expectedPaper
                          && page.inkView.theme == expectedPaper
                          && editor.appearance?.name == (expectedPaper.isDark ? .darkAqua : .aqua),
                          "\(choice.rawValue) stays fixed with matching native text appearance through \(appearance) scenery changes")
                try check(findPage(host.view) === page && page.textView === editor
                          && store.selectedSheet?.pageContent == contentBeforeScenery
                          && editor.undoManager === undo && undo.canUndo
                          && editor.selectedRange() == caretBeforePaperChanges
                          && abs(scroll.magnification - 1.25) < 0.001,
                          "\(choice.rawValue) \(appearance) preserves editor identity, content, caret, undo, and zoom")
                let activeTip = page.inkView.tipCursor()
                try check(page.activeTool == .pen && !editor.isEditable && !editor.isSelectable
                          && scroll.documentCursor === activeTip && page.activePageCursor === activeTip
                          && page.inputView(at: NSPoint(x: 100, y: 100), event: nil) === page.inkView,
                          "\(choice.rawValue) \(appearance) retains pen cursor ownership and ink routing")
            }
        }
        preferences.set("system", forKey: "pageColorScheme")
        settle(0.25)

        func checkSheetBadgePassesThrough(_ transition: String, topOffset: CGFloat) throws {
            let local = NSPoint(x: scroll.bounds.maxX - 40,
                                y: scroll.isFlipped ? scroll.bounds.minY + topOffset : scroll.bounds.maxY - topOffset)
            // NSView.hitTest receives a point in its superview coordinates.
            // Exercise the complete SwiftUI overlay hierarchy, rather than
            // directly asking the native page which input view it would use.
            let point = scroll.convert(local, to: host.view.superview)
            let hit = host.view.hitTest(point)
            let reachesInk = hit === page.inkView || (hit?.isDescendant(of: page.inkView) ?? false)
            try check(reachesInk, "\(transition) sheet badge passes pen hit testing through to native ink (hit=\(String(describing: hit.map { String(describing: type(of: $0)) })))")
            try check(findPage(host.view) === page && scroll.documentCursor === page.inkView.tipCursor(),
                      "\(transition) sheet badge retains the native page and pen cursor")
        }
        try checkSheetBadgePassesThrough("visible-toolbar", topOffset: 15)
        presentation.toolsVisible = false
        settle()
        try checkSheetBadgePassesThrough("hidden-toolbar below floating controls", topOffset: 82)
        presentation.toolsVisible = true
        settle()

        // An offscreen NSHostingView need not publish SwiftUI's virtual AX
        // children until an external accessibility client engages the app.
        // Dispatch each button's real key equivalent through this window
        // instead. Disabled or absent controls reject it, so this still catches
        // the Trash regression without bypassing the button action or posting
        // global keyboard input.
        func press(_ label: String, key: String, keyCode: UInt16, expecting expected: () -> Bool) throws {
            guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero,
                                              modifierFlags: [.command, .shift], timestamp: 0,
                                              windowNumber: window.windowNumber, context: nil,
                                              characters: key == "2" ? "@" : key.uppercased(), charactersIgnoringModifiers: key,
                                              isARepeat: false, keyCode: keyCode) else {
                throw Failure(description: "Cannot create the local '\(label)' key equivalent")
            }
            let priorIntent = (presentation.fullPage, presentation.sheetsVisible)
            try navigatePassively(label) {
                try check(window.performKeyEquivalent(with: event), "\(label) has an enabled control accepting its real key equivalent")
            }
            if priorIntent == (presentation.fullPage, presentation.sheetsVisible) { settle() }
            try check(expected(), "\(label) changes the workspace presentation")
        }

        let wideSize = window.contentLayoutRect.size
        let narrowCaret = editor.selectedRange()
        let narrowCursor = scroll.documentCursor
        window.setContentSize(NSSize(width: 880, height: 720))
        settle()
        try check(findPage(host.view) === page && page.textView === editor && editor.undoManager === undo
                  && undo.canUndo && editor.selectedRange() == narrowCaret,
                  "narrow-window layout preserves the editor, caret, and undo history")
        try press("Hide heading at narrow width", key: "h", keyCode: 4, expecting: { !presentation.headingVisible })
        try press("Restore heading at narrow width", key: "h", keyCode: 4, expecting: { presentation.headingVisible })
        try press("Hide sheets at narrow width", key: "2", keyCode: 19, expecting: { !presentation.sheetsVisible })
        try press("Restore sheets at narrow width", key: "2", keyCode: 19, expecting: { presentation.sheetsVisible })
        presentation.toolsVisible = false
        settle()
        try press("Floating hide-heading control", key: "h", keyCode: 4, expecting: { !presentation.headingVisible })
        try press("Floating hide-sheets control", key: "2", keyCode: 19, expecting: { !presentation.sheetsVisible })
        try press("Floating restore-heading control", key: "h", keyCode: 4, expecting: { presentation.headingVisible })
        try press("Floating restore-sheets control", key: "2", keyCode: 19, expecting: { presentation.sheetsVisible })
        try check(findPage(host.view) === page && editor.selectedRange() == narrowCaret
                  && editor.undoManager === undo && undo.canUndo && scroll.documentCursor === narrowCursor
                  && abs(scroll.magnification - 1.25) < 0.001,
                  "narrow floating restores retain editor identity, caret, undo, zoom, and pen cursor")
        presentation.toolsVisible = true
        window.setContentSize(wideSize)
        settle()

        presentation.toolsVisible = false
        store.trash(sheetID)
        store.filter = .trash
        store.folderID = nil
        store.sheetID = sheetID
        settle()
        try check(store.selectedSheet?.isTrashed == true && findPage(host.view) != nil,
                  "trashed sheet mounts as a real read-only detail")
        let trashedContent = store.selectedSheet?.pageContent
        try press("Hide heading in Trash with tools hidden", key: "h", keyCode: 4, expecting: { !presentation.headingVisible })
        try press("Hide sheets in Trash with tools hidden", key: "2", keyCode: 19, expecting: { !presentation.sheetsVisible })
        try press("Full page with hidden Trash chrome", key: "f", keyCode: 3, expecting: { presentation.fullPage })
        try press("Restore heading from full-page Trash", key: "h", keyCode: 4,
                  expecting: { !presentation.fullPage && presentation.headingVisible && !presentation.sheetsVisible })
        try press("Hide heading again in Trash", key: "h", keyCode: 4, expecting: { !presentation.headingVisible })
        try press("Full page before restoring Trash sheets", key: "f", keyCode: 3, expecting: { presentation.fullPage })
        try press("Restore sheets from full-page Trash", key: "2", keyCode: 19,
                  expecting: { presentation.fullPage && presentation.sheetsVisible && !presentation.headingVisible })
        try press("Restore heading in Trash", key: "h", keyCode: 4,
                  expecting: { !presentation.fullPage && presentation.sheetsVisible && presentation.headingVisible })
        try check(store.selectedSheet?.pageContent == trashedContent && findPage(host.view) === page,
                  "all independent Trash chrome controls remain enabled without editing read-only note content")
        try press("Full page", key: "f", keyCode: 3, expecting: { presentation.fullPage })
        try press("Show drawing toolbar", key: "t", keyCode: 17, expecting: { presentation.toolsVisible })
        try press("Exit full page", key: "f", keyCode: 3, expecting: { !presentation.fullPage })
        try press("Hide drawing toolbar", key: "t", keyCode: 17, expecting: { !presentation.toolsVisible })
        try press("Show drawing toolbar", key: "t", keyCode: 17, expecting: { presentation.toolsVisible })

        for id in ["page.clipboard.copy", "page.clipboard.paste"] {
            guard let control = diagnosticControls.control(id) else { throw Failure(description: "Missing read-only toolbar control " + id) }
            try check(!control.isEnabled && !control.perform(), "\(id) is disabled on a trashed page")
        }
        try press("Full page", key: "f", keyCode: 3, expecting: { presentation.fullPage })
        store.sheetID = nil
        settle()
        try check(store.selectedSheet == nil && !presentation.fullPage,
                  "losing sheet selection exits full page instead of stranding the empty workspace")
        try check(findPage(host.view) == nil, "empty selection removes the old sheet detail")

        // SwiftUI does not vend virtual AX nodes in this inactive offscreen
        // process. Injected, inert backgrounds capture the real mounted Button
        // closures/state/frames instead. They are absent from ordinary windows.
        func requireControl(_ identifier: String) throws -> WorkspaceDiagnosticControls.Control {
            guard let control = diagnosticControls.control(identifier) else {
                throw Failure(description: "Mounted workspace control is unavailable: \(identifier)")
            }
            return control
        }
        func pressControl(_ identifier: String) throws {
            let control = try requireControl(identifier)
            try check(control.isEnabled && control.perform(),
                      "actual mounted workspace control \(identifier) executes its enabled production action")
        }

        // Start a separate two-sheet fixture after the original editor's checks.
        // A sheet's editor may change identity; window-level navigation must not.
        preferences.set("text", forKey: "inkTool")
        preferences.set("classic", forKey: "workspaceTheme")
        presentation.fullPage = false
        presentation.headingVisible = true
        presentation.toolsVisible = true
        presentation.sheetsVisible = true
        store.create(.workbook, title: "Switch regression", parent: nil)
        let switchWorkbook = try require(store.folderID, "switch fixture workbook")
        store.create(.chapter, title: "Shared chapter", parent: switchWorkbook)
        let switchChapter = try require(store.folderID, "switch fixture chapter")
        store.create(.topic, title: "Nested topic", parent: switchChapter)
        let nestedTopic = try require(store.folderID, "nested empty-parent fixture topic")
        store.create(.sheet, title: "Nested", parent: nestedTopic)
        let nestedSheet = try require(store.sheetID, "nested fixture page")
        store.update(nestedSheet) { $0.body = "Explicit nested browser selection" }
        presentation.sheetsVisible = false
        store.chooseFolder(switchChapter, directPagesOnly: true)
        settle()
        try check(store.sheetID == nil && findPage(host.view) == nil && !presentation.sheetsVisible,
                  "an empty direct chapter stays blank despite nested pages and preserves the hidden-navigation preference")
        let emptyCarousel = diagnosticControls.control("page-carousel")
        let emptyAdd = diagnosticControls.control("page-carousel-add")
        try check(emptyCarousel != nil, "the forced empty-folder carousel mounts its actual native background")
        try check(emptyAdd != nil, "an empty direct chapter keeps its actual Add button reachable when navigation was hidden")
        // The browser's List selection uses this same binding while retaining
        // the viewed ancestor; it must not be reset to the empty direct folder.
        store.sheetID = nestedSheet
        waitPassively(until: { findPage(host.view)?.textView.string == "Explicit nested browser selection" }, timeout: 3)
        try check(store.folderID == switchChapter && store.sheetID == nestedSheet
                  && findPage(host.view)?.textView.string == "Explicit nested browser selection",
                  "an explicitly selected nested browser result remains selected under its viewed ancestor")
        store.chooseFolder(switchChapter, directPagesOnly: true)
        settle() // Mount the empty chapter's real carousel before its Add action.
        try pressControl("page-carousel-add")
        waitPassively(until: { store.sheetID != nil && findPage(host.view) != nil }, timeout: 3)
        let firstSheet = try require(store.sheetID, "first switch fixture sheet")
        try check(store.selectedSheet?.title == "" && store.selectedSheet?.sheetNumber == 1
                  && store.selectedSheet?.parentID == switchChapter,
                  "carousel Add creates and selects a blank first page without a naming dialog")
        let firstBlankUndo = try requireControl("page.history.undo")
        let firstBlankRedo = try requireControl("page.history.redo")
        try check(!firstBlankUndo.isEnabled && !firstBlankRedo.isEnabled,
                  "the actual Undo and Redo toolbar controls are disabled on a new blank page")
        store.rename(firstSheet, to: "First")
        store.update(firstSheet) { $0.body = "Switch fixture A" }
        presentation.sheetsVisible = true
        settle() // Content is fixture setup, outside switch sampling.
        try pressControl("page-carousel-add")
        waitPassively(until: { store.sheetID != firstSheet && findPage(host.view) != nil }, timeout: 3)
        let secondSheet = try require(store.sheetID, "second switch fixture sheet")
        try check(store.selectedSheet?.title == "" && store.selectedSheet?.sheetNumber == 2
                  && store.library.node(id: firstSheet)?.body == "Switch fixture A",
                  "carousel Add appends the next blank numbered page and preserves the previous page")
        store.rename(secondSheet, to: "Second")
        store.update(secondSheet) { $0.body = "Switch fixture B" }
        store.folderID = nil
        store.sheetID = firstSheet
        settle()
        try pressControl("page-carousel-add")
        waitPassively(until: { store.sheetID != firstSheet && store.sheetID != secondSheet }, timeout: 3)
        let extraSheet = try require(store.sheetID, "All sheets carousel new page")
        try check(store.selectedSheet?.parentID == switchChapter && store.selectedSheet?.title == ""
                  && store.selectedSheet?.sheetNumber == 3,
                  "carousel Add in All sheets appends to the viewed page's immediate parent")
        store.trash(extraSheet)
        store.create(.chapter, title: "Other chapter", parent: switchWorkbook)
        let otherChapter = try require(store.folderID, "other reorder fixture chapter")
        store.create(.topic, title: "Unrelated folder", parent: otherChapter)
        store.create(.sheet, title: "Other", parent: otherChapter)
        let otherSheet = try require(store.sheetID, "interleaved reorder fixture page")
        store.update(otherSheet) { $0.body = "Other parent content" }
        store.folderID = nil
        store.sheetID = firstSheet
        settle()
        let reorderIDs: Set<UUID> = [firstSheet, secondSheet, otherSheet]
        try check(store.visibleSheets.filter { reorderIDs.contains($0.id) }.map(\.id) == [firstSheet, otherSheet, secondSheet],
                  "All sheets fixture interleaves different parents' local page orders")
        let firstBeforeReorder = try require(store.library.node(id: firstSheet), "reorder original page")
        let otherBeforeReorder = try require(store.library.node(id: otherSheet), "reorder unrelated page")
        let reorderPage = try require(findPage(host.view), "reorder mounted editor")
        let reorderHistory = reorderPage.textView.undoManager
        try check(store.reorderSheet(firstSheet, before: nil), "actual carousel reorder action accepts an immediate sibling move in All sheets")
        waitPassively(until: { store.sheetNumber(firstSheet) == 2 })
        try check(store.library.children(of: switchChapter).filter { $0.kind == .sheet }.map(\.id) == [secondSheet, firstSheet]
                  && store.sheetNumber(secondSheet) == 1 && store.sheetNumber(firstSheet) == 2
                  && store.sheetID == firstSheet && store.library.node(id: firstSheet)?.pageContent == firstBeforeReorder.pageContent
                  && store.library.node(id: firstSheet)?.createdAt == firstBeforeReorder.createdAt
                  && store.library.node(id: otherSheet) == otherBeforeReorder
                  && findPage(host.view) === reorderPage && reorderPage.textView.undoManager === reorderHistory,
                  "reordering uses siblings rather than mixed visible offsets and preserves identity, content, metadata and native editor")
        let beforeRejectedReorder = store.library
        try check(!store.reorderSheet(firstSheet, before: otherSheet) && store.library == beforeRejectedReorder && store.sheetID == firstSheet,
                  "a cross-parent carousel reorder target is rejected atomically")
        try check(store.reorderSheet(firstSheet, before: secondSheet), "carousel reorder restores the original sibling order")
        store.folderID = switchChapter
        settle()

        // Drive the mounted SwiftUI drag source and drop action with an in-process
        // item provider. The fixture never posts a pointer event or uses a pasteboard.
        func reorderControl(_ surface: String, _ id: UUID) throws -> WorkspaceDiagnosticControls.Control {
            let key = "reorder-\(surface)-\(id.uuidString)"
            waitPassively(until: { diagnosticControls.control(key)?.view?.bounds.isEmpty == false }, timeout: 3)
            return try requireControl(key)
        }
        func provider(_ surface: String, _ id: UUID) throws -> NSItemProvider {
            let control = try reorderControl(surface, id)
            return try require(control.source?(), "mounted \(surface) drag source")
        }
        func drop(_ providers: [NSItemProvider], on surface: String, _ id: UUID, after: Bool,
                  beforePerform: () -> Void = {}) throws -> Bool {
            let control = try reorderControl(surface, id)
            let bounds = try require(control.view?.bounds, "mounted \(surface) target bounds")
            let action = try require(control.drop, "mounted \(surface) drop action")
            // Exercise opposite halves of the two axes to catch transposed hit tests.
            let fraction: CGFloat = after ? 0.75 : 0.25
            let xFraction = surface == "strip" ? fraction : 1 - fraction
            let point = CGPoint(x: bounds.width * xFraction, y: bounds.height * (1 - xFraction))
            beforePerform()
            return action(providers, point)
        }
        func checkReorder(_ surface: String, moving source: UUID, relativeTo target: UUID,
                          after: Bool, expected: [UUID]) throws {
            let horizontal = surface == "strip"
            let parent = surface == "chapter" ? switchWorkbook : switchChapter
            let kind: NoteKind = surface == "chapter" ? .chapter : .sheet
            let incoming = try provider(surface, source)
            // Measure the mounted release handler through publication of the expected
            // order. Fixture control lookup and passive run-loop polling are outside it.
            var started: TimeInterval?
            var elapsed: TimeInterval?
            let observation = store.$library.sink { snapshot in
                guard let started, elapsed == nil,
                      snapshot.children(of: parent).filter({ $0.kind == kind }).map(\.id) == expected else { return }
                elapsed = ProcessInfo.processInfo.systemUptime - started
            }
            defer { observation.cancel() }
            let accepted = try drop([incoming], on: surface, target, after: after) {
                started = ProcessInfo.processInfo.systemUptime
            }
            try check(accepted, "the mounted \(surface) target accepts a sibling drag")
            func order() -> [UUID] {
                store.library.children(of: parent).filter { $0.kind == kind }.map(\.id)
            }
            waitPassively(until: { order() == expected }, timeout: 3)
            let interval = try require(elapsed, "observed mounted reorder publication")
            print("Mounted reorder [\(surface)] after=\(after) release-to-library-ms=\(String(format: "%.3f", interval * 1000))")
            try check(order() == expected,
                      "dropping on the \(after ? "second" : "first") \(horizontal ? "horizontal" : "vertical") half of a \(surface) target commits the corresponding sibling order")
        }

        let dragOriginal = reorderPage.textView.string
        try typeFixture(" drag history", in: reorderPage)
        let dragCaret = NSRange(location: 1, length: 2)
        reorderPage.textView.setSelectedRange(dragCaret)
        let dragContent = store.selectedSheet?.pageContent
        let beforeCancel = store.library
        _ = try provider("strip", firstSheet) // A drag that ends without a drop.
        let wrongKind = try provider("chapter", otherChapter)
        let rejected = try drop([wrongKind], on: "strip", secondSheet, after: true)
        let pageProvider = try provider("strip", firstSheet)
        let textProvider = NSItemProvider(object: "external" as NSString)
        let external = try drop([textProvider], on: "strip", secondSheet, after: true)
        let mixed = try drop([pageProvider, textProvider], on: "strip", secondSheet, after: true)
        try check(!rejected && !external && !mixed && store.library == beforeCancel,
                  "cancellation, cross-kind drops, ordinary text and mixed drag sessions leave the notebook intact")
        // Native drag systems can wrap the source provider before delivery.
        let identifier = try require(pageProvider.registeredTypeIdentifiers.first, "private reorder representation")
        let wrapped = NSItemProvider()
        wrapped.registerDataRepresentation(forTypeIdentifier: identifier, visibility: .ownProcess) { receive in
            pageProvider.loadDataRepresentation(forTypeIdentifier: identifier, completionHandler: receive)
        }
        let acceptedWrapped = try drop([wrapped], on: "strip", secondSheet, after: true)
        waitPassively(until: { store.sheetNumber(firstSheet) == 2 }, timeout: 3)
        let replayed = try drop([pageProvider], on: "strip", secondSheet, after: false)
        try check(acceptedWrapped && store.sheetNumber(firstSheet) == 2 && !replayed,
                  "a valid wrapped provider completes once and its original cannot replay the drop")
        try checkReorder("strip", moving: firstSheet, relativeTo: secondSheet, after: false,
                         expected: [firstSheet, secondSheet])
        try checkReorder("strip", moving: firstSheet, relativeTo: secondSheet, after: true,
                         expected: [secondSheet, firstSheet])
        try check(store.sheetNumber(firstSheet) == 2 && store.sheetNumber(secondSheet) == 1,
                  "dragging a page past the last page updates the visible numbering")
        try checkReorder("strip", moving: firstSheet, relativeTo: secondSheet, after: false,
                         expected: [firstSheet, secondSheet])
        try checkReorder("chapter", moving: switchChapter, relativeTo: otherChapter, after: true,
                         expected: [otherChapter, switchChapter])
        try checkReorder("chapter", moving: switchChapter, relativeTo: otherChapter, after: false,
                         expected: [switchChapter, otherChapter])
        settle()
        try check(store.folderID == switchChapter && store.sheetID == firstSheet
                  && store.selectedSheet?.pageContent == dragContent && findPage(host.view) === reorderPage
                  && reorderPage.textView.selectedRange() == dragCaret && reorderPage.textView.undoManager === reorderHistory
                  && reorderHistory?.canUndo == true,
                  "dragging pages and chapters preserves the selected page, native editor, caret and pending typing undo")
        reorderHistory?.undo()
        waitPassively(until: { store.selectedSheet?.body == dragOriginal })
        try check(reorderPage.textView.string == dragOriginal && store.selectedSheet?.body == dragOriginal,
                  "the same page's pre-drag typing can still be undone after reordering")

        try pressControl("page-browser-button")
        let nestedProvider = try provider("browser", nestedSheet)
        let beforeCrossParent = store.library
        let acceptedCrossParent = try drop([nestedProvider], on: "browser", firstSheet, after: false)
        try check(!acceptedCrossParent && store.library == beforeCrossParent,
                  "Browse pages rejects a drop across folders in a list containing nested pages")
        try checkReorder("browser", moving: secondSheet, relativeTo: firstSheet, after: false,
                         expected: [secondSheet, firstSheet])
        try checkReorder("browser", moving: secondSheet, relativeTo: firstSheet, after: true,
                         expected: [firstSheet, secondSheet])
        try check(diagnosticControls.control("page-browser-button")?.value == "open"
                  && store.folderID == switchChapter && store.sheetID == firstSheet && findPage(host.view) === reorderPage,
                  "reordering the unselected page keeps Browse pages open on the original sheet")
        try pressControl("page-browser-button")
        try pressControl("page-carousel-\(secondSheet.uuidString)")
        waitPassively(until: { store.sheetID == secondSheet && findPage(host.view)?.textView.string == "Switch fixture B" }, timeout: 3)
        let selectedDot = try requireControl("page-carousel-\(secondSheet.uuidString)")
        let unselectedDot = try requireControl("page-carousel-\(firstSheet.uuidString)")
        let selectedDotFrame = try require(selectedDot.frame(in: host.view), "selected carousel native frame")
        try check(selectedDot.value == "Current page" && unselectedDot.value == "Not selected"
                  && selectedDotFrame.width >= 43.5 && selectedDotFrame.height >= 43.5,
                  "actual carousel buttons supply selected semantics and allocate a full-sized native button background")
        try pressControl("page-carousel-\(firstSheet.uuidString)")
        waitPassively(until: { store.sheetID == firstSheet && findPage(host.view)?.textView.string == "Switch fixture A" }, timeout: 3)

        func require<T>(_ value: T?, _ label: String) throws -> T {
            guard let value else { throw Failure(description: "Missing \(label)") }
            return value
        }
        func probes(in view: NSView) -> [WorkspaceNavigationProbe] {
            let own = (view as? WorkspaceNavigationProbe).map { $0.window === window ? [$0] : [] } ?? []
            return own + view.subviews.flatMap { probes(in: $0) }
        }
        func switchFrames(_ activePage: UnifiedMacPageView) -> [NSRect]? {
            guard let activeScroll = activePage.enclosingScrollView,
                  let activeDetail = navigation.splitViewItems.last?.viewController.view else { return nil }
            let detailRect = activeDetail.convert(activeDetail.bounds, to: host.view)
            let viewport = activeScroll.convert(activeScroll.bounds, to: host.view)
            // SwiftUI header/tools are virtual accessibility elements offscreen.
            // Their shared native region above the viewport must remain steady.
            let chrome = NSRect(x: viewport.minX, y: detailRect.minY, width: viewport.width,
                                height: max(0, viewport.minY - detailRect.minY))
            return [detailRect, chrome, viewport]
        }
        func switchSnapshot(_ phase: String, page activePage: UnifiedMacPageView?, frames: [NSRect]?, includeFonts: Bool = false) -> String {
            var snapshot = "Sheet switch snapshot [\(phase)] window=\(NSStringFromRect(window.frame))"
                + " contentLayout=\(NSStringFromRect(window.contentLayoutRect)) hostFrame=\(NSStringFromRect(host.view.frame)) hostBounds=\(NSStringFromRect(host.view.bounds))"
                + " selectedSheet=\(String(describing: store.sheetID))"
            if let frames {
                snapshot += " detail=\(NSStringFromRect(frames[0])) chrome=\(NSStringFromRect(frames[1])) viewport=\(NSStringFromRect(frames[2]))"
            } else { snapshot += " frames=unavailable" }
            if let activePage, let activeScroll = activePage.enclosingScrollView {
                snapshot += " pageID=\(ObjectIdentifier(activePage)) pageFrame=\(NSStringFromRect(activePage.frame)) pageBounds=\(NSStringFromRect(activePage.bounds))"
                    + " scrollFrame=\(NSStringFromRect(activeScroll.frame)) scrollBounds=\(NSStringFromRect(activeScroll.bounds))"
                    + " clipFrame=\(NSStringFromRect(activeScroll.contentView.frame)) clipBounds=\(NSStringFromRect(activeScroll.contentView.bounds))"
                    + " magnification=\(activeScroll.magnification) fitsPageWidth=\(String(describing: (activeScroll as? PageZoomScrollView)?.fitsPageWidth))"
            } else { snapshot += " page=unavailable" }
            // Capture every field frame before any optional font read. Healthy
            // observations never ask for fonts or intrinsic/fitting measures.
            func nativeFields(in view: NSView) -> [NSTextField] {
                let own = (view as? NSTextField).map { [$0] } ?? []
                return own + view.subviews.flatMap { nativeFields(in: $0) }
            }
            if let activeDetail = navigation.splitViewItems.last?.viewController.view {
                let fields = nativeFields(in: activeDetail)
                snapshot += " nativeFieldCount=\(fields.count)"
                for (index, field) in fields.enumerated() {
                    snapshot += " field\(index)={id:\(ObjectIdentifier(field)),placeholder:\(field.placeholderString ?? "nil"),frame:\(NSStringFromRect(field.frame)),bounds:\(NSStringFromRect(field.bounds)),inHost:\(NSStringFromRect(field.convert(field.bounds, to: host.view)))}"
                }
                if includeFonts {
                    for (index, field) in fields.enumerated() {
                        snapshot += " observedDriftFieldFont\(index)={id:\(ObjectIdentifier(field)),font:\(field.font?.fontName ?? "nil"),pointSize:\(field.font?.pointSize ?? 0)}"
                    }
                }
            }
            return snapshot
        }
        func typeFixture(_ suffix: String, in activePage: UnifiedMacPageView) throws {
            let activeEditor = activePage.textView
            let history = try require(activeEditor.undoManager, "switch fixture undo manager")
            try check(window.makeFirstResponder(activeEditor), "switch fixture text accepts keyboard focus")
            activeEditor.setSelectedRange(NSRange(location: (activeEditor.string as NSString).length, length: 0))
            activeEditor.breakUndoCoalescing()
            history.beginUndoGrouping()
            activeEditor.insertText(suffix, replacementRange: activeEditor.selectedRange())
            activeEditor.breakUndoCoalescing()
            history.endUndoGrouping()
            settle() // Editing is fixture setup, never part of the passive switch wait.
        }

        var didInjectSwitchStall = false
        for mode in ["sidebar hidden", "sidebar and carousel hidden", "full page"] {
            store.sheetID = firstSheet
            settle() // Mounting the separate sheet is fixture setup.
            try navigatePassively("\(mode) switch fixture initial panes") {
                presentation.fullPage = false
                presentation.sheetsVisible = true
                sidebarItem.isCollapsed = true
            }
            let expandedWidth = sidebarItem.viewController.view.convert(sidebarItem.viewController.view.bounds, to: split).width
            try navigatePassively("\(mode) switch fixture requested panes") {
                if mode == "sidebar and carousel hidden" { presentation.sheetsVisible = false }
                if mode == "full page" { presentation.fullPage = true }
            }
            let firstPage = try require(findPage(host.view), "first mounted switch page")
            let firstTextBeforeTyping = firstPage.textView.string
            try typeFixture(" a", in: firstPage)
            let firstHistory = try require(firstPage.textView.undoManager, "first sheet undo")
            let expectedFirstText = firstPage.textView.string
            if mode == "sidebar hidden" {
                func pressHistory(_ identifier: String) throws {
                    // Native text and history can already have changed while the
                    // published enablement is still travelling to the docked button.
                    let ready = observeCallbackCompletion(start: ProcessInfo.processInfo.systemUptime,
                        snapshot: { diagnosticControls.control(identifier) },
                        isReady: { control in
                            control?.isEnabled == true && control?.frame(in: host.view)?.isEmpty == false
                        }, observe: { _, _, _, _ in })
                    try check(ready.completed, "\(identifier) must mount and enable within five seconds; "
                              + "elapsed=\(ready.elapsed) enabled=\(String(describing: ready.snapshot?.isEnabled)) "
                              + "frame=\(String(describing: ready.snapshot?.frame(in: host.view))) "
                              + "canUndo=\(firstHistory.canUndo) canRedo=\(firstHistory.canRedo)")
                    try pressControl(identifier)
                }
                try pressHistory("page.history.undo")
                waitPassively(until: { store.library.node(id: firstSheet)?.body == firstTextBeforeTyping })
                try check(firstPage.textView.string == firstTextBeforeTyping && firstHistory.canRedo
                          && store.library.node(id: firstSheet)?.body == firstTextBeforeTyping
                          && store.library.node(id: secondSheet)?.body == "Switch fixture B",
                          "the actual toolbar Undo restores only its bound page's native text")
                try pressHistory("page.history.redo")
                waitPassively(until: { store.library.node(id: firstSheet)?.body == expectedFirstText })
                try check(firstPage.textView.string == expectedFirstText && firstHistory.canUndo
                          && store.library.node(id: firstSheet)?.body == expectedFirstText
                          && store.library.node(id: secondSheet)?.body == "Switch fixture B",
                          "the actual toolbar Redo synchronizes the same page and native undo manager")
            }
            let baselineProbes = probes(in: host.view)
            try check(baselineProbes.count == 1, "\(mode) starts with one navigation probe")
            let stableProbe = try require(baselineProbes.first, "stable navigation probe")
            let expectedFrames = try require(switchFrames(firstPage), "switch fixture geometry")
            let expectedSnapshot = switchSnapshot("\(mode) original baseline", page: firstPage, frames: expectedFrames)
            let expectedCollapsed = sidebarItem.isCollapsed
            let expectedPresentation = [presentation.fullPage, presentation.sheetsVisible,
                                        presentation.headingVisible, presentation.toolsVisible]

            func switchPassively(to target: UUID, text: String) throws -> UnifiedMacPageView {
                let carouselControl: WorkspaceDiagnosticControls.Control?
                if mode == "sidebar hidden" {
                    carouselControl = try requireControl("page-carousel-\(target.uuidString)")
                } else { carouselControl = nil }
                var collapseChanges: [String] = []
                let observations = [sidebarItem].enumerated().map { index, item in
                    item.observe(\.isCollapsed, options: [.new]) { item, _ in
                        MainActor.assumeIsolated {
                            collapseChanges.append("pane\(index)=\(item.isCollapsed)")
                        }
                    }
                }
                defer { observations.forEach { $0.invalidate() } }
                var stableIdentity = true, maximumFrameDrift: CGFloat = 0, samples = 0
                var maximumTagHeightDrift: CGFloat = 0
                var maximumTitleHeightDrift: CGFloat = 0
                var turns = 0, postTurnSamples = 0
                let start = ProcessInfo.processInfo.systemUptime
                let deadline = start + 5
                var previousSampleTime = start, maximumSampleGap: TimeInterval = 0
                var firstPostTurnSampleDelay: TimeInterval?
                var snapshotTrace = [expectedSnapshot]
                var capturedFirstDrift = false
                let injectStall = !didInjectSwitchStall
                var injectedStallDuration: TimeInterval = 0
                var injectedStallTurn: Int?
                func sample(afterTurn: Bool) {
                    let now = ProcessInfo.processInfo.systemUptime
                    let sampleGap = now - previousSampleTime
                    maximumSampleGap = max(maximumSampleGap, sampleGap)
                    previousSampleTime = now
                    let currentProbes = probes(in: host.view)
                    stableIdentity = stableIdentity && currentProbes.count == 1 && currentProbes.first === stableProbe
                    if let activePage = findPage(host.view), let frames = switchFrames(activePage) {
                        samples += 1
                        if afterTurn {
                            postTurnSamples += 1
                            if firstPostTurnSampleDelay == nil { firstPostTurnSampleDelay = now - start }
                        }
                        var frameDrift: CGFloat = 0
                        for (actual, expected) in zip(frames, expectedFrames) {
                            frameDrift = max(frameDrift, [abs(actual.minX - expected.minX),
                                abs(actual.minY - expected.minY), abs(actual.width - expected.width),
                                abs(actual.height - expected.height)].max() ?? 0)
                        }
                        maximumFrameDrift = max(maximumFrameDrift, frameDrift)
                        if expectedPresentation[2] && !expectedPresentation[0],
                           let activeDetail = navigation.splitViewItems.last?.viewController.view {
                            for field in headingNativeFields(in: activeDetail) where !field.isHiddenOrHasHiddenAncestor {
                                if field.placeholderString == "Add tags, separated by commas" {
                                    maximumTagHeightDrift = max(maximumTagHeightDrift, abs(field.frame.height - expectedTagHeight))
                                } else if field.placeholderString == "Page title" {
                                    maximumTitleHeightDrift = max(maximumTitleHeightDrift, abs(field.frame.height - expectedTitleHeight))
                                }
                            }
                        }
                        let phase = "\(mode) target=\(target) sample\(samples) postTurn=\(afterTurn) turn=\(turns) elapsed=\(now - start) gap=\(sampleGap) drift=\(frameDrift)"
                        if frameDrift > 0 && !capturedFirstDrift {
                            capturedFirstDrift = true
                            snapshotTrace.append("Sheet switch first observed drift [\(phase)]")
                        }
                        snapshotTrace.append(switchSnapshot(phase, page: activePage, frames: frames, includeFonts: frameDrift > 0))
                    } else {
                        snapshotTrace.append(switchSnapshot("\(mode) target=\(target) unavailable postTurn=\(afterTurn) turn=\(turns) elapsed=\(now - start) gap=\(sampleGap)", page: nil, frames: nil))
                    }
                }
                if let carouselControl {
                    try check(carouselControl.perform(), "visible page carousel executes the mounted target button's production action")
                } else {
                    // Hidden/full-page chrome still receives selection changes
                    // through commands and the store; retain that lifecycle case.
                    store.sheetID = target
                }
                sample(afterTurn: false)
                if injectStall {
                    didInjectSwitchStall = true
                    // Diagnostic-only slow run-loop source: reproduce a hosted
                    // stall that consumes the old 0.6-second sampling window.
                    // It does not lay out, redraw, focus or change any view.
                    RunLoop.main.perform {
                        MainActor.assumeIsolated {
                            injectedStallTurn = turns
                            let stallStart = ProcessInfo.processInfo.systemUptime
                            Thread.sleep(forTimeInterval: 0.65)
                            injectedStallDuration = ProcessInfo.processInfo.systemUptime - stallStart
                        }
                    }
                }
                while ProcessInfo.processInfo.systemUptime < deadline
                        && (ProcessInfo.processInfo.systemUptime - start < 0.6 || postTurnSamples < 12) {
                    let remaining = deadline - ProcessInfo.processInfo.systemUptime
                    RunLoop.main.run(until: Date(timeIntervalSinceNow: min(0.016, max(0, remaining))))
                    turns += 1
                    sample(afterTurn: true)
                }
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                // Emit after observing the complete original sampling window so
                // stdout backpressure cannot alter individual sampling turns.
                geometryHistory.append(contentsOf: snapshotTrace)
                snapshotTrace.forEach { print($0) }
                // No forced layout/display, focus changes, or page clicks above.
                // Later samples do not establish continuous geometry during a
                // stalled source; report the actual gaps without discarding any
                // observed drift or native collapse events.
                let sampleLog = "Sheet switch [\(mode)] target=\(target) samples=\(samples) postTurnSamples=\(postTurnSamples)"
                    + " turns=\(turns) elapsed=\(elapsed) firstPostTurnSampleDelay=\(firstPostTurnSampleDelay.map { String($0) } ?? "none")"
                    + " maximumSampleGap=\(maximumSampleGap) injectedStallDuration=\(injectedStallDuration)"
                    + " injectedStallTurn=\(injectedStallTurn.map { String($0) } ?? "none") probeStable=\(stableIdentity)"
                    + " frameDrift=\(maximumFrameDrift) tagHeightDrift=\(maximumTagHeightDrift) titleHeightDrift=\(maximumTitleHeightDrift) nativeCollapseChanges=\(collapseChanges)"
                geometryHistory.append(sampleLog)
                print(sampleLog)
                try check(postTurnSamples >= 12 && elapsed >= 0.6 && elapsed < 5,
                          "\(mode) sheet switch obtains enough passive geometry samples within its timeout")
                if injectStall {
                    try check(injectedStallTurn == 0 && injectedStallDuration >= 0.6 && maximumSampleGap >= 0.6,
                              "sheet switch sampling continues after an injected first-turn run-loop stall")
                }
                try check(stableIdentity, "\(mode) sheet switch retains one window-level navigation probe throughout")
                try check(collapseChanges.isEmpty && sidebarItem.isCollapsed == expectedCollapsed,
                          "\(mode) sheet switch never transiently reopens the native sidebar")
                try check([presentation.fullPage, presentation.sheetsVisible, presentation.headingVisible,
                           presentation.toolsVisible] == expectedPresentation,
                          "\(mode) sheet switch preserves independent chrome preferences")
                try check(samples > 1 && maximumFrameDrift <= 2,
                          "\(mode) sheet switch keeps detail, heading/tools region, and viewport steady in every sample")
                if expectedPresentation[2] && !expectedPresentation[0] {
                    try check(maximumTagHeightDrift < 0.5,
                              "\(mode) sheet switch keeps every observed tag allocation at the native caption height (drift=\(maximumTagHeightDrift))")
                    try check(maximumTitleHeightDrift < 0.5,
                              "\(mode) sheet switch keeps every observed title allocation at the native title height (drift=\(maximumTitleHeightDrift))")
                    try checkHeadingFieldAllocations("\(mode) switched heading")
                }
                let activePage = try require(findPage(host.view), "selected switch page")
                try check(activePage.textView.string == text && store.selectedSheet?.id == target
                          && store.selectedSheet?.body == text,
                          "\(mode) sheet switch displays and persists only the selected sheet's text")
                try check(activePage.activeTool == .text && activePage.textView.isEditable
                          && activePage.enclosingScrollView?.documentCursor === NSCursor.iBeam,
                          "\(mode) sheet switch preserves the selected text tool and cursor")
                return activePage
            }

            let secondText = try require(store.library.node(id: secondSheet)?.body, "second sheet text")
            let secondPage = try switchPassively(to: secondSheet, text: secondText)
            let secondHistory = try require(secondPage.textView.undoManager, "second sheet undo")
            try check(secondHistory !== firstHistory && !secondHistory.canUndo,
                      "\(mode) the second sheet does not inherit the first sheet's undo actions")
            if mode == "sidebar hidden" {
                let undoControl = try requireControl("page.history.undo")
                let redoControl = try requireControl("page.history.redo")
                try check(!undoControl.isEnabled && !redoControl.isEnabled,
                          "switching through the carousel disables history controls instead of inheriting the previous page's actions")
            }
            try typeFixture(" b", in: secondPage)
            secondHistory.undo()
            settle()
            try check(store.library.node(id: secondSheet)?.body == secondText
                      && store.library.node(id: firstSheet)?.body == expectedFirstText,
                      "\(mode) undo changes only the edited second sheet")
            let returnedPage = try switchPassively(to: firstSheet, text: expectedFirstText)
            try check(returnedPage.textView.undoManager !== secondHistory && returnedPage.textView.undoManager?.canUndo == false,
                      "\(mode) returning to the first sheet cannot undo a second-sheet edit")
            if mode == "sidebar hidden" {
                let undoControl = try requireControl("page.history.undo")
                try check(!undoControl.isEnabled, "the restored page's toolbar cannot undo another page's edit")
            }
            try navigatePassively("\(mode) restore panes after sheet switching") {
                presentation.fullPage = false
                presentation.sheetsVisible = true
            }
            let restoredWidth = sidebarItem.viewController.view.convert(sidebarItem.viewController.view.bounds, to: split).width
            try check(abs(restoredWidth - expandedWidth) < 5,
                      "\(mode) sheet changes preserve the retained sidebar width")
        }

        preferences.set("pen", forKey: "inkTool")
        settle() // Establish the pen input fixture before pane actions.
        try navigatePassively("establish pane motion fixture") {
            presentation.fullPage = false
            presentation.sheetsVisible = true
            presentation.headingVisible = true
            presentation.toolsVisible = true
            sidebarItem.isCollapsed = false
        }
        let motionPage = try require(findPage(host.view), "pane-motion page")
        let motionScroll = try require(motionPage.enclosingScrollView, "pane-motion viewport")
        let motionProbe = try require(probes(in: host.view).first, "pane-motion probe")
        let motionContent = store.selectedSheet?.pageContent
        let motionUndo = motionPage.textView.undoManager
        let motionCursor = motionPage.inkView.tipCursor()
        var missingMotionInterpolation: [String] = []

        func samplePaneMotion(_ label: String, actions: [(TimeInterval, () -> Void)],
                              sidebarHidden: Bool, sheetsVisible: Bool, fullPage: Bool,
                              monotonic: Bool = false, preservesSidebar: Bool = false) throws {
            let start = ProcessInfo.processInfo.systemUptime, deadline = start + 5
            var actionIndex = 0, samples = 0, stableIdentity = true, boundedViewport = true
            var presentationX: [CGFloat] = []
            var trace: [String] = [], collapseChanges: [String] = []
            var firstCompletedGeometryValid: Bool?
            var firstCompletedIntentValid: Bool?
            var originalWindowObservation: String?
            var previousSample = start
            var completed = false
            let observations = [sidebarItem].enumerated().map { index, item in
                item.observe(\.isCollapsed, options: [.new]) { item, _ in
                    MainActor.assumeIsolated {
                        collapseChanges.append("elapsed=\(ProcessInfo.processInfo.systemUptime - start) pane\(index)=\(item.isCollapsed)")
                    }
                }
            }
            defer { observations.forEach { $0.invalidate() } }
            func sample(afterTurn: Bool) {
                let now = ProcessInfo.processInfo.systemUptime
                samples += 1
                let currentProbes = probes(in: host.view)
                stableIdentity = stableIdentity && currentProbes.count == 1 && currentProbes.first === motionProbe
                    && findPage(host.view) === motionPage
                let viewport = motionScroll.convert(motionScroll.bounds, to: host.view)
                let splitRect = split.convert(split.bounds, to: host.view)
                boundedViewport = boundedViewport && viewport.minX.isFinite && viewport.maxX.isFinite
                    && viewport.width > 100 && viewport.minX >= splitRect.minX - 2
                    && viewport.maxX <= splitRect.maxX + 2
                // Model frames may immediately take their destination while
                // AppKit animates presentation layers. Never mistake that for
                // a visible jump or require display work in an offscreen fixture.
                if let layer = motionScroll.layer?.presentation(),
                   let rootLayer = host.view.layer?.presentation() {
                    presentationX.append(layer.convert(layer.bounds, to: rootLayer).minX)
                }
                let state = motionProbe.diagnosticsSnapshot()
                stableIdentity = stableIdentity && state.controllerID == ObjectIdentifier(navigation)
                let idle = state.isQuiescent(expectedFullPage: fullPage, expectedSheetsVisible: sheetsVisible)
                let entry = "Pane motion sample [\(label)] uptime=\(now) elapsed=\(now - start) gap=\(now - previousSample) postTurn=\(afterTurn) generation=\(state.generation) completedGeneration=\(String(describing: state.completedGeneration)) idle=\(idle) viewport=\(NSStringFromRect(viewport)) sidebarCollapsed=\(sidebarItem.isCollapsed) pageNavigationVisible=\(presentation.sheetsVisible)"
                previousSample = now
                trace.append(entry)
                if afterTurn && now - start >= 0.8 && originalWindowObservation == nil { originalWindowObservation = entry }
                completed = afterTurn && actionIndex == actions.count && idle
                if completed && firstCompletedGeometryValid == nil {
                    let detail = navigation.splitViewItems.last!.viewController.view.convert(
                        navigation.splitViewItems.last!.viewController.view.bounds, to: host.view)
                    let navigationRight = navigation.splitViewItems.dropLast().filter { !$0.isCollapsed }
                        .map { $0.viewController.view.convert($0.viewController.view.bounds, to: host.view).maxX }
                        .max() ?? splitRect.minX
                    firstCompletedGeometryValid = abs(viewport.minX - max(detail.minX, navigationRight)) < 2
                        && abs(viewport.maxX - detail.maxX) < 2
                    firstCompletedIntentValid = sidebarItem.isCollapsed == sidebarHidden
                        && presentation.sheetsVisible == sheetsVisible && presentation.fullPage == fullPage
                    trace.append("Pane motion first completed [\(label)] \(entry) geometryValid=\(firstCompletedGeometryValid!) intentValid=\(firstCompletedIntentValid!)")
                }
            }
            sample(afterTurn: false)
            repeat {
                let elapsed = ProcessInfo.processInfo.systemUptime - start
                while actionIndex < actions.count, elapsed >= actions[actionIndex].0 {
                    let deliveredAt = ProcessInfo.processInfo.systemUptime
                    actions[actionIndex].1()
                    trace.append("Pane motion action [\(label)] index=\(actionIndex) plannedOffset=\(actions[actionIndex].0) deliveredUptime=\(deliveredAt) actualElapsed=\(deliveredAt - start) completedTurns=\(max(0, samples - 1))")
                    actionIndex += 1
                }
                let remaining = deadline - ProcessInfo.processInfo.systemUptime
                RunLoop.main.run(until: Date(timeIntervalSinceNow: min(0.016, max(0, remaining))))
                sample(afterTurn: true)
            } while ProcessInfo.processInfo.systemUptime < deadline
                && (ProcessInfo.processInfo.systemUptime - start < 0.8 || !completed)
            let observationElapsed = ProcessInfo.processInfo.systemUptime - start
            geometryHistory.append(contentsOf: trace)
            let completionLog = "Pane motion completion [\(label)] elapsed=\(observationElapsed) completed=\(completed) original0.8=\(originalWindowObservation ?? "none") nativeCollapseChanges=\(collapseChanges) firstCompletedGeometryValid=\(String(describing: firstCompletedGeometryValid)) firstCompletedIntentValid=\(String(describing: firstCompletedIntentValid))"
            geometryHistory.append(completionLog)
            print(completionLog)
            let finalViewport = motionScroll.convert(motionScroll.bounds, to: host.view)
            let detailRect = navigation.splitViewItems.last!.viewController.view.convert(
                navigation.splitViewItems.last!.viewController.view.bounds, to: host.view)
            let splitRect = split.convert(split.bounds, to: host.view)
            let navigationRight = navigation.splitViewItems.dropLast().filter { !$0.isCollapsed }
                .map { $0.viewController.view.convert($0.viewController.view.bounds, to: host.view).maxX }
                .max() ?? splitRect.minX
            var backtrack: CGFloat = 0
            var intermediatePositions: Set<CGFloat> = []
            if monotonic, let first = presentationX.first, let last = presentationX.last, abs(last - first) > 5 {
                let direction: CGFloat = last > first ? 1 : -1
                for (previous, current) in zip(presentationX, presentationX.dropFirst()) {
                    backtrack = max(backtrack, -(current - previous) * direction)
                }
                let span = abs(last - first), lower = min(first, last), upper = max(first, last)
                intermediatePositions = Set(presentationX.filter {
                    $0 > lower + span * 0.1 && $0 < upper - span * 0.1
                }.map { ($0 * 10).rounded() / 10 })
            }
            let requiresInterpolation = monotonic && presentationX.count >= 3
                && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            geometryHistory.append("Pane motion [\(label)] nativeSamples=\(samples) presentationSamples=\(presentationX.count) presentationBacktrack=\(backtrack) intermediatePositions=\(intermediatePositions.count) finalViewport=\(NSStringFromRect(finalViewport)) positions=\(presentationX)")
            try check(actionIndex == actions.count && samples > 2 && stableIdentity && completed
                      && observationElapsed < 5,
                      "\(label) processes every requested action without replacing chrome or editor")
            try check(firstCompletedGeometryValid == true && boundedViewport && abs(finalViewport.minX - max(detailRect.minX, navigationRight)) < 2
                      && abs(finalViewport.maxX - detailRect.maxX) < 2,
                      "\(label) keeps sampled viewports bounded and settles without clipping or a blank gutter")
            try check(firstCompletedIntentValid == true && sidebarItem.isCollapsed == sidebarHidden
                      && presentation.sheetsVisible == sheetsVisible && presentation.fullPage == fullPage,
                      "\(label) honors the latest pane intent after interrupted animations finish")
            if preservesSidebar {
                try check(collapseChanges.isEmpty,
                          "\(label) never transiently collapses or reopens the native sidebar")
            }
            try check(backtrack <= 2.5, "\(label) has no backward bounce in available presentation-layer samples")
            if requiresInterpolation && intermediatePositions.count < 2 { missingMotionInterpolation.append(label) }
            try check(store.selectedSheet?.pageContent == motionContent && motionPage.textView.undoManager === motionUndo
                      && motionPage.activeTool == .pen && !motionPage.textView.isEditable
                      && motionScroll.documentCursor === motionCursor && motionPage.activePageCursor === motionCursor,
                      "\(label) retains page content, undo isolation, and the pen cursor")
        }

        try samplePaneMotion("animated full-page sidebar hide", actions: [(0, { presentation.fullPage = true })],
                             sidebarHidden: true, sheetsVisible: true, fullPage: true, monotonic: true)
        try samplePaneMotion("animated full-page sidebar restore", actions: [(0, { presentation.fullPage = false })],
                             sidebarHidden: false, sheetsVisible: true, fullPage: false, monotonic: true)
        try navigatePassively("hide sidebar before carousel-only motion checks") { sidebarItem.isCollapsed = true }
        try samplePaneMotion("bottom page navigation hide", actions: [(0, { presentation.toggleSheets() })],
                             sidebarHidden: true, sheetsVisible: false, fullPage: false, preservesSidebar: true)
        try samplePaneMotion("bottom page navigation show", actions: [(0, { presentation.toggleSheets() })],
                             sidebarHidden: true, sheetsVisible: true, fullPage: false, preservesSidebar: true)
        try samplePaneMotion("rapid bottom navigation reversal", actions: [
            (0, { presentation.toggleSheets() }), (0.06, { presentation.toggleSheets() }),
            (0.12, { presentation.toggleSheets() })],
            sidebarHidden: true, sheetsVisible: false, fullPage: false, preservesSidebar: true)
        try navigatePassively("establish rapid reversal fixture") {
            presentation.headingVisible = false
            presentation.toolsVisible = false
            sidebarItem.isCollapsed = false
        }
        try samplePaneMotion("rapid full-page reversal", actions: [
            (0, { presentation.fullPage.toggle() }), (0.06, { presentation.fullPage.toggle() }),
            (0.12, { presentation.fullPage.toggle() }), (0.18, { presentation.fullPage.toggle() })],
            sidebarHidden: false, sheetsVisible: false, fullPage: false)
        try check(!presentation.headingVisible && !presentation.toolsVisible,
                  "rapid full-page reversal preserves independently hidden heading and tools")

        // Finish an earlier full-page session with the sidebar visible. A
        // subsequent sheets animation must not reuse that session's snapshot
        // after the user independently hides the sidebar.
        try navigatePassively("establish earlier full page session") {
            presentation.sheetsVisible = true
            presentation.fullPage = true
        }
        try navigatePassively("complete earlier full page session") { presentation.fullPage = false }
        try navigatePassively("hide sidebar before mixed transitions") { sidebarItem.isCollapsed = true }
        try check(sidebarItem.isCollapsed && presentation.sheetsVisible && !presentation.fullPage,
                  "mixed-transition fixture starts with a newly hidden sidebar after an older full-page session")
        var mixedTransitionReopenedSidebar = false
        let mixedSidebarObservation = sidebarItem.observe(\.isCollapsed, options: [.new]) { item, _ in
            MainActor.assumeIsolated {
                if !item.isCollapsed { mixedTransitionReopenedSidebar = true }
            }
        }
        defer { mixedSidebarObservation.invalidate() }
        try samplePaneMotion("full page entered during a later carousel visibility change", actions: [
            (0, { presentation.toggleSheets() }),
            (0.06, { presentation.fullPage = true }),
            (0.38, { presentation.fullPage = false })],
            sidebarHidden: true, sheetsVisible: false, fullPage: false)
        mixedSidebarObservation.invalidate()
        try check(!mixedTransitionReopenedSidebar,
                  "entering and leaving full page during a carousel visibility change never reopens the independently hidden sidebar")

        try navigatePassively("establish full page before empty selection") {
            sidebarItem.isCollapsed = true
            presentation.fullPage = true
        }
        var emptySelectionCollapseChanges: [String] = []
        let emptySelectionObservers = [sidebarItem].enumerated().map { index, item in
            item.observe(\.isCollapsed, options: [.new]) { item, _ in
                MainActor.assumeIsolated { emptySelectionCollapseChanges.append("pane\(index)=\(item.isCollapsed)") }
            }
        }
        store.sheetID = nil
        let emptyDeadline = Date(timeIntervalSinceNow: 0.6)
        repeat { RunLoop.main.run(until: min(emptyDeadline, Date(timeIntervalSinceNow: 0.016))) } while Date() < emptyDeadline
        emptySelectionObservers.forEach { $0.invalidate() }
        geometryHistory.append("Empty selection hidden-pane transitions=\(emptySelectionCollapseChanges)")
        try check(store.selectedSheet == nil && !presentation.fullPage && !presentation.sheetsVisible
                  && sidebarItem.isCollapsed && emptySelectionCollapseChanges.isEmpty,
                  "nil selection exits full page without transiently reopening the independently hidden sidebar")
        try check(probes(in: host.view).count == 1 && probes(in: host.view).first === motionProbe
                  && !presentation.headingVisible && !presentation.toolsVisible,
                  "nil selection preserves the navigation owner and independent header/tool preferences")

        // Detachment can happen while AppKit is still animating. Use a fresh
        // native split controller so this lifecycle check has no notebook data.
        struct NativePaneSnapshot: Equatable {
            let collapsed: Bool, canCollapse: Bool, collapseFromResize: Bool, springLoaded: Bool
            let collapseBehavior: NSSplitViewItem.CollapseBehavior
            let minimum: CGFloat, maximum: CGFloat, preferred: CGFloat, automaticMaximum: CGFloat
            let adjustsSafeArea: Bool?
            init(_ item: NSSplitViewItem) {
                collapsed = item.isCollapsed
                canCollapse = item.canCollapse
                collapseFromResize = item.canCollapseFromWindowResize
                springLoaded = item.isSpringLoaded
                collapseBehavior = item.collapseBehavior
                minimum = item.minimumThickness
                maximum = item.maximumThickness
                preferred = item.preferredThicknessFraction
                automaticMaximum = item.automaticMaximumThickness
                if #available(macOS 26.0, *) { adjustsSafeArea = item.automaticallyAdjustsSafeAreaInsets }
                else { adjustsSafeArea = nil }
            }
            func differences(from expected: NativePaneSnapshot) -> String {
                var differences: [String] = []
                func compare<T: Equatable>(_ name: String, _ old: T, _ actual: T) {
                    if old != actual { differences.append("\(name): expected=\(old), actual=\(actual)") }
                }
                compare("collapsed", expected.collapsed, collapsed)
                compare("canCollapse", expected.canCollapse, canCollapse)
                compare("collapseFromResize", expected.collapseFromResize, collapseFromResize)
                compare("springLoaded", expected.springLoaded, springLoaded)
                compare("collapseBehavior", expected.collapseBehavior, collapseBehavior)
                compare("minimum", expected.minimum, minimum)
                compare("maximum", expected.maximum, maximum)
                compare("preferred", expected.preferred, preferred)
                compare("automaticMaximum", expected.automaticMaximum, automaticMaximum)
                compare("adjustsSafeArea", expected.adjustsSafeArea, adjustsSafeArea)
                return differences.isEmpty ? "none" : differences.joined(separator: "; ")
            }
        }
        let detachedNavigation = NSSplitViewController()
        detachedNavigation.splitView.isVertical = true
        let detachedControllers = (0..<2).map { index -> NSViewController in
            let controller = NSViewController()
            controller.view = NSView(frame: NSRect(x: 0, y: 0, width: index == 1 ? 780 : 220, height: 600))
            controller.view.wantsLayer = true
            return controller
        }
        let detachedItems = [NSSplitViewItem(sidebarWithViewController: detachedControllers[0]),
                             NSSplitViewItem(viewController: detachedControllers[1])]
        detachedItems[0].minimumThickness = 140
        detachedItems[0].maximumThickness = 280
        detachedItems[1].minimumThickness = 300
        detachedItems.forEach { detachedNavigation.addSplitViewItem($0) }
        let detachedWindow = NSWindow(contentRect: NSRect(x: -8000, y: -6000, width: 1000, height: 600),
                                      styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        detachedWindow.isReleasedWhenClosed = false
        detachedWindow.contentViewController = detachedNavigation
        detachedWindow.orderFront(nil)
        detachedWindow.setFrame(NSRect(x: -8000, y: -6000, width: 1000, height: 600), display: false)
        defer { detachedWindow.orderOut(nil); detachedWindow.close() }
        detachedNavigation.view.layoutSubtreeIfNeeded() // Fixture setup only.
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        let originalPaneStates = detachedItems.map(NativePaneSnapshot.init)
        let originalPaneAnimations = detachedItems.map(\.animations)
        let originalPaneFrames = detachedItems.map {
            $0.viewController.view.convert($0.viewController.view.bounds, to: detachedNavigation.splitView)
        }
        let detachedProbe = WorkspaceNavigationProbe(frame: detachedControllers[1].view.bounds)
        var detachedCallbacks = 0
        detachedProbe.onLeadingInsetChange = { _ in detachedCallbacks += 1 }
        detachedControllers[1].view.addSubview(detachedProbe)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        try check(detachedProbe.diagnosticsSnapshot().controllerID == ObjectIdentifier(detachedNavigation)
                  && detachedProbe.diagnosticsSnapshot().savedControllerID == ObjectIdentifier(detachedNavigation),
                  "two-column detachment fixture mounts the real navigation owner before its transition")
        detachedProbe.fullPage = true
        detachedProbe.scheduleSynchronization()
        // Queue detachment on the same main turn, after synchronization but
        // before AppKit's deferred animation transaction has necessarily begun.
        // A timer-based delay can let it start first and hide this teardown race.
        var detachedDuringTransition = false
        var collapseStarted = false
        DispatchQueue.main.async {
            collapseStarted = detachedItems.dropLast().allSatisfy(\.isCollapsed)
            detachedProbe.dismantle()
            detachedProbe.removeFromSuperview()
            detachedDuringTransition = true
        }
        let collapseStartDeadline = Date(timeIntervalSinceNow: 0.3)
        repeat {
            RunLoop.main.run(until: min(collapseStartDeadline, Date(timeIntervalSinceNow: 0.008)))
        } while !detachedDuringTransition && Date() < collapseStartDeadline
        try check(detachedDuringTransition && collapseStarted,
                  "detachment fixture removes the probe on the same turn as native full-page collapse")
        let callbacksAtDetachment = detachedCallbacks
        let immediatePaneStates = detachedItems.map(NativePaneSnapshot.init)
        var firstDivergentPaneStates: [NativePaneSnapshot]? = immediatePaneStates == originalPaneStates ? nil : immediatePaneStates
        var restoredThroughout = immediatePaneStates == originalPaneStates
        let detachedDeadline = Date(timeIntervalSinceNow: 0.6)
        repeat {
            RunLoop.main.run(until: min(detachedDeadline, Date(timeIntervalSinceNow: 0.016)))
            let current = detachedItems.map(NativePaneSnapshot.init)
            if current != originalPaneStates && firstDivergentPaneStates == nil { firstDivergentPaneStates = current }
            restoredThroughout = restoredThroughout && current == originalPaneStates
        } while Date() < detachedDeadline
        let finalPaneFrames = detachedItems.map {
            $0.viewController.view.convert($0.viewController.view.bounds, to: detachedNavigation.splitView)
        }
        let maximumDetachedFrameDrift = zip(originalPaneFrames, finalPaneFrames).map { original, final in
            max(abs(original.minX - final.minX), abs(original.width - final.width))
        }.max() ?? 0
        geometryHistory.append("Detached probe restored=\(restoredThroughout) lateCallbacks=\(detachedCallbacks - callbacksAtDetachment) frameDrift=\(maximumDetachedFrameDrift) reduceMotion=\(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)")
        let finalPaneStates = detachedItems.map(NativePaneSnapshot.init)
        for index in detachedItems.indices {
            geometryHistory.append("Detached pane\(index) immediate=[\(immediatePaneStates[index].differences(from: originalPaneStates[index]))] firstDivergence=[\(firstDivergentPaneStates?[index].differences(from: originalPaneStates[index]) ?? "none")] final=[\(finalPaneStates[index].differences(from: originalPaneStates[index]))] originalFrame=\(NSStringFromRect(originalPaneFrames[index])) finalFrame=\(NSStringFromRect(finalPaneFrames[index]))")
        }
        // Report both transition and detachment observations in the same run,
        // even when interpolation fails before the detached fixture executes.
        try check(missingMotionInterpolation.isEmpty,
                  "simple pane toggles render intermediate positions instead of jumping: \(missingMotionInterpolation)")
        try check(restoredThroughout,
                  "detaching during collapse restores and retains every original native pane policy and state")
        try check(detachedCallbacks == callbacksAtDetachment,
                  "a detached navigation probe publishes no delayed geometry or visibility callbacks")
        try check(zip(detachedItems, originalPaneAnimations).allSatisfy { item, animations in
            NSDictionary(dictionary: item.animations).isEqual(to: animations)
        }, "detachment restores each native item's original animation policy for future navigation owners")
        try check(maximumDetachedFrameDrift <= 2 && finalPaneFrames.allSatisfy { $0.width >= 100 },
                  "the old collapse animation cannot hide or resize restored columns after probe detachment")

        // A new SwiftUI owner may attach before the old AppKit transaction has
        // completed. Its latest intent must not become a stale native callback.
        for successorFullPage in [false, true] {
            let outgoing = WorkspaceNavigationProbe(frame: detachedControllers[1].view.bounds)
            detachedControllers[1].view.addSubview(outgoing)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            let successor = WorkspaceNavigationProbe(frame: detachedControllers[1].view.bounds)
            successor.fullPage = successorFullPage
            successor.sheetsVisible = true
            outgoing.fullPage = true
            outgoing.scheduleSynchronization()
            var replaced = false
            DispatchQueue.main.async {
                if successorFullPage {
                    // Exercise SwiftUI's possible attach-before-dismantle order.
                    // Give the successor a main turn to attempt ownership first.
                    detachedControllers[1].view.addSubview(successor)
                    DispatchQueue.main.async {
                        outgoing.dismantle()
                        outgoing.removeFromSuperview()
                        replaced = true
                    }
                } else {
                    outgoing.dismantle()
                    outgoing.removeFromSuperview()
                    detachedControllers[1].view.addSubview(successor)
                    replaced = true
                }
            }
            let replacementDeadline = Date(timeIntervalSinceNow: 0.8)
            repeat {
                RunLoop.main.run(until: min(replacementDeadline, Date(timeIntervalSinceNow: 0.016)))
            } while Date() < replacementDeadline
            geometryHistory.append("Replacement probe fullPage=\(successorFullPage) collapsed=\(detachedItems.map(\.isCollapsed)) pageNavigationVisible=\(successor.sheetsVisible) state={\(successor.diagnosticsState())}")
            try check(replaced && successor.fullPage == successorFullPage && successor.sheetsVisible
                      && detachedItems.dropLast().allSatisfy { $0.isCollapsed == successorFullPage },
                      "the replacement two-column owner keeps its sidebar and carousel intent after outgoing animations")
            successor.dismantle()
            successor.removeFromSuperview()
            let successorDetachDeadline = Date(timeIntervalSinceNow: 0.4)
            repeat {
                RunLoop.main.run(until: min(successorDetachDeadline, Date(timeIntervalSinceNow: 0.016)))
            } while Date() < successorDetachDeadline
            try check(detachedItems.map(NativePaneSnapshot.init) == originalPaneStates,
                      "detaching a replacement owner restores the original native pane policies and state")
        }
        return "\(checks) workspace integration checks passed (two-column sidebar/detail, bottom page carousel, photographic resources, light/dark scenery, independent heading/navigation, passive sidebar geometry, narrow-window and floating restores, full-page ownership, toolbar restoration, native editor identity, typing undo/redo, caret, zoom, pen cursor, Trash, and empty selection)."
    }

}
#endif
