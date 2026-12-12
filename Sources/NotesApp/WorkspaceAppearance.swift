import SwiftUI
import NotesCore
#if os(macOS)
import AppKit
import QuartzCore
#else
import UIKit
#endif

extension View {
    func floatingWorkspaceGlass<S: Shape, Fallback: View>(in shape: S, tint: Color,
                                                         @ViewBuilder fallback: () -> Fallback) -> some View {
        background { WorkspaceGlassSurface(shape: shape, solid: tint, fallback: fallback()) }
    }
}

private struct WorkspaceGlassSurface<S: Shape, Fallback: View>: View {
    let shape: S
    let solid: Color
    let fallback: Fallback
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    #if os(macOS)
    @Environment(\.workspaceDiagnosticControls) private var diagnostics
    #endif

    private var usesSolidSurface: Bool {
        #if os(macOS)
        if diagnostics?.rendersOpaqueWorkspaceChrome == true { return true }
        #endif
        return reduceTransparency || contrast == .increased
    }

    @ViewBuilder private var surface: some View {
        if usesSolidSurface {
            shape.fill(solid).overlay { shape.stroke(.primary.opacity(0.35), lineWidth: 1) }
        } else {
            #if os(macOS) && compiler(>=6.2)
            if #available(macOS 26.0, *) {
                // Regular glass follows the system appearance and Glass style.
                Color.clear.glassEffect(.regular, in: shape)
            } else {
                fallback
            }
            #else
            fallback
            #endif
        }
    }

    var body: some View { surface.allowsHitTesting(false).accessibilityHidden(true) }
}

/// Window-local presentation state. Hiding chrome never replaces the page editor.
@MainActor
final class EditorPresentation: ObservableObject {
    let floatsWorkbookPanes: Bool
    @Published var floatingLeadingClearance: CGFloat = 0
    @Published var floatingTopClearance: CGFloat = 0
    @Published var floatingBottomClearance: CGFloat = 0
    @Published var floatingAttachmentClearance: CGFloat = 0

    init(floatsWorkbookPanes: Bool = false) {
        self.floatsWorkbookPanes = floatsWorkbookPanes
    }

    @Published var fullPage = false
    @Published var nativeFullScreen = false
    var isFullScreenWorkspace: Bool { fullPage || nativeFullScreen }
    #if os(macOS)
    fileprivate weak var fullScreenObserver: FullScreenWindowObserver.Observer?
    var pageScrollerClearance: CGFloat { currentZoom?.scrollerClearance ?? 0 }
    #endif
    @Published var toolsVisible = true
    // Visibility is window-local; the bottom bar's hover/pin preference is shared.
    @Published var sheetsVisible = true
    @Published var headingVisible = true
    private var currentZoom: PageZoomSession?

    func zoomSession(for pageID: UUID, in store: NotesStore) -> PageZoomSession {
        if let currentZoom, currentZoom.pageID == pageID { return currentZoom }
        let session = store.makeZoomSession(for: pageID)
        currentZoom = session
        #if os(macOS)
        session.onScrollerClearanceChange = { [weak self, weak session] in
            guard let self, let session, self.currentZoom === session else { return }
            self.objectWillChange.send()
        }
        #endif
        return session
    }

    func closePageZoom() { currentZoom = nil }

    func exitFullScreenWorkspace() {
        if fullPage { fullPage = false }
        #if os(macOS)
        // A delayed notification must never turn an exit action into an entry.
        if let window = fullScreenObserver?.window, window.styleMask.contains(.fullScreen) {
            window.toggleFullScreen(nil)
        }
        #endif
    }

    func toggleSheets() {
        sheetsVisible.toggle()
    }

    func toggleHeading() {
        if fullPage { fullPage = false; headingVisible = true }
        else { headingVisible.toggle() }
    }
}

enum PageNavigationMode: String, CaseIterable {
    case hover, pinned

    var title: String {
        switch self {
        case .hover: return "Show on hover"
        case .pinned: return "Pin to bottom"
        }
    }
}

struct PageNavigationModeMenu: View {
    @AppStorage("pageNavigationMode") private var mode = PageNavigationMode.hover
    let showPageNavigation: () -> Void

    var body: some View {
        Menu {
            ForEach(PageNavigationMode.allCases, id: \.self) { choice in
                // Selecting the checked choice also restores an explicitly hidden bar.
                Toggle(choice.title, isOn: Binding(get: { mode == choice }, set: { _ in
                    mode = choice
                    showPageNavigation()
                }))
                .accessibilityValue(mode == choice ? "Selected" : "Not selected")
            }
        } label: { Label("Page navigation", systemImage: "ellipsis.rectangle") }
        .accessibilityValue(mode.title)
    }
}

enum FullScreenToolbarMode: String, CaseIterable {
    case docked, floating, hover

    var title: String {
        switch self {
        case .docked: return "Docked"
        case .floating: return "Floating · always visible"
        case .hover: return "Floating · show on hover"
        }
    }
}

struct FullScreenToolbarModeMenu: View {
    @Environment(\.customizeFloatingToolbar) private var customize
    @AppStorage("fullScreenToolbarMode") private var mode = FullScreenToolbarMode.docked
    var onSelection: () -> Void = {}

    var body: some View {
        Menu {
            ForEach(FullScreenToolbarMode.allCases, id: \.self) { choice in
                CheckedMenuButton(title: choice.title, isSelected: mode == choice) {
                    mode = choice
                    onSelection()
                }
            }
            Divider()
            Button("Customize floating toolbar…", action: customize)
        } label: { Label("Full-screen toolbar", systemImage: "circle.grid.3x3.circle") }
        .help("Choose a toolbar for Full Page or full screen")
        .accessibilityValue(mode.title)
    }
}

private struct FloatingPresentationKey: FocusedValueKey {
    typealias Value = EditorPresentation
}

extension FocusedValues {
    var floatingPagePresentation: EditorPresentation? {
        get { self[FloatingPresentationKey.self] }
        set { self[FloatingPresentationKey.self] = newValue }
    }
}

/// Keep the existing workspace shortcuts available while their docked buttons
/// are unmounted, including when the floating wheel is closed.
struct FloatingPageCommands: Commands {
    @FocusedValue(\.floatingPagePresentation) private var presentation
    var body: some Commands {
        CommandGroup(after: .toolbar) {
            if let presentation {
                Button("Toggle Page Navigation", action: presentation.toggleSheets)
                    .keyboardShortcut("2", modifiers: [.command, .shift])
                Button("Toggle Page Heading", action: presentation.toggleHeading)
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                Button("Toggle Full Page") { presentation.fullPage.toggle() }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                Button("Hide Drawing Toolbar") { presentation.toolsVisible = false }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
            }
        }
    }
}

#if os(macOS)
/// Observe only the notebook's own window. Moving a window into a native
/// fullscreen Space is independent of the app's Full Page setting.
struct FullScreenWindowObserver: NSViewRepresentable {
    let presentation: EditorPresentation

    func makeNSView(context: Context) -> Observer {
        let view = Observer()
        view.presentation = presentation
        view.setAccessibilityElement(false)
        return view
    }
    func updateNSView(_ view: Observer, context: Context) {}

    final class Observer: NSView {
        weak var presentation: EditorPresentation?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self, name: NSWindow.didEnterFullScreenNotification, object: nil)
            center.removeObserver(self, name: NSWindow.didExitFullScreenNotification, object: nil)
            guard let window else {
                if presentation?.fullScreenObserver === self { presentation?.fullScreenObserver = nil }
                return
            }
            presentation?.fullScreenObserver = self
            center.addObserver(self, selector: #selector(fullScreenChanged(_:)), name: NSWindow.didEnterFullScreenNotification, object: window)
            center.addObserver(self, selector: #selector(fullScreenChanged(_:)), name: NSWindow.didExitFullScreenNotification, object: window)
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                setFullScreen(window.styleMask.contains(.fullScreen))
            }
        }

        @objc private func fullScreenChanged(_ note: Notification) {
            guard let source = note.object as? NSWindow, source === window else { return }
            setFullScreen(note.name == NSWindow.didEnterFullScreenNotification)
        }

        private func setFullScreen(_ value: Bool) {
            guard let presentation, presentation.fullScreenObserver === self else { return }
            if presentation.nativeFullScreen != value { presentation.nativeFullScreen = value }
        }
    }
}

/// Full page collapses the existing notebook sidebar without replacing the
/// detail controller, reparenting the editor, or taking over the split delegate.
struct WorkspaceNavigationChrome: NSViewRepresentable {
    var fullPage: Bool
    var sheetsVisible: Bool
    var onLeadingInsetChange: (CGFloat) -> Void

    func makeNSView(context: Context) -> WorkspaceNavigationProbe {
        let view = WorkspaceNavigationProbe()
        view.setAccessibilityElement(false)
        view.fullPage = fullPage
        view.sheetsVisible = sheetsVisible
        view.onLeadingInsetChange = onLeadingInsetChange
        return view
    }

    func updateNSView(_ view: WorkspaceNavigationProbe, context: Context) {
        view.fullPage = fullPage
        view.sheetsVisible = sheetsVisible
        view.onLeadingInsetChange = onLeadingInsetChange
        view.scheduleSynchronization()
    }

    static func dismantleNSView(_ view: WorkspaceNavigationProbe, coordinator: ()) {
        view.dismantle()
    }
}

@MainActor
final class WorkspaceNavigationProbe: NSView {
    var fullPage = false
    var sheetsVisible = true
    var onLeadingInsetChange: ((CGFloat) -> Void)?
    private var leadingInset: CGFloat?
    private var applying = false
    private var transitionInProgress = false
    private var transitionGeneration = 0
    private var wasFullPage = false
    private var previousCollapsed: [Bool] = []
    private var sidebarObservations: [NSKeyValueObservation] = []
    private var splitResizeObserver: NSObjectProtocol?
    private var geometryScheduled = false
    private var scheduled = false
    private var dismantled = false
    private weak var savedController: NSSplitViewController?
    private var savedItems: [ItemState] = []
    private var savedDetail: ItemState?
    private var restoration: NavigationRestoration?
    private static let restorationOwners = NSMapTable<NSSplitViewController, NavigationRestoration>.weakToStrongObjects()
    private static var diagnosticCaptureDepth = 0
    private static var diagnosticEvents: [String] = []
    private static let maximumDiagnosticEvents = 512
    private var diagnosticLastTransitionEntry = "none"
    private var diagnosticLastTransitionTargets: [String] = []
    private var diagnosticLastCompletion = "none"
    private var diagnosticCompletedGeneration: Int?

    /// The native fixture enables capture explicitly. Production navigation does
    /// not allocate trace messages, track publication IDs, or emit logs.
    static func beginDiagnosticCapture() {
        if diagnosticCaptureDepth == 0 { diagnosticEvents = [] }
        diagnosticCaptureDepth += 1
    }

    static func endDiagnosticCapture() {
        diagnosticCaptureDepth = max(0, diagnosticCaptureDepth - 1)
        if diagnosticCaptureDepth == 0 { diagnosticEvents = [] }
    }

    private static func recordDiagnosticEvent(_ message: @autoclosure () -> String) {
        guard diagnosticCaptureDepth > 0 else { return }
        if diagnosticEvents.count == maximumDiagnosticEvents { diagnosticEvents.removeFirst() }
        diagnosticEvents.append("Navigation event uptime=\(ProcessInfo.processInfo.systemUptime) \(message())")
    }

    static func diagnosticsEventTrace() -> [String] { diagnosticEvents }

    static func diagnosticsRestorationOwners() -> [String] {
        restorationOwners.keyEnumerator().allObjects.compactMap { key in
            guard let controller = key as? NSSplitViewController,
                  let owner = restorationOwners.object(forKey: controller) else { return nil }
            return "Retained restoration controller=\(ObjectIdentifier(controller)) \(owner.diagnosticsState())"
        }
    }

    struct RestorationDiagnosticSnapshot: Equatable {
        let ownerID: ObjectIdentifier
        let controllerID: ObjectIdentifier?
        let pending: Int
        let ownsController: Bool
        let detached: Bool
        let restoring: Bool
        let hasAfterRestoration: Bool
    }

    struct DiagnosticSnapshot: Equatable {
        let uptime: TimeInterval
        let probeID: ObjectIdentifier
        let controllerID: ObjectIdentifier?
        let savedControllerID: ObjectIdentifier?
        let generation: Int
        let completedGeneration: Int?
        let fullPage: Bool
        let sheetsVisible: Bool
        let wasFullPage: Bool
        let applying: Bool
        let scheduled: Bool
        let geometryScheduled: Bool
        let transitionInProgress: Bool
        let dismantled: Bool
        let attached: Bool
        let owner: RestorationDiagnosticSnapshot?
        let waitingOwner: RestorationDiagnosticSnapshot?

        /// Readiness reflects accepted intent and completed/coalesced work.
        /// Geometry is deliberately left to the fixture's unchanged assertions.
        func isQuiescent(expectedFullPage: Bool, expectedSheetsVisible: Bool) -> Bool {
            guard attached, !dismantled, let controllerID,
                  savedControllerID == controllerID,
                  fullPage == expectedFullPage, wasFullPage == expectedFullPage,
                  sheetsVisible == expectedSheetsVisible,
                  !applying, !scheduled, !geometryScheduled, !transitionInProgress,
                  let owner, owner.controllerID == controllerID, owner.ownsController,
                  owner.pending == 0, !owner.detached, !owner.restoring,
                  !owner.hasAfterRestoration, waitingOwner == nil else { return false }
            return true
        }
    }

    /// This snapshot never schedules work, forces layout, or publishes state.
    /// Inspect the actual enclosing controller too: a replacement probe may be
    /// waiting for its predecessor before it has saved any controller of its own.
    func diagnosticsSnapshot() -> DiagnosticSnapshot {
        let controller = enclosingNavigationController()
        let currentOwner = controller.flatMap { Self.restorationOwners.object(forKey: $0) }
        return DiagnosticSnapshot(
            uptime: ProcessInfo.processInfo.systemUptime,
            probeID: ObjectIdentifier(self),
            controllerID: controller.map(ObjectIdentifier.init),
            savedControllerID: savedController.map(ObjectIdentifier.init),
            generation: transitionGeneration,
            completedGeneration: diagnosticCompletedGeneration,
            fullPage: fullPage, sheetsVisible: sheetsVisible, wasFullPage: wasFullPage,
            applying: applying, scheduled: scheduled, geometryScheduled: geometryScheduled,
            transitionInProgress: transitionInProgress,
            dismantled: dismantled, attached: window != nil && superview != nil,
            owner: restoration?.diagnosticsSnapshot(),
            waitingOwner: currentOwner !== restoration ? currentOwner?.diagnosticsSnapshot() : nil)
    }

    /// Read-only failure diagnostics. Never synchronizes, lays out, or publishes
    /// presentation changes; normal workspace operation does not call this.
    func diagnosticsState() -> String {
        "fullPage=\(fullPage) sheetsVisible=\(sheetsVisible) wasFullPage=\(wasFullPage) previousCollapsed=\(previousCollapsed)"
            + " applying=\(applying) transitionInProgress=\(transitionInProgress) transitionGeneration=\(transitionGeneration) scheduled=\(scheduled) geometryScheduled=\(geometryScheduled) dismantled=\(dismantled)"
            + " leadingInset=\(String(describing: leadingInset))"
            + " savedCollapsed=\(savedItems.map(\.collapsed)) savedController=\(savedController.map { String(describing: ObjectIdentifier($0)) } ?? "nil") restoration={\(restoration?.diagnosticsState() ?? "nil")}"
            + " lastTransitionEntry={\(diagnosticLastTransitionEntry)} lastTransitionTargets=\(diagnosticLastTransitionTargets) lastCompletion={\(diagnosticLastCompletion)}"
    }

    private struct ItemState {
        let item: NSSplitViewItem
        let collapsed: Bool
        let canCollapse: Bool
        let collapseFromResize: Bool
        let collapseBehavior: NSSplitViewItem.CollapseBehavior
        let springLoaded: Bool
        let minimumThickness: CGFloat
        let maximumThickness: CGFloat
        let preferredThicknessFraction: CGFloat
        let automaticMaximumThickness: CGFloat
        let adjustsSafeArea: Bool?

        init(_ item: NSSplitViewItem) {
            self.item = item
            collapsed = item.isCollapsed
            canCollapse = item.canCollapse
            collapseFromResize = item.canCollapseFromWindowResize
            collapseBehavior = item.collapseBehavior
            springLoaded = item.isSpringLoaded
            minimumThickness = item.minimumThickness
            maximumThickness = item.maximumThickness
            preferredThicknessFraction = item.preferredThicknessFraction
            automaticMaximumThickness = item.automaticMaximumThickness
            if #available(macOS 26.0, *) { adjustsSafeArea = item.automaticallyAdjustsSafeAreaInsets }
            else { adjustsSafeArea = nil }
        }

        func restorePolicy() {
            item.minimumThickness = minimumThickness
            item.maximumThickness = maximumThickness
            item.preferredThicknessFraction = preferredThicknessFraction
            item.automaticMaximumThickness = automaticMaximumThickness
            item.canCollapse = canCollapse
            // Assign after canCollapse, whose sidebar setter also changes this.
            item.canCollapseFromWindowResize = collapseFromResize
            item.isSpringLoaded = springLoaded
            item.collapseBehavior = collapseBehavior
            if #available(macOS 26.0, *), let adjustsSafeArea {
                item.automaticallyAdjustsSafeAreaInsets = adjustsSafeArea
            }
        }

        func restore() {
            // A zero-duration replacement alone cannot stop a collapse whose
            // AppKit transaction has been queued but has not started yet. Block
            // the default collapse animation while restoring, then give the
            // original animation policy back to the next navigation owner.
            let originalAnimations = item.animations
            item.animations["collapsed"] = NSNull()
            defer { item.animations = originalAnimations }
            restorePolicy()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                item.animator().isCollapsed = collapsed
            }
        }
    }

    /// AppKit may start a queued collapse after the probe has been removed.
    /// Keep native restoration alive until its outstanding transactions finish,
    /// independently of the SwiftUI view, without publishing presentation state.
    @MainActor
    private final class NavigationRestoration {
        private weak var controller: NSSplitViewController?
        private let items: [ItemState]
        private let detail: ItemState?
        private var pending = 0
        private var detached = false
        private var restoring = false
        private var observations: [NSKeyValueObservation] = []
        private var afterRestoration: (() -> Void)?

        init(controller: NSSplitViewController, items: [ItemState], detail: ItemState?) {
            self.controller = controller
            self.items = items
            self.detail = detail
            WorkspaceNavigationProbe.restorationOwners.object(forKey: controller)?.relinquish()
            WorkspaceNavigationProbe.restorationOwners.setObject(self, forKey: controller)
        }

        private var ownsController: Bool {
            guard let controller else { return false }
            return WorkspaceNavigationProbe.restorationOwners.object(forKey: controller) === self
        }

        func diagnosticsState() -> String {
            "id=\(ObjectIdentifier(self)) controller=\(controller.map { String(describing: ObjectIdentifier($0)) } ?? "nil")"
                + " pending=\(pending) detached=\(detached) restoring=\(restoring) ownsController=\(ownsController) observers=\(observations.count) hasAfterRestoration=\(afterRestoration != nil)"
                + " itemIDs=\(items.map { String(describing: ObjectIdentifier($0.item)) }) savedCollapsed=\(items.map(\.collapsed)) currentCollapsed=\(items.map { $0.item.isCollapsed })"
        }

        func diagnosticsSnapshot() -> RestorationDiagnosticSnapshot {
            RestorationDiagnosticSnapshot(ownerID: ObjectIdentifier(self),
                                          controllerID: controller.map(ObjectIdentifier.init),
                                          pending: pending, ownsController: ownsController,
                                          detached: detached, restoring: restoring,
                                          hasAfterRestoration: afterRestoration != nil)
        }

        func beginTransition() {
            pending += 1
            WorkspaceNavigationProbe.recordDiagnosticEvent("restoration begin \(diagnosticsState())")
        }

        func waitForRestoration(_ continuation: @escaping () -> Void) -> Bool {
            guard ownsController else { return false }
            // One controller has one current probe. Keep only its latest
            // request; the continuation weakly owns the replacement view.
            // SwiftUI may attach the replacement before dismantling this owner.
            afterRestoration = continuation
            WorkspaceNavigationProbe.recordDiagnosticEvent("restoration wait \(diagnosticsState())")
            return true
        }

        func completeTransition() {
            pending = max(0, pending - 1)
            WorkspaceNavigationProbe.recordDiagnosticEvent("restoration complete \(diagnosticsState())")
            guard detached, ownsController else { return }
            restore()
            if pending == 0 {
                controller?.splitView.layoutSubtreeIfNeeded()
                finishRestoration()
            }
        }

        func detach() {
            detached = true
            WorkspaceNavigationProbe.recordDiagnosticEvent("restoration detach \(diagnosticsState())")
            if pending > 0 {
                observations = items.map { state in
                    state.item.observe(\.isCollapsed, options: [.new]) { [weak self] item, _ in
                        MainActor.assumeIsolated {
                            guard let self, !self.restoring, self.ownsController,
                                  item.isCollapsed != state.collapsed else { return }
                            self.restore()
                        }
                    }
                }
            }
            restore()
            if pending == 0 { finishRestoration() }
        }

        private func finishRestoration() {
            WorkspaceNavigationProbe.recordDiagnosticEvent("restoration finish \(diagnosticsState())")
            relinquish()
            let continuation = afterRestoration
            afterRestoration = nil
            continuation?()
        }

        private func restore() {
            guard ownsController, !restoring else { return }
            restoring = true
            defer { restoring = false }
            detail?.restorePolicy()
            for state in items { state.restore() }
        }

        private func relinquish() {
            WorkspaceNavigationProbe.recordDiagnosticEvent("restoration relinquish \(diagnosticsState())")
            observations = []
            if let controller, ownsController {
                WorkspaceNavigationProbe.restorationOwners.removeObject(forKey: controller)
            }
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    deinit {
        if let splitResizeObserver { NotificationCenter.default.removeObserver(splitResizeObserver) }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        scheduleSynchronization()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { restoreNavigation() }
        else { scheduleSynchronization() }
    }

    override func layout() {
        super.layout()
        scheduleSynchronization()
    }

    func scheduleSynchronization() {
        guard !scheduled, !dismantled else { return }
        scheduled = true
        // SwiftUI may still be installing its split items during updateNSView.
        // Coalesce lifecycle/layout callbacks and change AppKit on the next turn.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.scheduled = false
            guard !self.dismantled else { return }
            self.synchronizeNavigation()
        }
    }

    func dismantle() {
        dismantled = true
        restoreNavigation()
    }

    private func scheduleGeometryRefresh() {
        guard !geometryScheduled, !dismantled else { return }
        geometryScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.geometryScheduled = false
            guard !self.dismantled, self.window != nil,
                  let controller = self.savedController else { return }
            // Native sidebar animations can resize ancestor columns without
            // changing this underlay-sized probe's bounds. Measure after native
            // resize events; never force layout or reapply pane sizing here.
            self.updateLeadingInset(in: controller)
        }
    }

    private func synchronizeNavigation() {
        guard window != nil else { restoreNavigation(); return }
        guard let controller = enclosingNavigationController() else { return }
        let navigationItems = Array(controller.splitViewItems.dropLast())
        guard !navigationItems.isEmpty else { return }
        if let previous = Self.restorationOwners.object(forKey: controller), previous !== restoration,
           previous.waitForRestoration({ [weak self] in self?.scheduleSynchronization() }) {
            Self.recordDiagnosticEvent("probe=\(ObjectIdentifier(self)) waiting for controller=\(ObjectIdentifier(controller)) owner={\(previous.diagnosticsState())}")
            // Do not observe an old transaction as a user's divider change or
            // snapshot its intermediate state for a new navigation owner.
            return
        }
        if savedController !== controller || savedItems.map({ ObjectIdentifier($0.item) }) != navigationItems.map(ObjectIdentifier.init) {
            restoreNavigation()
            savedController = controller
            savedItems = navigationItems.map(ItemState.init)
            savedDetail = controller.splitViewItems.last.map(ItemState.init)
            restoration = NavigationRestoration(controller: controller, items: savedItems, detail: savedDetail)
            splitResizeObserver = NotificationCenter.default.addObserver(
                forName: NSSplitView.didResizeSubviewsNotification,
                object: controller.splitView, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleGeometryRefresh() }
            }
            sidebarObservations = navigationItems.map { item in
                item.observe(\.isCollapsed, options: [.new]) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.scheduleGeometryRefresh() }
                }
            }
        }
        applying = true
        defer { applying = false }
        // Let the native split view own column geometry and its animation.
        // Underlay frames require delayed SwiftUI padding updates which can
        // visibly lag behind a sidebar transition.
        if #available(macOS 26.0, *) {
            for item in controller.splitViewItems.dropFirst() where item.automaticallyAdjustsSafeAreaInsets {
                item.automaticallyAdjustsSafeAreaInsets = false
            }
        }
        // Page navigation is SwiftUI chrome below the editor; its visibility
        // must never collapse the sidebar or schedule a native pane animation.
        let changesPresentation = wasFullPage != fullPage
        let wasTransitioning = transitionInProgress
        if changesPresentation {
            transitionGeneration += 1
            let generation = transitionGeneration
            if Self.diagnosticCaptureDepth > 0 {
                diagnosticLastTransitionEntry = "probe=\(ObjectIdentifier(self)) controller=\(ObjectIdentifier(controller)) generation=\(generation) fullPage=\(fullPage) wasFullPage=\(wasFullPage) sheetsVisible=\(sheetsVisible) wasTransitioning=\(wasTransitioning) previousCollapsed=\(previousCollapsed) itemIDs=\(navigationItems.map { String(describing: ObjectIdentifier($0)) }) collapsed=\(navigationItems.map(\.isCollapsed))"
                diagnosticLastTransitionTargets = []
                Self.recordDiagnosticEvent("transition entry \(diagnosticLastTransitionEntry)")
            }
            transitionInProgress = true
            NSAnimationContext.beginGrouping()
            let animation = NSAnimationContext.current
            animation.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.22
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.allowsImplicitAnimation = true
            let restoration = restoration
            restoration?.beginTransition()
            animation.completionHandler = { [weak self] in
                MainActor.assumeIsolated {
                    restoration?.completeTransition()
                    if Self.diagnosticCaptureDepth > 0, let self {
                        self.diagnosticCompletedGeneration = generation
                        self.diagnosticLastCompletion = "generation=\(generation) currentGeneration=\(self.transitionGeneration) fullPage=\(self.fullPage) wasFullPage=\(self.wasFullPage) dismantled=\(self.dismantled) previousCollapsed=\(self.previousCollapsed) collapsed=\(self.savedItems.map { $0.item.isCollapsed })"
                        Self.recordDiagnosticEvent("transition completion probe=\(ObjectIdentifier(self)) \(self.diagnosticLastCompletion)")
                    }
                    guard let self, !self.dismantled, self.transitionGeneration == generation else { return }
                    self.transitionInProgress = false
                    // Retain this snapshot only through an interrupted exit.
                    // A later full-page session must not reuse an older state.
                    if !self.fullPage { self.previousCollapsed = [] }
                    self.scheduleSynchronization()
                }
            }
        }
        defer { if changesPresentation { NSAnimationContext.endGrouping() } }
        func collapse(_ item: NSSplitViewItem, _ collapsed: Bool) {
            if Self.diagnosticCaptureDepth > 0 {
                let target = "generation=\(transitionGeneration) item=\(ObjectIdentifier(item)) current=\(item.isCollapsed) target=\(collapsed) animated=\(changesPresentation) fullPage=\(fullPage) wasFullPage=\(wasFullPage) previousCollapsed=\(previousCollapsed)"
                if changesPresentation { diagnosticLastTransitionTargets.append(target) }
                Self.recordDiagnosticEvent("collapse target probe=\(ObjectIdentifier(self)) \(target)")
            }
            // Even an equal model value may have an older animation pending.
            // The newest explicit transition must replace that animation.
            if changesPresentation { item.animator().isCollapsed = collapsed }
            else if item.isCollapsed != collapsed { item.isCollapsed = collapsed }
        }
        if fullPage {
            // A quick exit/re-entry must retain the pre-full-page layout, not
            // snapshot columns still finishing the interrupted restore animation.
            if !wasFullPage && (!wasTransitioning || previousCollapsed.isEmpty) {
                previousCollapsed = navigationItems.map(\.isCollapsed)
                Self.recordDiagnosticEvent("full-page snapshot probe=\(ObjectIdentifier(self)) generation=\(transitionGeneration) saved=\(previousCollapsed)")
            }
            for item in navigationItems {
                if !item.canCollapse { item.canCollapse = true }
                if item.canCollapseFromWindowResize { item.canCollapseFromWindowResize = false }
                if item.isSpringLoaded { item.isSpringLoaded = false }
                if item.collapseBehavior != .preferResizingSiblingsWithFixedSplitView {
                    item.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
                }
                collapse(item, true)
            }
        } else {
            if wasFullPage {
                // Restore the independently hidden notebook sidebar.
                for (index, state) in savedItems.enumerated() {
                    state.restorePolicy()
                    if previousCollapsed.indices.contains(index) {
                        collapse(state.item, previousCollapsed[index])
                    }
                }
            }
        }
        wasFullPage = fullPage
        updateLeadingInset(in: controller)
    }

    private func updateLeadingInset(in controller: NSSplitViewController) {
        guard let detail = controller.splitViewItems.last else { return }
        let split = controller.splitView
        let detailView = detail.viewController.view
        let detailRect = detailView.convert(detailView.bounds, to: split)
        let navigationRight = controller.splitViewItems.dropLast()
            .filter { !$0.isCollapsed }
            .map { $0.viewController.view.convert($0.viewController.view.bounds, to: split).maxX }
            .max() ?? detailRect.minX
        // Supply only a measured sidebar overlap on older layouts; never move
        // or recreate the page editor to compensate for navigation geometry.
        var nativeColumns = false
        if #available(macOS 26.0, *) {
            nativeColumns = controller.splitViewItems.dropFirst().allSatisfy { !$0.automaticallyAdjustsSafeAreaInsets }
        }
        // During expansion a visible pane's target frame can precede the
        // moving detail frame. With native nonoverlapping columns that is the
        // animation, not occlusion; compensating with padding cancels its motion.
        let overlap = nativeColumns ? 0 : max(0, min(detailRect.width, navigationRight - detailRect.minX)
                                              - detailView.safeAreaInsets.left)
        if let leadingInset, abs(overlap - leadingInset) <= 0.5 { return }
        leadingInset = overlap
        onLeadingInsetChange?(overlap)
    }

    private func enclosingNavigationController() -> NSSplitViewController? {
        var ancestor = superview
        while let view = ancestor {
            if let split = view as? NSSplitView, split.isVertical,
               let controller = split.delegate as? NSSplitViewController,
               controller.splitViewItems.count >= 2,
               let detail = controller.splitViewItems.last,
               isDescendant(of: detail.viewController.view) {
                return controller
            }
            ancestor = view.superview
        }
        return nil
    }

    private func restoreNavigation() {
        Self.recordDiagnosticEvent("restoreNavigation probe=\(ObjectIdentifier(self)) generation=\(transitionGeneration) wasFullPage=\(wasFullPage) previousCollapsed=\(previousCollapsed) savedController=\(savedController.map { String(describing: ObjectIdentifier($0)) } ?? "nil")")
        transitionGeneration += 1
        transitionInProgress = false
        sidebarObservations = []
        if let splitResizeObserver { NotificationCenter.default.removeObserver(splitResizeObserver) }
        splitResizeObserver = nil
        leadingInset = nil
        wasFullPage = false
        previousCollapsed = []
        guard !savedItems.isEmpty else { return }
        savedItems = []
        savedController = nil
        savedDetail = nil
        // AppKit retains each item's last expanded width while collapsed.
        // Restoring its sizing policy and collapsed state restores those widths
        // without modifying native view frames or the editor's ancestry.
        let detachedRestoration = restoration
        restoration = nil
        detachedRestoration?.detach()
    }
}
#endif

enum WorkspaceTheme: String, CaseIterable, Identifiable {
    case classic, alpine, coast, arctic
    case openSkyscape = "open-skyscape"
    case rubyHills = "ruby-hills"
    case nature
    var id: String { rawValue }
    var title: String {
        switch self {
        case .openSkyscape: return "Open Skyscape"
        case .rubyHills: return "Ruby Hills"
        default: return rawValue.capitalized
        }
    }

    /// Keep an older Forest preference scenic without retaining the removed
    /// artwork or changing notebook data. All appearance consumers use this
    /// resolver so the menu selection, accents, and background agree.
    init(preferenceValue: String) {
        self = preferenceValue == "forest" ? .nature : (Self(rawValue: preferenceValue) ?? .classic)
    }

    static var photographicThemes: [Self] { allCases.filter { $0 != .classic } }

    func accent(isDark: Bool) -> Color {
        switch self {
        case .classic: return .accentColor
        case .alpine: return Color(hex: isDark ? "#BDB3F5" : "#6653AA")
        case .coast: return Color(hex: isDark ? "#81CFE3" : "#14758F")
        case .arctic: return Color(hex: isDark ? "#8DD9ED" : "#19728A")
        case .openSkyscape: return Color(hex: isDark ? "#A5CFF5" : "#286DA8")
        case .rubyHills: return Color(hex: isDark ? "#E8A6B4" : "#A3444E")
        case .nature: return Color(hex: isDark ? "#BBD39A" : "#56713A")
        }
    }
    func surface(isDark: Bool) -> Color {
        switch self {
        case .classic: return .clear
        case .alpine: return Color(hex: isDark ? "#252330" : "#F1EFF8")
        case .coast: return Color(hex: isDark ? "#1D2A31" : "#ECF5F7")
        case .arctic: return Color(hex: isDark ? "#192A35" : "#EDF5F8")
        case .openSkyscape: return Color(hex: isDark ? "#1C2839" : "#EEF5FC")
        case .rubyHills: return Color(hex: isDark ? "#302229" : "#F8EEEE")
        case .nature: return Color(hex: isDark ? "#252C20" : "#F1F3E8")
        }
    }

    func solidPanelColor(isDark: Bool) -> Color {
        self == .classic ? Color(hex: isDark ? "#343945" : "#FFFFFF") : surface(isDark: isDark)
    }

    /// Opaque labels avoid native sidebar vibrancy fading small text into artwork.
    func sidebarSecondary(isDark: Bool) -> AnyShapeStyle {
        #if os(macOS)
        if self != .classic { return AnyShapeStyle(Color(hex: isDark ? "#D7E3E8" : "#37474F")) }
        #endif
        return AnyShapeStyle(.secondary)
    }
}

/// Shared native-image cache keeps the full-quality photographs out of the
/// notebook model and avoids decoding another copy for each navigation pane.
@MainActor
enum WorkspaceArtwork {
    #if os(macOS)
    private static let cache = NSCache<NSString, NSImage>()
    #else
    private static let cache = NSCache<NSString, UIImage>()
    #endif

    private static let resources: Bundle? = {
        // SwiftPM puts resources beside its executable. The distributable Mac
        // app relocates that bundle into Contents/Resources; Xcode's iPad target
        // copies WorkspaceThemes directly into its main bundle. Resolve these
        // explicitly so a missing relocated bundle never triggers Bundle.module's
        // fatal error or depends on a temporary build directory still existing.
        let bases = [Bundle.main.resourceURL, Bundle.main.bundleURL,
                     Bundle.main.executableURL?.deletingLastPathComponent()].compactMap { $0 }
        for base in bases {
            if let bundle = Bundle(url: base.appendingPathComponent("iNotes_NotesApp.bundle")),
               bundle.url(forResource: "coast-light", withExtension: "png", subdirectory: "WorkspaceThemes") != nil {
                return bundle
            }
        }
        return Bundle.main
    }()

    static func url(theme: WorkspaceTheme, isDark: Bool) -> URL? {
        guard theme != .classic else { return nil }
        return resources?.url(forResource: "\(theme.rawValue)-\(isDark ? "dark" : "light")",
                              withExtension: "png", subdirectory: "WorkspaceThemes")
    }

    static func image(theme: WorkspaceTheme, isDark: Bool) -> Image? {
        guard let url = url(theme: theme, isDark: isDark) else { return nil }
        let key = url.lastPathComponent as NSString
        cache.countLimit = 2
        cache.totalCostLimit = 20 * 1024 * 1024
        #if os(macOS)
        if let image = cache.object(forKey: key) { return Image(nsImage: image) }
        guard let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: key, cost: 1672 * 941 * 4)
        return Image(nsImage: image)
        #else
        if let image = cache.object(forKey: key) { return Image(uiImage: image) }
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(image, forKey: key, cost: 1672 * 941 * 4)
        return Image(uiImage: image)
        #endif
    }
}

struct WorkspaceScenery: View {
    var readableSidebar = false
    @AppStorage("workspaceTheme") private var selectedTheme = "classic"
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    private var theme: WorkspaceTheme { WorkspaceTheme(preferenceValue: selectedTheme) }

    var body: some View {
        GeometryReader { geometry in
            if theme != .classic {
                let dark = colorScheme == .dark
                let surface = theme.surface(isDark: dark)
                // Keep landscape detail recognizable in narrow navigation panes,
                // fading into a quiet surface below rather than stretching it.
                let height = min(geometry.size.height, 420)
                ZStack(alignment: .top) {
                    surface
                    if let artwork = WorkspaceArtwork.image(theme: theme, isDark: dark) {
                        artwork.resizable().scaledToFill()
                            .frame(width: geometry.size.width, height: height)
                            .clipped()
                            .overlay {
                                (dark ? Color.black : Color.white)
                                    .opacity(contrast == .increased ? (dark ? 0.72 : 0.88) : (dark ? 0.38 : 0.64))
                            }
                            #if os(macOS)
                            .overlay {
                                // A stable surface behind navigation labels also quiets
                                // bright waves/rocks beneath native disclosure controls.
                                if readableSidebar {
                                    surface.opacity(contrast == .increased ? 1 : 0.72)
                                }
                            }
                            #endif
                            .overlay {
                                LinearGradient(stops: [.init(color: surface.opacity(0), location: 0.35),
                                                       .init(color: surface.opacity(0.3), location: 0.7),
                                                       .init(color: surface, location: 1)],
                                               startPoint: .top, endPoint: .bottom)
                            }
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// A native menu state remains visible even when macOS strips label images.
struct CheckedMenuButton: View {
    let title: String
    let isSelected: Bool
    var action: () -> Void

    var body: some View {
        Toggle(title, isOn: Binding(get: { isSelected }, set: { selected in
            // These are exclusive choices, so clicking the current item must
            // not clear it. Selecting another item updates the owning setting.
            if selected { action() }
        }))
        .toggleStyle(.automatic)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
    }
}

struct AppearanceMenu: View {
    @Environment(\.openNotebookDefaults) private var openNotebookDefaults
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("pageColorScheme") private var pageColorScheme = "system"
    @AppStorage("workspaceTheme") private var workspaceTheme = "classic"
    let showPageNavigation: () -> Void
    var body: some View {
        Menu {
            Menu("Light and dark") {
                CheckedMenuButton(title: "Match system", isSelected: appearance == "system") { appearance = "system" }
                CheckedMenuButton(title: "Light", isSelected: appearance == "light") { appearance = "light" }
                CheckedMenuButton(title: "Dark", isSelected: appearance == "dark") { appearance = "dark" }
            }
            Menu("Page colors · all pages") {
                ForEach(PageColorScheme.allCases, id: \.self) { scheme in
                    CheckedMenuButton(title: scheme.displayName,
                                      isSelected: (PageColorScheme(rawValue: pageColorScheme) ?? .system) == scheme) {
                        pageColorScheme = scheme.rawValue
                    }
                }
            }
            Menu("Workspace scenery") {
                ForEach(WorkspaceTheme.allCases) { theme in
                    CheckedMenuButton(title: theme.title, isSelected: WorkspaceTheme(preferenceValue: workspaceTheme) == theme) { workspaceTheme = theme.rawValue }
                }
            }
            Divider()
            PageNavigationModeMenu(showPageNavigation: showPageNavigation)
            FullScreenToolbarModeMenu()
            Button("Notebook defaults…", action: openNotebookDefaults)
        } label: { Label("Appearance", systemImage: "paintpalette") }
        .help("Workspace appearance, page navigation and notebook defaults")
    }
}
