import SwiftUI
import UniformTypeIdentifiers
import NotesCore
#if os(macOS)
import AppKit
#endif

// Disambiguate the classic property wrapper from newer SDK State macros.
typealias ViewState<Value> = SwiftUI.State<Value>

struct UnsavedDot: View {
    let nodeID: UUID
    let location: String
    #if os(macOS)
    @Environment(\.workspaceDiagnosticControls) private var diagnostics
    #endif

    var body: some View {
        Circle().fill(.orange)
            .overlay { Circle().strokeBorder(.primary.opacity(0.5), lineWidth: 0.75) }
            .frame(width: 7, height: 7)
            #if os(macOS)
            .background {
                if let diagnostics {
                    WorkspaceDiagnosticControlProbe(controls: diagnostics, identifier: "unsaved-\(location)-\(nodeID)")
                }
            }
            #endif
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct LibrarySaveButton: View {
    enum Placement: String { case workspace, docked, floating }
    @ObservedObject var store: NotesStore
    let placement: Placement
    #if os(macOS)
    @Environment(\.workspaceDiagnosticControls) private var diagnostics
    #endif

    var body: some View {
        Button(action: store.saveNow) {
            switch placement {
            case .workspace, .docked: Label("Save", systemImage: "square.and.arrow.down").labelStyle(.titleAndIcon)
            case .floating: Image(systemName: "square.and.arrow.down").floatingHitArea(true)
            }
        }
        .disabled(!store.hasUnsavedChanges)
        .help("Save (⌘S) · \(store.displayedSaveStatus)")
        .accessibilityLabel("Save")
        .accessibilityValue(store.displayedSaveStatus)
        .accessibilityIdentifier("library-save-" + placement.rawValue)
        #if os(macOS)
        .background {
            if let diagnostics {
                WorkspaceDiagnosticControlProbe(controls: diagnostics, identifier: "library-save-" + placement.rawValue,
                    enabled: store.hasUnsavedChanges, value: store.displayedSaveStatus, action: store.saveNow)
            }
        }
        #endif
    }
}

extension NoteKind {
    var symbol: String {
        switch self { case .workbook: "books.vertical"; case .chapter: "rectangle.stack"; case .topic: "folder"; case .sheet: "doc.text" }
    }
}

struct NameRequest: Identifiable {
    let id = UUID()
    var kind: NoteKind
    var parent: UUID?
    var renameID: UUID?
    var title = ""
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.iNotesArchive, .json] }
    static var writableContentTypes: [UTType] { [.iNotesArchive, .json, .plainText, .data] }
    var data: Data
    init(data: Data = Data()) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

#if os(macOS)
/// Track the lower edge across both split-view columns. The view never accepts
/// clicks, scrolls, or ink. A pointer must reach the narrow edge to reveal the
/// bar, but can then move over any part of the expanded bar to use its tools.
struct PageNavigationHoverRegion: NSViewRepresentable {
    let revealHeight: CGFloat
    let onHover: (Bool) -> Void

    final class TrackingView: NSView {
        var revealHeight: CGFloat = 0 {
            didSet { if oldValue != revealHeight { synchronizeAreas() } }
        }
        var onHover: (Bool) -> Void = { _ in }
        private var trackingBar = false
        private var edgeArea: NSTrackingArea?
        private var barArea: NSTrackingArea?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            setAccessibilityElement(false)
        }
        required init?(coder: NSCoder) { return nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
                center.removeObserver(self, name: name, object: nil)
                if let window {
                    center.addObserver(self, selector: #selector(keyWindowChanged(_:)), name: name, object: window)
                }
            }
            synchronizeAreas()
        }

        @objc private func keyWindowChanged(_ notification: Notification) {
            guard let window, notification.object as? NSWindow === window else { return }
            if notification.name == NSWindow.didResignKeyNotification {
                setHovered(false)
            } else {
                track(windowPoint: window.mouseLocationOutsideOfEventStream)
            }
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            synchronizeAreas()
        }
        override func setBoundsSize(_ newSize: NSSize) {
            super.setBoundsSize(newSize)
            synchronizeAreas()
        }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            synchronizeAreas()
        }

        private func synchronizeAreas() {
            let barRect = window == nil ? .zero : bounds
            let edgeRect = NSRect(x: barRect.minX, y: barRect.minY, width: barRect.width,
                                  height: min(barRect.height, revealHeight))
            guard barRect != barArea?.rect || edgeRect != edgeArea?.rect else { return }
            if let edgeArea { removeTrackingArea(edgeArea) }
            if let barArea { removeTrackingArea(barArea) }
            edgeArea = nil
            barArea = nil
            guard !edgeRect.isEmpty else { return }
            // The native hosting view can report a visibleRect as tall as the
            // whole split view even though these bounds are just the footer.
            let options: NSTrackingArea.Options = [.activeInKeyWindow, .mouseEnteredAndExited]
            let bar = NSTrackingArea(rect: barRect, options: options.union(.mouseMoved), owner: self, userInfo: nil)
            let edge = NSTrackingArea(rect: edgeRect, options: options, owner: self, userInfo: nil)
            barArea = bar
            edgeArea = edge
            addTrackingArea(bar)
            addTrackingArea(edge)
        }

        override func mouseEntered(with event: NSEvent) {
            guard event.window === window else { return }
            if let area = event.trackingArea {
                if area === edgeArea { setHovered(true) }
                else if area === barArea { track(windowPoint: event.locationInWindow) }
            } else { track(windowPoint: event.locationInWindow) }
        }
        override func mouseMoved(with event: NSEvent) {
            if event.window === window { track(windowPoint: event.locationInWindow) }
        }
        override func mouseExited(with event: NSEvent) {
            guard event.window === window else { return }
            if let area = event.trackingArea {
                if area === barArea { setHovered(false) }
            } else { track(windowPoint: event.locationInWindow) }
        }

        private func track(windowPoint: CGPoint) {
            let point = convert(windowPoint, from: nil)
            let distance = point.y - bounds.minY
            setHovered(bounds.contains(point) && (trackingBar || distance <= revealHeight))
        }

        private func setHovered(_ value: Bool) {
            guard trackingBar != value else { return }
            trackingBar = value
            onHover(value)
        }
    }

    func makeNSView(context: Context) -> TrackingView { TrackingView(frame: .zero) }
    func updateNSView(_ view: TrackingView, context: Context) {
        view.revealHeight = revealHeight
        view.onHover = onHover
    }
}
#else
/// Observe hover on the existing workspace so a touch or Pencil stroke outside
/// the small handle still goes directly to the page.
private struct PageNavigationHoverRegion: ViewModifier {
    let enabled: Bool
    let revealHeight: CGFloat
    let carouselHeight: CGFloat
    let onHover: (Bool) -> Void
    @ViewState private var height: CGFloat = 0
    @ViewState private var trackingBar = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .onContinuousHover { phase in
                guard enabled else { return }
                let inside: Bool
                switch phase {
                case .active(let point):
                    let distance = height - point.y
                    inside = distance >= 0 && distance <= (trackingBar ? carouselHeight : revealHeight)
                case .ended:
                    inside = false
                }
                if trackingBar != inside {
                    trackingBar = inside
                    onHover(inside)
                }
            }
            .onChange(of: enabled) { _, _ in trackingBar = false }
    }
}
#endif

extension UTType { static var iNotesArchive: UTType { UTType(exportedAs: "io.inotes.archive", conformingTo: .json) } }

struct WorkbookWorkspaceActions {
    let workbookID: UUID
    let reorderScope: () -> (filter: LibraryFilter, search: String)
    let addPage: (UUID, NewPageTemplateChoice) -> Void
    let move: (UUID, UUID) -> Void
}

private struct WorkbookWorkspaceActionsKey: EnvironmentKey {
    static let defaultValue: WorkbookWorkspaceActions? = nil
}

extension EnvironmentValues {
    var workbookWorkspace: WorkbookWorkspaceActions? {
        get { self[WorkbookWorkspaceActionsKey.self] }
        set { self[WorkbookWorkspaceActionsKey.self] = newValue }
    }
}

struct WorkbookWindowCommands {
    var addPage: (() -> Void)?
    var createWorkbook: (() -> Void)?
    var focusSearch: (() -> Void)?
}

private struct WorkbookWindowCommandsKey: FocusedValueKey {
    typealias Value = WorkbookWindowCommands
}

extension FocusedValues {
    var workbookWindowCommands: WorkbookWindowCommands? {
        get { self[WorkbookWindowCommandsKey.self] }
        set { self[WorkbookWindowCommandsKey.self] = newValue }
    }
}

/// Advertise one private representation. Local source metadata lets the
/// native drop delegate validate the destination before requesting any bytes.
@MainActor
private final class SiblingDragSession: ObservableObject {
    static let type = UTType(mimeType: "application/vnd.inotes.sibling-reorder", conformingTo: .data)!
    private static weak var sourceWindow: SiblingDragSession?
    private var active: (nonce: UUID, id: UUID, parent: UUID, kind: NoteKind)?
    private weak var originalProvider: NSItemProvider?

    private func begin(_ id: UUID, in parent: UUID, kind: NoteKind) -> UUID {
        let nonce = UUID()
        Self.sourceWindow = self
        active = (nonce, id, parent, kind)
        originalProvider = nil
        return nonce
    }

    #if os(macOS)
    func nativeItem(_ id: UUID, in parent: UUID, kind: NoteKind) -> (NSPasteboardItem, () -> Void) {
        let nonce = begin(id, in: parent, kind: kind)
        let item = NSPasteboardItem()
        item.setData(Data(nonce.uuidString.utf8), forType: .init(Self.type.identifier))
        return (item, { [weak self] in
            if self?.active?.nonce == nonce { self?.active = nil }
        })
    }
    #endif

    func start(_ id: UUID, in parent: UUID, kind: NoteKind) -> NSItemProvider {
        let nonce = begin(id, in: parent, kind: kind)
        let provider = NSItemProvider()
        originalProvider = provider
        provider.registerDataRepresentation(forTypeIdentifier: Self.type.identifier, visibility: .ownProcess) { receive in
            receive(Data(nonce.uuidString.utf8), nil)
            return nil
        }
        return provider
    }

    func canDrop(on target: UUID, in parent: UUID, kind: NoteKind) -> Bool {
        Self.sourceWindow === self && active?.parent == parent && active?.kind == kind && active?.id != target
    }

    func drop(_ providers: [NSItemProvider], on target: UUID, in parent: UUID, kind: NoteKind,
              move: @escaping @MainActor (UUID) -> Void) -> Bool {
        guard providers.count == 1, let provider = providers.first, let active,
              canDrop(on: target, in: parent, kind: kind) else { return false }
        if provider === originalProvider {
            self.active = nil
            move(active.id)
            return true
        }
        // The system may vend a fresh provider for the same native drag.
        // Authenticate that representation before committing its source.
        guard provider.hasItemConformingToTypeIdentifier(Self.type.identifier) else { return false }
        provider.loadDataRepresentation(forTypeIdentifier: Self.type.identifier) { data, _ in
            guard data == Data(active.nonce.uuidString.utf8) else { return }
            DispatchQueue.main.async {
                guard Self.sourceWindow === self, self.active?.nonce == active.nonce else { return }
                self.active = nil
                move(active.id)
            }
        }
        return true
    }
}

#if os(macOS)
/// Accept ordinary primary presses inside this one label. The original button
/// owns keyboard, accessibility and context-menu activation.
final class MacSiblingDragSourceView: NSView, NSDraggingSource {
    var sourceID: UUID?
    var click: (() -> Void)?
    var makeItem: (() -> (NSPasteboardItem, () -> Void))?
    var previewSessionForTesting: ((NSDraggingItem, NSEvent, MacSiblingDragSourceView) -> Void)?
    var title = "" { didSet { if title != oldValue { prepareImage() } } }
    private var preview: (size: NSSize, pixels: CGImage)?
    private var pressedID: UUID?
    private var pressedPoint = NSPoint.zero
    private var cancelDrag: (() -> Void)?

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        guard let event else { return false }
        return acceptsMouseDown(event)
    }
    override func hitTest(_ point: NSPoint) -> NSView? {
        if let event = NSApp.currentEvent, event.window === window {
            switch event.type {
            case .rightMouseDown, .rightMouseUp, .rightMouseDragged, .otherMouseDown, .otherMouseUp,
                 .otherMouseDragged, .scrollWheel: return nil
            case .leftMouseDown where !acceptsMouseDown(event): return nil
            default: break
            }
        }
        let local = convert(point, from: superview)
        guard bounds.contains(local), visibleRect.contains(local) else { return nil }
        return super.hitTest(point)
    }

    func acceptsMouseDown(_ event: NSEvent) -> Bool {
        guard event.type == .leftMouseDown, let window, event.window === window, sourceID != nil,
              !isHiddenOrHasHiddenAncestor,
              event.modifierFlags.intersection([.control, .command, .option, .shift]).isEmpty else { return false }
        let point = convert(event.locationInWindow, from: nil)
        return bounds.contains(point) && visibleRect.contains(point)
    }

    override func mouseDown(with event: NSEvent) {
        guard acceptsMouseDown(event) else { super.mouseDown(with: event); return }
        pressedID = sourceID
        pressedPoint = event.locationInWindow
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressedID, pressedID == sourceID, event.window === window else { return }
        let point = event.locationInWindow
        guard hypot(point.x - pressedPoint.x, point.y - pressedPoint.y) >= 3,
              let (item, cancel) = dragItem(at: point) else { return }
        self.pressedID = nil
        cancelDrag = cancel
        if let previewSessionForTesting { previewSessionForTesting(item, event, self); return }
        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.draggingFormation = .none
        session.animatesToStartingPositionsOnCancelOrFail = false
    }

    override func mouseUp(with event: NSEvent) {
        let clickedID = pressedID
        pressedID = nil
        let point = convert(event.locationInWindow, from: nil)
        if clickedID != nil, clickedID == sourceID, event.window === window,
           bounds.contains(point), visibleRect.contains(point) { click?() }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window { pressedID = nil }
        super.viewWillMove(toWindow: newWindow)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .withinApplication ? .move : []
    }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        finishDrag(operation: operation)
    }

    func finishDrag(operation: NSDragOperation) {
        if operation.isEmpty { cancelDrag?() }
        cancelDrag = nil
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); prepareImage() }

    private func prepareImage() {
        guard !title.isEmpty else { preview = nil; return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            let label = NSAttributedString(string: title, attributes: [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph
            ])
            let size = NSSize(width: min(220, ceil(label.size().width) + 20), height: 26)
            let image = NSImage(size: size, flipped: false) { rect in
                NSColor.controlBackgroundColor.setFill()
                NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6).fill()
                label.draw(in: rect.insetBy(dx: 10, dy: 5))
                return true
            }
            preview = image.cgImage(forProposedRect: nil, context: nil, hints: nil).map { (size, $0) }
        }
    }

    func dragItem(at windowPoint: NSPoint) -> (NSDraggingItem, () -> Void)? {
        guard let preview, let (pasteboardItem, cancel) = makeItem?() else { return nil }
        let cursor = convert(windowPoint, from: nil)
        let frame = NSRect(origin: NSPoint(x: cursor.x - 8, y: cursor.y - preview.size.height / 2), size: preview.size)
        let item = NSDraggingItem(pasteboardWriter: pasteboardItem)
        item.setDraggingFrame(frame, contents: preview.pixels)
        return (item, cancel)
    }
}

private struct MacSiblingDragSource: NSViewRepresentable {
    let id: UUID
    let title: String
    let click: () -> Void
    let makeItem: () -> (NSPasteboardItem, () -> Void)

    func makeNSView(context: Context) -> MacSiblingDragSourceView {
        let view = MacSiblingDragSourceView()
        view.setAccessibilityElement(false)
        return view
    }
    func updateNSView(_ view: MacSiblingDragSourceView, context: Context) {
        view.sourceID = id
        view.title = title
        view.click = click
        view.makeItem = makeItem
    }

}
#endif

private struct SiblingDropDelegate: DropDelegate {
    let type: UTType
    let canDrop: () -> Bool
    let hover: (CGPoint?) -> Void
    let drop: ([NSItemProvider], CGPoint) -> Bool

    func validateDrop(info: DropInfo) -> Bool {
        canDrop() && info.hasItemsConforming(to: [type])
    }

    func dropEntered(info: DropInfo) { hover(info.location) }
    func dropExited(info: DropInfo) { hover(nil) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        hover(info.location)
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        hover(nil)
        // Include other item types so a mixed multi-item drop is rejected, too.
        return drop(info.itemProviders(for: [type, .item, .content]), info.location)
    }
}

/// Only the navigation containers that display the reordered kind animate.
private enum SiblingReorderAnimation: TransactionKey {
    static let defaultValue: NoteKind? = nil

    static func apply(to transaction: inout Transaction, for kind: NoteKind) {
        if transaction[Self.self] == kind { transaction.animation = .easeOut(duration: 0.15) }
    }
}

private struct SiblingReorderTarget: ViewModifier {
    enum Surface: String { case strip, browser, chapter }
    let id: UUID
    let parentID: UUID?
    let surface: Surface
    let title: String
    let click: () -> Void
    @EnvironmentObject private var session: SiblingDragSession
    @EnvironmentObject private var store: NotesStore
    @Environment(\.workbookWorkspace) private var workspace
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var size = CGSize.zero
    @ViewState private var indicatedAfter: Bool?
    #if os(macOS)
    @Environment(\.workspaceDiagnosticControls) private var diagnostics
    #endif

    func body(content: Content) -> some View {
        let currentScope = { workspace?.reorderScope() ?? (filter: store.filter, search: store.search) }
        let scope = currentScope()
        if let parentID, store.canReorderSiblings(filter: scope.filter, search: scope.search) {
            let horizontal = surface == .strip
            let kind: NoteKind = surface == .chapter ? .chapter : .sheet
            let source = { session.start(id, in: parentID, kind: kind) }
            let isAfter = { (point: CGPoint) in
                horizontal ? (direction == .leftToRight ? point.x >= size.width / 2 : point.x < size.width / 2)
                           : point.y >= size.height / 2
            }
            let hover = { (point: CGPoint?) in
                let after = point.map(isAfter)
                if indicatedAfter != after { indicatedAfter = after }
            }
            let drop = { (providers: [NSItemProvider], point: CGPoint) in
                let after = isAfter(point)
                return session.drop(providers, on: id, in: parentID, kind: kind) { sourceID in
                    let scope = currentScope()
                    var transaction = Transaction()
                    if !reduceMotion { transaction[SiblingReorderAnimation.self] = kind }
                    withTransaction(transaction) {
                        _ = store.reorderSibling(sourceID, in: parentID, relativeTo: id, after: after,
                                                 filter: scope.filter, search: scope.search)
                    }
                }
            }
            content
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .overlay(alignment: alignment(horizontal: horizontal)) {
                    if indicatedAfter != nil {
                        Capsule().fill(Color.accentColor)
                            .frame(width: horizontal ? 2 : nil, height: horizontal ? nil : 2)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                #if os(macOS)
                .overlay {
                    MacSiblingDragSource(id: id, title: title, click: click) { session.nativeItem(id, in: parentID, kind: kind) }
                }
                #else
                .onDrag(source) {
                    Label(title, systemImage: kind.symbol)
                        .font(.callout).lineLimit(1)
                        .frame(maxWidth: 200, alignment: .leading).fixedSize()
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.background, in: RoundedRectangle(cornerRadius: 7))
                }
                #endif
                .onDrop(of: [SiblingDragSession.type], delegate: SiblingDropDelegate(type: SiblingDragSession.type,
                    canDrop: {
                        let scope = currentScope()
                        return store.canReorderSiblings(filter: scope.filter, search: scope.search)
                            && session.canDrop(on: id, in: parentID, kind: kind)
                    }, hover: hover, drop: drop))
                #if os(macOS)
                .background {
                    if let diagnostics {
                        WorkspaceDiagnosticControlProbe(controls: diagnostics, identifier: "reorder-\(surface.rawValue)-\(id)",
                                                        value: indicatedAfter.map { $0 ? "after" : "before" } ?? "none",
                                                        source: source, drop: drop, hover: hover)
                    }
                }
                #endif
        } else { content }
    }

    private func alignment(horizontal: Bool) -> Alignment {
        if horizontal { return indicatedAfter == true ? .trailing : .leading }
        return indicatedAfter == true ? .bottom : .top
    }
}

/// The footer shows complete page targets. Long topics use a neighborhood
/// around the selected page, with controls to move to the next group.
struct PageStripLayout {
    static let targetSize: CGFloat = 44
    let visibleRange: Range<Int>
    let showsRangeButtons: Bool
    let previousIndex: Int?
    let nextIndex: Int?
    let badgeDiameter: CGFloat
    let pageWidth: CGFloat
    let usesBrowserShortcut: Bool

    init(count: Int, selectedIndex: Int, availableWidth: CGFloat, largestNumber: Int) {
        // Leave room for all the digits, including large archival Trash numbers.
        pageWidth = max(Self.targetSize, CGFloat(String(largestNumber).count) * 8 + 12)
        let slots = Int(max(0, availableWidth) / pageWidth)
        let fits = count <= slots
        let slotsWithArrows = Int(max(0, availableWidth - 2 * Self.targetSize) / pageWidth)
        showsRangeButtons = !fits && slotsWithArrows >= 1
        usesBrowserShortcut = !fits && !showsRangeButtons
        badgeDiameter = fits ? 28 : 24
        let visibleCount = fits ? count : showsRangeButtons ? min(7, slotsWithArrows) : min(1, slots)
        let selected = min(max(0, selectedIndex), max(0, count - 1))
        let start = min(max(0, selected - (visibleCount - 1) / 2), count - visibleCount)
        visibleRange = start..<(start + visibleCount)
        previousIndex = showsRangeButtons && start > 0 ? max(0, selected - visibleCount) : nil
        nextIndex = showsRangeButtons && visibleRange.upperBound < count ? min(count - 1, selected + visibleCount) : nil
    }
}

struct ContentView: View {
    @EnvironmentObject private var store: NotesStore
    private let workbookID: UUID?
    private let showWorkbooks: (() -> Void)?
    @StateObject private var presentation: EditorPresentation
    @StateObject private var siblingDragSession = SiblingDragSession()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    #if os(macOS)
    @Environment(\.workspaceDiagnosticControls) private var diagnosticControls
    #endif
    @AppStorage("workspaceTheme") private var workspaceTheme = "classic"
    @AppStorage("pageNavigationMode") private var pageNavigationMode = PageNavigationMode.hover
    @ViewState private var nameRequest: NameRequest?
    @ViewState private var templateRequest: PageTemplateRequest?
    @ViewState private var showImporter = false
    @ViewState private var backupFolderDestination: BackupDestination?
    @ViewState private var backupCleanupDestination: BackupDestination?
    @ViewState private var showExporter = false
    @ViewState private var exportDocument = BackupDocument()
    @ViewState private var showSettings = false
    @ViewState private var showNotebookDefaults = false
    @ViewState private var showFloatingToolbarCustomization = false
    @ViewState private var showRecovery = false
    @ViewState private var showEmptyTrash = false
    @ViewState private var showVersionHistory = false
    @ViewState private var columnVisibility: NavigationSplitViewVisibility = .all
    @ViewState private var previousColumns: NavigationSplitViewVisibility = .all
    @ViewState private var navigationLeadingInset: CGFloat = 0
    #if os(macOS)
    @ViewState private var floatingSidebarVisible = true
    @ViewState private var floatingSidebarWidth: CGFloat = 220
    @GestureState private var floatingSidebarDrag: CGFloat = 0
    #endif
    @ViewState private var showPageBrowser = false
    @ViewState private var browserSelection: UUID?
    @ViewState private var scopedBrowserQuery = ""
    @ViewState private var expandedFolderIDs: Set<UUID> = []
    @ViewState private var showZoomPopover = false
    @ViewState private var draggingZoomSlider = false
    @ViewState private var editingZoomPercentage = false
    @ViewState private var navigationHovered = false
    @ViewState private var navigationOpened = false
    @ViewState private var scopedFolderID: UUID?
    @ViewState private var scopedSheetID: UUID?
    @ViewState private var scopedFilter = LibraryFilter.all
    @ViewState private var scopedSearch = ""
    @ViewState private var restoredWorkbook = false
    @FocusState private var searchFocused: Bool

    @MainActor
    init(presentation: EditorPresentation? = nil, workbookID: UUID? = nil, showWorkbooks: (() -> Void)? = nil) {
        self.workbookID = workbookID
        self.showWorkbooks = showWorkbooks
        #if os(macOS)
        _presentation = StateObject(wrappedValue: presentation ?? EditorPresentation(floatsWorkbookPanes: workbookID != nil))
        #else
        _presentation = StateObject(wrappedValue: presentation ?? EditorPresentation())
        #endif
    }

    private var workbook: NoteNode? { workbookID.flatMap(store.library.node(id:)) }

    private var folderID: UUID? {
        get { workbookID == nil ? store.folderID : scopedFolderID }
        nonmutating set {
            if workbookID == nil { store.folderID = newValue }
            else { scopedFolderID = newValue }
        }
    }

    private var sheetID: UUID? {
        get { workbookID == nil ? store.sheetID : scopedSheetID }
        nonmutating set {
            if let workbookID {
                scopedSheetID = newValue
                if let newValue { store.rememberWorkspacePage(newValue, for: workbookID) }
            } else { store.sheetID = newValue }
        }
    }

    private var filter: LibraryFilter {
        get { workbookID == nil ? store.filter : scopedFilter }
        nonmutating set {
            if workbookID == nil { store.filter = newValue }
            else { scopedFilter = newValue }
        }
    }

    private var search: String {
        get { workbookID == nil ? store.search : scopedSearch }
        nonmutating set {
            if workbookID == nil { store.search = newValue }
            else { scopedSearch = newValue }
        }
    }

    private var selectedSheet: NoteNode? { sheetID.flatMap(store.library.node(id:)) }

    private var hasSearchQuery: Bool { !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var searchingWorkbook: Bool { workbookID != nil && hasSearchQuery }

    private var visibleSheets: [NoteNode] {
        store.visibleSheets(filter: filter, search: workbookID == nil ? search : "", folderID: folderID, in: workbookID)
    }

    private var browserQuery: String {
        get { workbookID == nil ? search : scopedBrowserQuery }
        nonmutating set {
            if workbookID == nil { search = newValue }
            else { scopedBrowserQuery = newValue }
        }
    }

    private var hasBrowserQuery: Bool { !browserQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var browserSheets: [NoteNode] {
        store.visibleSheets(filter: filter, search: browserQuery, folderID: folderID, in: workbookID)
    }

    private var canReorderSiblings: Bool { store.canReorderSiblings(filter: filter, search: search) }

    private func workbookWorkspace(inBrowser: Bool = false) -> WorkbookWorkspaceActions? {
        workbookID.map { id in
            WorkbookWorkspaceActions(workbookID: id,
                reorderScope: { (filter, inBrowser && hasBrowserQuery ? browserQuery : search) },
                addPage: createPage(in:using:), move: move)
        }
    }

    private var workspaceNavigation: some View {
        let sheet = selectedSheet
        let zoom = sheet.map { presentation.zoomSession(for: $0.id, in: store) }
        return Group {
            #if os(macOS)
            if presentation.floatsWorkbookPanes {
                floatingWorkspace(sheet: sheet, zoom: zoom)
            } else {
                splitWorkspace(sheet: sheet, zoom: zoom)
            }
            #else
            splitWorkspace(sheet: sheet, zoom: zoom)
            #endif
        }
        .onChange(of: usesHoverNavigation) { _, _ in
            navigationHovered = false
            navigationOpened = false
        }
        .environmentObject(presentation)
        .environmentObject(siblingDragSession)
        #if os(macOS)
        .modifier(NotebookExportPresenter())
        #endif
        .tint(WorkspaceTheme(preferenceValue: workspaceTheme).accent(isDark: colorScheme == .dark))
        #if !os(macOS)
        .onChange(of: presentation.fullPage) { _, fullPage in
            if fullPage { previousColumns = columnVisibility; columnVisibility = .detailOnly }
            else { columnVisibility = previousColumns }
        }
        #endif
        .onChange(of: selectedSheet?.id) { _, selectedID in
            showZoomPopover = false
            draggingZoomSlider = false
            editingZoomPercentage = false
            if selectedID == nil {
                presentation.fullPage = false
                presentation.closePageZoom()
                if presentation.floatsWorkbookPanes {
                    presentation.floatingTopClearance = 0
                    presentation.floatingAttachmentClearance = 0
                }
            }
        }
        .onChange(of: search) { _, _ in
            if workbookID == nil { reconcilePageSelection() }
        }
        .onChange(of: visibleSheets.map(\.id)) { _, _ in reconcilePageSelection() }
        .onChange(of: showPageBrowser) { _, open in
            if !open { scopedBrowserQuery = "" }
        }
        .onChange(of: sheetID ?? folderID, initial: true) { _, id in
            if let id { expandedFolderIDs.formUnion(store.workspaceFolderPath(for: id)) }
        }
        .onAppear(perform: restoreWorkbookSelection)
        .onChange(of: store.workspaceCacheClearGeneration) { _, _ in
            if workbookID == nil { resetNavigationChrome() }
        }
        #if os(macOS)
        // The unified title bar owns the native Close, Minimize and Zoom buttons.
        // Full Page hides notebook actions while keeping that title bar in a window.
        .toolbar(presentation.fullPage && !presentation.nativeFullScreen ? .visible : .automatic, for: .windowToolbar)
        #else
        .toolbar(presentation.fullPage ? .hidden : .visible, for: .navigationBar)
        #endif
    }

    @ViewBuilder
    private func workspacePage(_ sheet: NoteNode?, zoom: PageZoomSession?) -> some View {
        if let sheet, let zoom {
            SheetDetail(sheetID: sheet.id, zoomSession: zoom).id(sheet.id)
        } else {
            ContentUnavailableView {
                Label(emptyPageTitle, systemImage: filter == .trash ? "trash" : "square.and.pencil")
            } description: {
                Text(emptyPageDescription)
            }
            #if os(macOS)
            .background {
                if let diagnosticControls {
                    WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: "workspace-empty-page",
                                                   value: emptyPageTitle)
                }
            }
            #endif
        }
    }

    private func splitWorkspace(sheet: NoteNode?, zoom: PageZoomSession?) -> some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar.navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 310)
                #if os(macOS)
                .toolbar(removing: presentation.fullPage ? .sidebarToggle : nil)
                #endif
        } detail: {
            // A stable container owns the legacy split observer above the sheet identity.
            VStack(spacing: 0) {
                ZStack {
                    workspacePage(sheet, zoom: zoom)
                        #if os(macOS)
                        .environment(\.showsPageNavigationScrollerBacking, usesHoverNavigation && navigationIsRevealed)
                        #endif
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if showsPinnedNavigation {
                    Color.clear.frame(height: Self.carouselHeight)
                        #if os(macOS)
                        .background {
                            if let diagnosticControls {
                                WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: "page-navigation-reservation")
                            }
                        }
                        #endif
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .overlay(alignment: .bottom) {
                bottomPageNavigation(zoom: zoom)
                    #if os(macOS)
                    .padding(.bottom, usesHoverNavigation ? presentation.pageScrollerClearance : 0)
                    #endif
            }
            #if os(macOS)
            .padding(.leading, navigationLeadingInset)
            .background {
                WorkspaceNavigationChrome(fullPage: presentation.fullPage, sheetsVisible: presentation.sheetsVisible,
                    onLeadingInsetChange: { navigationLeadingInset = $0 })
            }
            .background {
                FullScreenWindowObserver(presentation: presentation)
                    .frame(width: 0, height: 0).allowsHitTesting(false)
            }
            #endif
        }
        #if os(macOS)
        .background(alignment: .bottom) {
            if usesHoverNavigation {
                PageNavigationHoverRegion(revealHeight: Self.navigationHandleHeight,
                                          onHover: navigationHoverChanged)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.carouselHeight)
                    .padding(.bottom, presentation.pageScrollerClearance)
            }
        }
        #else
        .modifier(PageNavigationHoverRegion(enabled: usesHoverNavigation, revealHeight: 16,
                                            carouselHeight: Self.carouselHeight, onHover: navigationHoverChanged))
        #endif
    }

    #if os(macOS)
    private static let floatingGutter: CGFloat = 11
    private static let sidebarWidthRange: ClosedRange<CGFloat> = 190...310

    private func boundedSidebarWidth(_ proposed: CGFloat) -> CGFloat {
        min(Self.sidebarWidthRange.upperBound, max(Self.sidebarWidthRange.lowerBound, proposed))
    }

    private var liveFloatingSidebarWidth: CGFloat {
        boundedSidebarWidth(floatingSidebarWidth + floatingSidebarDrag)
    }

    private var showsFloatingSidebar: Bool { floatingSidebarVisible && !presentation.fullPage }

    private func floatingWorkspace(sheet: NoteNode?, zoom: PageZoomSession?) -> some View {
        let gutter = Self.floatingGutter
        let leading = showsFloatingSidebar ? liveFloatingSidebarWidth + gutter * 2 : 0
        let bottomLift = presentation.pageScrollerClearance + gutter
        // Leave room to scroll the end of the page above a bar without
        // subtracting the bar or sidebar from the native drawing viewport.
        let navigationClearance = presentation.sheetsVisible && sheet != nil ? Self.carouselHeight + bottomLift + gutter : 0
        return ZStack {
            workspacePage(sheet, zoom: zoom)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { WorkspaceScenery().ignoresSafeArea(edges: .top).allowsHitTesting(false) }
                .environment(\.floatingPageInsets,
                    EdgeInsets(top: presentation.floatingTopClearance, leading: leading,
                               bottom: navigationClearance + presentation.floatingAttachmentClearance, trailing: 0))
        }
        .overlay(alignment: .topLeading) {
            if showsFloatingSidebar {
                sidebar
                    .frame(width: leading)
                    .overlay(alignment: .trailing) { sidebarResizeHandle.padding(.trailing, gutter - 4) }
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            bottomPageNavigation(zoom: zoom)
                .padding(.leading, leading)
                .padding(.bottom, bottomLift)
        }
        .background(alignment: .bottomTrailing) {
            if usesHoverNavigation {
                PageNavigationHoverRegion(revealHeight: Self.navigationHandleHeight + gutter,
                                          onHover: navigationHoverChanged)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.carouselHeight + gutter)
                    .padding(.leading, leading)
                    .padding(.bottom, presentation.pageScrollerClearance)
            }
        }
        .background {
            FullScreenWindowObserver(presentation: presentation)
                .frame(width: 0, height: 0).allowsHitTesting(false)
        }
        .onChange(of: leading, initial: true) { _, value in
            if presentation.floatingLeadingClearance != value { presentation.floatingLeadingClearance = value }
        }
        .onChange(of: max(gutter, navigationClearance), initial: true) { _, value in
            if presentation.floatingBottomClearance != value { presentation.floatingBottomClearance = value }
        }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .navigationTitle(sheet.map { store.sheetHeading($0.id) } ?? workbook?.title ?? "iNotes")
        #if INOTES_STORAGE_QA
        .navigationSubtitle("Storage QA 1 · Separate copy")
        #endif
    }

    private var sidebarResizeHandle: some View {
        Color.clear
            .frame(width: 8)
            .padding(.vertical, Self.floatingGutter + 18)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .updating($floatingSidebarDrag) { value, offset, _ in offset = value.translation.width }
                .onEnded { value in
                    floatingSidebarWidth = boundedSidebarWidth(floatingSidebarWidth + value.translation.width)
                })
            .onHover { hovering in
                if hovering { NSCursor.resizeLeftRight.set() }
            }
            .accessibilityLabel("Sidebar width")
            .accessibilityValue("\(Int(liveFloatingSidebarWidth)) points")
            .accessibilityAdjustableAction { direction in
                if direction == .increment { floatingSidebarWidth = boundedSidebarWidth(floatingSidebarWidth + 12) }
                if direction == .decrement { floatingSidebarWidth = boundedSidebarWidth(floatingSidebarWidth - 12) }
            }
    }

    private func toggleFloatingSidebar() {
        withAnimation(.easeInOut(duration: 0.2)) { floatingSidebarVisible.toggle() }
    }
    #endif

    private var workspaceWithToolbar: some View {
        workspaceNavigation
        .toolbar {
            if !presentation.fullPage {
                #if os(macOS)
                if presentation.floatsWorkbookPanes {
                    ToolbarItem(placement: .navigation) {
                        let title = floatingSidebarVisible ? "Hide Sidebar" : "Show Sidebar"
                        Button(action: toggleFloatingSidebar) { Label(title, systemImage: "sidebar.leading") }
                            .keyboardShortcut("s", modifiers: [.command, .option])
                            .help(title)
                            .accessibilityIdentifier("workspace-toggle-sidebar")
                    }
                }
                #endif
                ToolbarItemGroup(placement: .primaryAction) {
                    if let showWorkbooks {
                        Button(action: showWorkbooks) { Label("Workbooks", systemImage: "books.vertical") }
                            .help("Open the workbook chooser")
                    }
                    LibrarySaveButton(store: store, placement: .workspace)
                    Button(action: clearWorkspaceSelection) {
                        Label("Clear last-page cache", systemImage: "arrow.counterclockwise.square")
                    }
                    .help("Forget the last open page and return to the empty workspace")
                    .accessibilityIdentifier("clear-workspace-cache")
                    #if os(macOS)
                    .background {
                        if let diagnosticControls {
                            WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: "clear-workspace-cache",
                                                           action: clearWorkspaceSelection)
                        }
                    }
                    #endif
                    Button { presentation.toggleSheets() } label: {
                        Label(presentation.sheetsVisible ? "Hide page navigation" : "Show page navigation", systemImage: "ellipsis.rectangle")
                    }.help(presentation.sheetsVisible ? "Hide page navigation" : "Show page navigation")
                    AppearanceMenu(showPageNavigation: { presentation.sheetsVisible = true })
                    Menu {
                        if workbookID == nil {
                            Button("New workbook", systemImage: "books.vertical") { nameRequest = NameRequest(kind: .workbook) }
                        }
                        if let folder = store.folders.first(where: { $0.id == (folderID ?? workbookID) }) {
                            Button(folder.kind == .workbook ? "New chapter" : "New topic", systemImage: "folder.badge.plus") {
                                nameRequest = NameRequest(kind: folder.kind == .workbook ? .chapter : .topic, parent: folder.id)
                            }
                            if folder.kind == .workbook {
                                Button("Workbook page template…") { templateRequest = .manage(workbookID: folder.id) }
                            } else {
                                Menu("New page from template") { NewPageTemplateButtons(parentID: folder.id) }
                            }
                        }
                        Button("Manage saved templates…") { templateRequest = .manage(workbookID: nil) }
                    } label: { Label("Folders and page templates", systemImage: "folder.badge.plus") }
                    .help("Create folders or manage saved page templates")
                    Menu {
                        if workbookID != nil {
                            Button("Version History…", systemImage: "clock.arrow.circlepath") { showVersionHistory = true }
                            Divider()
                        }
                        ForEach([BackupDestination.iCloudDrive, .googleDrive]) { destination in
                            Menu {
                                Button(store.backupFolder(for: destination) == nil ? "Connect folder…" : "Change folder…") { chooseBackupFolder(destination) }
                                if store.backupFolder(for: destination) != nil {
                                    Button("Back up now") { store.backupNow(to: destination, workbookID: workbookID) }
                                    Button("Review older backups…") { backupCleanupDestination = destination }
                                    Button("Disconnect folder") { store.disconnectBackup(destination) }
                                }
                            } label: { Label(destination.title, systemImage: destination.symbol) }
                        }
                        Divider()
                        if let workbookID {
                            Button("Export workbook archive…") { exportWorkbook(workbookID) }
                        }
                        Button("Export library backup…") { exportLibrary() }
                        Button("Import library backup…") { backupFolderDestination = nil; showImporter = true }
                        Divider()
                        if store.recoveryAvailable {
                            Button("Recover previous local version…") { showRecovery = true }
                        }
                        Button("About storage & backups") { showSettings = true }
                    } label: {
                        Label("Automatic backups", systemImage: BackupDestination.allCases.contains(where: { store.backupFolder(for: $0) != nil }) ? "externaldrive.badge.checkmark" : "externaldrive")
                    }
                    .help("Version History, folder backups and portable archives")
                }
            }
        }
    }

    var body: some View {
        workspaceWithToolbar
        .sheet(item: $nameRequest) { request in
            NameDialog(request: request) { title in
                if let id = request.renameID { store.rename(id, to: title) }
                else { createFolder(request.kind, title: title, parent: request.parent) }
            }
        }
        .sheet(isPresented: $showSettings) { StorageInfoView() }
        .sheet(isPresented: $showNotebookDefaults) { NotebookDefaultsView(store: store) }
        .sheet(item: $templateRequest) { request in
            switch request {
            case let .save(pageID):
                SavePageTemplateSheet(pageID: pageID, suggestedName: store.library.node(id: pageID)?.title ?? "")
            case let .manage(workbookID):
                SavedPageTemplatesSheet(workbookID: workbookID)
            }
        }
        .environment(\.showPageTemplates, { templateRequest = $0 })
        .environment(\.workbookWorkspace, workbookWorkspace())
        .environment(\.openNotebookDefaults, { showNotebookDefaults = true })
        .sheet(isPresented: $showFloatingToolbarCustomization) { FloatingToolbarCustomization() }
        .environment(\.customizeFloatingToolbar, { showFloatingToolbarCustomization = true })
        .sheet(item: $backupCleanupDestination) { destination in
            BackupCleanupView(destination: destination)
        }
        .sheet(isPresented: $showVersionHistory) {
            if let workbookID { WorkbookHistoryView(store: store, workbookID: workbookID, pageID: sheetID) }
        }
        .confirmationDialog("Restore the previous local version?", isPresented: $showRecovery, titleVisibility: .visible) {
            Button("Restore Previous Version") { store.recoverPreviousVersion() }
        } message: { Text("The damaged library will be preserved in a separate file before the previous version is restored.") }
        .confirmationDialog("Permanently empty Trash?", isPresented: $showEmptyTrash, titleVisibility: .visible) {
            Button("Empty Trash", role: .destructive) { store.emptyTrash(in: workbookID) }
        } message: { Text(workbookID == nil ? "Deleted folders, pages, and their attachments will be removed from this library." : "Deleted folders, pages, and their attachments will be removed from this workbook.") }
        .alert("iNotes needs your attention", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: backupFolderDestination == nil ? [.iNotesArchive, .json] : [.folder], allowsMultipleSelection: false, onCompletion: handleFileImport)
        .fileExporter(isPresented: $showExporter, document: exportDocument, contentType: .iNotesArchive, defaultFilename: "iNotes Backup") { result in
            if case .failure(let error) = result { store.errorMessage = error.localizedDescription }
        }
        .focusedSceneValue(\.workbookWindowCommands,
                           WorkbookWindowCommands(addPage: pageCreationParent == nil ? nil : newSheet,
                                                  focusSearch: focusWorkbookSearch))
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        defer { backupFolderDestination = nil }
        do {
            guard let url = try result.get().first else { return }
            if let destination = backupFolderDestination {
                store.rememberBackupFolder(url, for: destination)
                return
            }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            store.importArchive(try LibraryArchive.read(from: url), selectInLegacyWorkspace: workbookID == nil)
        } catch {
            if (error as NSError).code != NSUserCancelledError { store.errorMessage = error.localizedDescription }
        }
    }

    private var sidebarSecondary: AnyShapeStyle {
        WorkspaceTheme(preferenceValue: workspaceTheme).sidebarSecondary(isDark: colorScheme == .dark)
    }

    private var sidebarSurfaces: (well: Color, card: Color) {
        let dark = colorScheme == .dark
        let theme = WorkspaceTheme(preferenceValue: workspaceTheme)
        let card = theme == .classic ? Color(hex: dark ? "#282C33" : "#FAFBFD") : theme.surface(isDark: dark)
        return (Color(hex: dark ? "#17191D" : "#E5E9F0"), card)
    }

    private var solidPanel: Color {
        WorkspaceTheme(preferenceValue: workspaceTheme).solidPanelColor(isDark: colorScheme == .dark)
    }

    private var sidebar: some View {
        let panel = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let surfaces = sidebarSurfaces
        return VStack(spacing: 0) {
            searchField(focused: true)
            List {
                Section {
                    ForEach(LibraryFilter.allCases, id: \.self) { choice in
                        Button {
                            folderID = nil; filter = choice; search = ""
                            sheetID = visibleSheets.first?.id
                        } label: {
                            HStack {
                                Label(choice.rawValue, systemImage: choice == .all ? "square.stack" : choice == .favorites ? "star" : "trash")
                                Spacer()
                                if folderID == nil && filter == choice { Circle().fill(Color.accentColor).frame(width: 6, height: 6) }
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).padding(.vertical, 4)
                    }
                }
                sidebarContents
            }.listStyle(.sidebar).scrollContentBackground(.hidden)
                .transaction { SiblingReorderAnimation.apply(to: &$0, for: .chapter) }
            sidebarStorageStatus
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(panel)
        .background {
            let fallback = ZStack {
                surfaces.card
                if !reduceTransparency { Rectangle().fill(.regularMaterial).opacity(0.22) }
                WorkspaceScenery(readableSidebar: true)
            }.clipShape(panel)
            if presentation.floatsWorkbookPanes {
                Color.clear.floatingWorkspaceGlass(in: panel, tint: solidPanel) { fallback }
                    .allowsHitTesting(false)
            } else { fallback }
        }
        .overlay {
            panel.strokeBorder(Color.primary.opacity(colorSchemeContrast == .increased ? 0.42 : 0.15), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.36 : 0.12), radius: 5, x: 0, y: 2)
        #if os(macOS)
        .background {
            if let diagnosticControls {
                WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: "workspace-sidebar-panel")
            }
        }
        #endif
        .padding(11)
        .background { if !presentation.floatsWorkbookPanes { surfaces.well } }
        #if os(macOS)
        .background {
            if let diagnosticControls {
                WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: "workspace-sidebar-well")
            }
        }
        #endif
        .navigationTitle(workbook?.title ?? "iNotes")
    }

    @ViewBuilder private var sidebarContents: some View {
        if searchingWorkbook {
            let matches = store.navigationSearch(search, filter: filter, in: workbookID)
            Section {
                ForEach(matches) { node in
                    if node.kind == .sheet { sidebarPageRow(node, fromSearch: true) }
                    else if node.isTrashed { trashedFolderRow(node) }
                    else { navigationFolderRow(node) }
                }
                if matches.isEmpty { Text("No matching names or tags").font(.caption).foregroundStyle(sidebarSecondary) }
            } header: {
                Text("Search results").foregroundStyle(sidebarSecondary)
            }
        } else {
            if hasSearchQuery || filter != .all {
                let pages = visibleSheets
                Section {
                    ForEach(pages) { sidebarPageRow($0, fromSearch: false) }
                    if pages.isEmpty {
                        Text(filter == .trash ? "Trash is empty" : "No matching pages")
                            .font(.caption).foregroundStyle(sidebarSecondary)
                    }
                } header: {
                    Text(search.isEmpty ? filter.rawValue : "SEARCH RESULTS").foregroundStyle(sidebarSecondary)
                }
            }
            Section {
                if let workbook { folderRow(workbook) }
                else if workbookID == nil {
                    ForEach(store.children(nil)) { root in folderRow(root) }
                    Button { nameRequest = NameRequest(kind: .workbook) } label: { Label("New workbook", systemImage: "plus") }
                        .buttonStyle(.plain).foregroundStyle(sidebarSecondary).padding(.vertical, 5)
                }
            } header: {
                Text(workbookID == nil ? "NOTEBOOK HIERARCHY" : "Chapters and topics").foregroundStyle(sidebarSecondary)
            }
            if filter == .trash {
                let deleted = scopedTrash
                Section {
                    ForEach(deleted.filter { $0.kind != .sheet && parentIsVisible($0) }) { trashedFolderRow($0) }
                } header: {
                    Text("Deleted folders").foregroundStyle(sidebarSecondary)
                }
                Button("Empty Trash…", role: .destructive) { showEmptyTrash = true }
                    .disabled(deleted.isEmpty)
            }
        }
    }

    private func sidebarPageRow(_ sheet: NoteNode, fromSearch: Bool) -> some View {
        let unsaved = store.showsUnsavedIndicator(for: sheet.id)
        let choose = {
            if fromSearch {
                if filter == .all { folderID = sheet.parentID }
                search = ""
                searchFocused = false
            }
            sheetID = sheet.id
            showPageBrowser = false
        }
        return Button(action: choose) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    if fromSearch { Image(systemName: sheet.kind.symbol).accessibilityHidden(true) }
                    Text(sheet.displayTitle).lineLimit(2)
                    Spacer(minLength: 4)
                    if sheetID == sheet.id { Image(systemName: "checkmark").font(.caption.weight(.semibold)) }
                }
                Text(store.breadcrumb(sheet.parentID)).font(.caption2).foregroundStyle(sidebarSecondary).lineLimit(2)
            }
            .padding(.trailing, 11)
            .overlay(alignment: .trailing) {
                if unsaved { UnsavedDot(nodeID: sheet.id, location: "result") }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(unsaved ? "Unsaved changes" : "")
        .contextMenu { pageActions(sheet) }
        #if os(macOS)
        .background {
            if fromSearch, let diagnosticControls {
                WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: "navigation-search-result-\(sheet.id)",
                                                action: choose)
            }
        }
        #endif
    }

    private func navigationFolderRow(_ folder: NoteNode) -> some View {
        let choose = {
            chooseFolder(folder.id)
            expandedFolderIDs.formUnion(store.workspaceFolderPath(for: folder.id))
            searchFocused = false
        }
        return Button(action: choose) {
            Label {
                VStack(alignment: .leading, spacing: 3) {
                    Text(folder.displayTitle).lineLimit(2)
                    if let parent = folder.parentID {
                        Text(store.breadcrumb(parent)).font(.caption2).foregroundStyle(sidebarSecondary).lineLimit(2)
                    }
                }
            } icon: { Image(systemName: folder.kind.symbol) }
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .background {
            if let diagnosticControls {
                WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: "navigation-search-result-\(folder.id)",
                                                action: choose)
            }
        }
        #endif
    }

    private func trashedFolderRow(_ node: NoteNode) -> some View {
        let unsaved = store.showsUnsavedIndicator(for: node.id)
        return HStack {
            Label {
                Text(node.title)
            } icon: {
                Image(systemName: node.kind.symbol).overlay(alignment: .topTrailing) {
                    if unsaved { UnsavedDot(nodeID: node.id, location: "trash-folder").offset(x: 3, y: -2) }
                }
            }
            .accessibilityValue(unsaved ? "Unsaved changes" : "")
            Spacer()
            Button("Restore") { store.restore(node.id) }.buttonStyle(.borderless)
        }
    }

    private var sidebarStorageStatus: some View {
        let destinations = BackupDestination.allCases.filter { store.backupFolder(for: $0) != nil }
        return VStack(alignment: .leading, spacing: 5) {
            Label(store.displayedSaveStatus, systemImage: store.hasUnsavedChanges ? "circle.dotted" : "checkmark.circle")
                .font(.caption).foregroundStyle(store.hasUnsavedChanges ? AnyShapeStyle(Color.orange) : sidebarSecondary)
            if store.storageUsage.lowSpace || store.deviceHistoryWarning != nil {
                Button { showSettings = true } label: {
                    Label(store.storageUsage.lowSpace ? "Low disk space" : "Check version history",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.bold()).foregroundStyle(.orange)
                }.buttonStyle(.plain)
            }
            if !destinations.isEmpty { Divider() }
            ForEach(destinations) { destination in
                VStack(alignment: .leading, spacing: 2) {
                    if let last = store.lastBackup(for: destination) {
                        Text("\(destination.title): \(last, style: .relative) ago")
                    } else { Text("\(destination.title): backup pending") }
                    Text(store.backupStatus(for: destination)).lineLimit(2)
                }
                .font(.caption2).foregroundStyle(sidebarSecondary)
                .help(store.backupStatus(for: destination))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05), in: RoundedRectangle(cornerRadius: 10))
        .padding([.horizontal, .bottom], 9)
    }

    private var scopedTrash: [NoteNode] {
        let ids = workbookID.map { store.library.subtreeIDs(rootID: $0) }
        return store.library.nodes.filter { $0.isTrashed && (ids?.contains($0.id) ?? true) }
    }

    private func parentIsVisible(_ node: NoteNode) -> Bool {
        guard let parent = store.library.node(id: node.parentID ?? UUID()) else { return true }
        return !parent.isTrashed
    }

    private func folderRow(_ node: NoteNode) -> some View {
        FolderTreeRow(node: node, expandedFolderIDs: $expandedFolderIDs, selectedFolderID: folderID,
                      choose: chooseFolder, request: { nameRequest = $0 })
    }

    private func searchField(focused: Bool) -> some View {
        let label = workbookID == nil ? "Search all notes" : focused ? "Search workbook" : "Search page contents"
        let hint = workbookID != nil && focused ? "Search workbook, chapter and topic names or page tags" : label
        let identifier = focused ? "workspace-search" : "browse-pages-search"
        let binding = focused ? Binding(get: { search }, set: { search = $0 })
            : Binding(get: { browserQuery }, set: { browserQuery = $0 })
        return HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            if focused {
                TextField(label, text: binding).textFieldStyle(.plain).focused($searchFocused)
                    .accessibilityLabel(label).accessibilityHint(hint).help(hint)
                    .accessibilityIdentifier(identifier)
            } else {
                TextField(label, text: binding).textFieldStyle(.plain)
                    .accessibilityLabel(label).accessibilityIdentifier(identifier)
            }
            if !binding.wrappedValue.isEmpty {
                Button { binding.wrappedValue = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05), in: RoundedRectangle(cornerRadius: 10))
        #if os(macOS)
        .background {
            if let diagnosticControls {
                WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: identifier, value: binding.wrappedValue,
                                                setText: { binding.wrappedValue = $0 })
            }
        }
        #endif
        .padding(.horizontal, 9).padding(.top, 9).padding(.bottom, 4)
    }

    private static let carouselHeight: CGFloat = 50
    #if os(macOS)
    private static let navigationHandleHeight: CGFloat = 16
    #else
    private static let navigationHandleHeight: CGFloat = 44
    #endif

    private var usesHoverNavigation: Bool {
        presentation.sheetsVisible && pageNavigationMode == .hover && selectedSheet != nil
    }

    private var showsPinnedNavigation: Bool {
        selectedSheet == nil || (presentation.sheetsVisible && pageNavigationMode == .pinned)
    }

    private var navigationIsRevealed: Bool {
        navigationHovered || navigationOpened || showPageBrowser || showZoomPopover || draggingZoomSlider || editingZoomPercentage
    }

    private func navigationHoverChanged(_ inside: Bool) {
        navigationHovered = inside
        if !inside { navigationOpened = false }
    }

    private func toggleNavigationHandle() {
        if navigationIsRevealed {
            navigationHovered = false
            navigationOpened = false
            showPageBrowser = false
            showZoomPopover = false
            editingZoomPercentage = false
        } else {
            navigationOpened = true
        }
    }

    private func toggleNavigationPin() {
        presentation.sheetsVisible = true
        pageNavigationMode = pageNavigationMode == .hover ? .pinned : .hover
    }

    /// Keep the browser button's popover anchor in the same subtree when a
    /// search inside the popover changes the selection to or from an empty page.
    private func bottomPageNavigation(zoom: PageZoomSession?) -> some View {
        ZStack(alignment: .bottom) {
            if showsPinnedNavigation || (usesHoverNavigation && navigationIsRevealed) {
                pageCarousel(zoom: zoom)
            }
            if usesHoverNavigation {
                Button(action: toggleNavigationHandle) {
                    Group {
                        if navigationIsRevealed {
                            Image(systemName: "chevron.down")
                        } else {
                            Capsule().fill(.secondary).frame(width: 28, height: 3)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background {
                                    if presentation.floatsWorkbookPanes {
                                        Color.clear.floatingWorkspaceGlass(in: Capsule(), tint: solidPanel) {
                                            Capsule().fill(.regularMaterial)
                                        }.allowsHitTesting(false)
                                    } else { Capsule().fill(.regularMaterial) }
                                }
                        }
                    }
                        .frame(width: navigationIsRevealed ? 36 : 56,
                               height: navigationIsRevealed ? 44 : Self.navigationHandleHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(navigationIsRevealed ? "Collapse page navigation" : "Reveal page navigation")
                .accessibilityLabel(navigationIsRevealed ? "Collapse page navigation" : "Reveal page navigation")
                .accessibilityValue(navigationIsRevealed ? "Expanded" : "Collapsed")
                .accessibilityIdentifier("page-navigation-handle")
                #if os(macOS)
                .background {
                    if let diagnosticControls {
                        WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: "page-navigation-handle",
                            value: navigationIsRevealed ? "Expanded" : "Collapsed", action: toggleNavigationHandle)
                    }
                }
                #endif
                .frame(maxWidth: .infinity, alignment: navigationIsRevealed ? .trailing : .center)
                .padding(.horizontal, navigationIsRevealed ? 8 : 0)
                .padding(.vertical, navigationIsRevealed ? 3 : 0)
            }
        }
    }

    private func pageCarousel(zoom: PageZoomSession?) -> some View {
        let sheets = carouselSheets
        let addPage = { newSheet() }
        let canAddPage = pageCreationParent != nil
        return GeometryReader { geometry in
            // Keep room for page dots and the slider's draggable track once
            // the two zoom buttons have their own pointer or touch targets.
            let widthWithoutZoomButtons = geometry.size.width - PageZoomSlider.stepButtonsWidth
            #if os(iOS)
            let compactZoom = widthWithoutZoomButtons < (usesHoverNavigation ? 500 : 462)
            let trackGroupWidth: CGFloat = 254
            #else
            let compactZoom = widthWithoutZoomButtons < (usesHoverNavigation ? 452 : 414)
            let trackGroupWidth = min(254, max(200, widthWithoutZoomButtons * 0.26))
            #endif
            let zoomWidth: CGFloat = zoom == nil ? 0 : compactZoom ? 72 : trackGroupWidth + PageZoomSlider.stepButtonsWidth
            let pageWidth = geometry.size.width - (usesHoverNavigation ? 168 : 128) - zoomWidth - (zoom == nil ? 0 : 4)
            let strip = PageStripLayout(count: sheets.count, selectedIndex: sheets.firstIndex { $0.id == sheetID } ?? 0,
                                       availableWidth: pageWidth, largestNumber: sheets.lazy.compactMap(\.sheetNumber).max() ?? 1)
            let browserShowsUnsaved = strip.visibleRange.isEmpty && sheetID.map { store.showsUnsavedIndicator(for: $0) } == true
            HStack(spacing: 4) {
                Button(action: togglePageBrowser) {
                    Image(systemName: "square.grid.2x2")
                        .overlay(alignment: .topTrailing) {
                            if browserShowsUnsaved, let id = sheetID {
                                UnsavedDot(nodeID: id, location: "browser-button").offset(x: 3, y: -2)
                            }
                        }
                        .frame(width: 36, height: 44)
                }.buttonStyle(.plain)
                    .help("Browse and organize pages")
                    .accessibilityLabel("Browse and organize pages")
                    .accessibilityValue(browserShowsUnsaved ? "Current page has unsaved changes" : "")
                    .accessibilityIdentifier("page-browser-button")
                    #if os(macOS)
                    .background {
                        if let diagnosticControls {
                            WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: "page-browser-button",
                                value: showPageBrowser ? "open" : "closed", action: togglePageBrowser)
                        }
                    }
                    #endif
                    .popover(isPresented: $showPageBrowser) {
                        sheetList.frame(minWidth: 300, idealWidth: 360, maxWidth: 440,
                                        minHeight: 320, idealHeight: 480, maxHeight: 600)
                            .presentationCompactAdaptation(.sheet)
                    }
                Spacer(minLength: 0)
                if !strip.visibleRange.isEmpty {
                    HStack(spacing: 0) {
                        if strip.showsRangeButtons {
                            pageRangeButton(forward: false, destination: strip.previousIndex.map { sheets[$0] })
                        }
                        ForEach(sheets[strip.visibleRange]) { sheet in
                            pageDot(sheet, layout: strip)
                        }
                        if strip.showsRangeButtons {
                            pageRangeButton(forward: true, destination: strip.nextIndex.map { sheets[$0] })
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Notebook pages")
                    .transaction { SiblingReorderAnimation.apply(to: &$0, for: .sheet) }
                }
                if sheets.isEmpty {
                    Text(filter == .trash ? "Trash is empty" : !search.isEmpty ? "No matching pages" : filter == .favorites ? "No favorite pages" : "No pages here")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Button(action: addPage) {
                    Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).frame(width: 36, height: 44)
                }.buttonStyle(.plain).disabled(!canAddPage)
                    .contextMenu {
                        if let parent = pageCreationParent { NewPageTemplateButtons(parentID: parent) }
                    }
                    .help("Add page (⌘N)").accessibilityLabel("Add page")
                    .accessibilityIdentifier("page-carousel-add")
                    .background {
                        #if os(macOS)
                        if let diagnosticControls {
                            WorkspaceDiagnosticControlProbe(controls: diagnosticControls,
                                identifier: "page-carousel-add", enabled: canAddPage, value: "", action: addPage)
                        }
                        #endif
                    }
                Spacer(minLength: 0)
                if let zoom {
                    PageZoomControls(session: zoom, compact: compactZoom,
                                     showsPopover: $showZoomPopover, draggingSlider: $draggingZoomSlider,
                                     editingPercentage: $editingZoomPercentage)
                        .id(zoom.pageID)
                        .frame(width: zoomWidth)
                }
                Button(action: toggleNavigationPin) {
                    Image(systemName: pageNavigationMode == .pinned ? "pin.fill" : "pin")
                        .frame(width: 36, height: 44)
                }
                .buttonStyle(.plain)
                .help(pageNavigationMode == .pinned ? "Unpin page navigation" : "Pin page navigation")
                .accessibilityLabel(pageNavigationMode == .pinned ? "Unpin page navigation" : "Pin page navigation")
                .accessibilityValue(pageNavigationMode == .pinned ? "Pinned" : "Show on hover")
                .accessibilityIdentifier("page-navigation-pin")
                #if os(macOS)
                .background {
                    if let diagnosticControls {
                        WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: "page-navigation-pin",
                            value: pageNavigationMode.rawValue, action: toggleNavigationPin)
                    }
                }
                #endif
                if usesHoverNavigation {
                    // Reserve the trailing slot for the same keyboard/touch handle
                    // that opened the bar. Its focus survives expansion.
                    Color.clear.frame(width: 36).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
        }
        .frame(height: 44)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background {
            let shape = RoundedRectangle(cornerRadius: workbookID == nil ? 0 : 15, style: .continuous)
            if presentation.floatsWorkbookPanes {
                Color.clear.floatingWorkspaceGlass(in: shape, tint: solidPanel) { shape.fill(pageBarMaterial) }
                    .allowsHitTesting(false)
            } else { shape.fill(pageBarMaterial) }
        }
        .overlay(alignment: .top) {
            if workbookID == nil { Divider() }
            else { RoundedRectangle(cornerRadius: 15).strokeBorder(.quaternary, lineWidth: 1).allowsHitTesting(false) }
        }
        .shadow(color: .black.opacity(presentation.floatsWorkbookPanes ? 0.2 : 0), radius: 5, x: 0, y: 2)
        .padding(.horizontal, presentation.floatsWorkbookPanes ? 11 : workbookID == nil ? 0 : 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("page-carousel")
        .background {
            #if os(macOS)
            if let diagnosticControls {
                WorkspaceDiagnosticControlProbe(controls: diagnosticControls,
                    identifier: "page-carousel", enabled: true, value: "")
            }
            #endif
        }
    }

    private var pageBarMaterial: AnyShapeStyle {
        #if os(macOS)
        if !presentation.floatsWorkbookPanes && usesHoverNavigation && presentation.pageScrollerClearance > 0 {
            return AnyShapeStyle(Color(nsColor: .windowBackgroundColor))
        }
        #endif
        return AnyShapeStyle(.bar)
    }

    private func togglePageBrowser() { showPageBrowser.toggle() }

    private func pageRangeButton(forward: Bool, destination: NoteNode?) -> some View {
        let label = forward ? "Next group of pages" : "Previous group of pages"
        let identifier = forward ? "page-range-next" : "page-range-previous"
        return Button {
            if let destination { sheetID = destination.id; showPageBrowser = false }
        } label: {
            Image(systemName: forward ? "chevron.forward.2" : "chevron.backward.2")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: PageStripLayout.targetSize, height: PageStripLayout.targetSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(destination == nil)
        .help(destination?.numberedPageTitle.map { "\(label) · \($0)" } ?? label)
        .accessibilityLabel(label)
        .accessibilityValue(destination?.numberedPageTitle ?? "")
        .accessibilityIdentifier(identifier)
        #if os(macOS)
        .background {
            if let diagnosticControls {
                WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: identifier, enabled: destination != nil)
            }
        }
        #endif
    }

    private func pageDot(_ sheet: NoteNode, layout: PageStripLayout) -> some View {
        let selected = sheetID == sheet.id
        let unsaved = store.showsUnsavedIndicator(for: sheet.id)
        let selection = selected ? "Current page" : "Not selected"
        let status = unsaved ? selection + ", unsaved changes" : selection
        let pageNumber = sheet.numberedPageTitle ?? "Page"
        let opensBrowser = selected && layout.usesBrowserShortcut
        let choosePage = {
            if opensBrowser { togglePageBrowser() }
            else { sheetID = sheet.id; showPageBrowser = false }
        }
        let label: String = sheet.title.isEmpty ? pageNumber : pageNumber + ", " + sheet.displayTitle
        return Button(action: choosePage) {
            Text(sheet.sheetNumber ?? 1, format: .number.grouping(.never))
                .font(.system(size: 12, weight: selected ? .semibold : .regular, design: .rounded))
                .monospacedDigit().lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 3)
                .frame(minWidth: layout.badgeDiameter)
                .frame(height: layout.badgeDiameter)
                .foregroundStyle(Color.primary)
                .background {
                    Capsule().fill(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05))
                        .overlay { if selected { Capsule().strokeBorder(Color.accentColor, lineWidth: 1.5) } }
                }
                .overlay(alignment: .topTrailing) {
                    if unsaved { UnsavedDot(nodeID: sheet.id, location: "strip").offset(x: 2, y: -1) }
                }
                .frame(width: layout.pageWidth, height: PageStripLayout.targetSize)
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .id(sheet.id)
            .help(opensBrowser ? "Browse pages" : sheet.displayTitle + " · " + store.breadcrumb(sheet.parentID)
                  + (canReorderSiblings ? " · Drag to reorder pages" : ""))
            .accessibilityLabel(label)
            .accessibilityHint(opensBrowser ? "Browse pages" : "")
            .accessibilityValue(status)
            .accessibilityAddTraits(selected ? [.isSelected] : [])
            .accessibilityIdentifier("page-carousel-\(sheet.id.uuidString)")
            .contextMenu { pageActions(sheet) }
            .background {
                #if os(macOS)
                if let diagnosticControls {
                    WorkspaceDiagnosticControlProbe(controls: diagnosticControls,
                        identifier: "page-carousel-\(sheet.id.uuidString)", enabled: true,
                        value: status, action: choosePage)
                }
                #endif
            }
            .modifier(SiblingReorderTarget(id: sheet.id, parentID: sheet.parentID, surface: .strip,
                                           title: sheet.displayTitle, click: choosePage))
    }

    /// Numbered dots belong to one immediate chapter/topic. The browser and
    /// sidebar results provide navigation across parents without repeated 1s.
    private var carouselSheets: [NoteNode] {
        let pages = visibleSheets
        guard let parent = selectedSheet?.parentID ?? folderID else { return [] }
        return pages.filter { $0.parentID == parent }
    }

    private func reconcilePageSelection() {
        // Clearing the cache can also change the search and visible page list.
        // Keep the empty landing screen until the user chooses where to go.
        let filteringPages = workbookID == nil && hasSearchQuery
        if sheetID == nil, folderID == nil, filter == .all, !filteringPages { return }
        let pages = visibleSheets
        if let selected = sheetID, pages.contains(where: { $0.id == selected }) { return }
        if filter == .all, !filteringPages, let parent = folderID {
            sheetID = pages.first { $0.parentID == parent }?.id
        } else { sheetID = pages.first?.id }
    }

    private var pageCreationParent: UUID? {
        guard filter != .trash else { return nil }
        let folders = store.folders
        if let sheet = selectedSheet, !sheet.isTrashed,
           let parent = folders.first(where: { $0.id == sheet.parentID && ($0.kind == .chapter || $0.kind == .topic) }) {
            return parent.id
        }
        guard filter == .all, search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let parent = folders.first(where: { $0.id == folderID && ($0.kind == .chapter || $0.kind == .topic) }) else { return nil }
        return parent.id
    }

    private var emptyPageTitle: String {
        if searchingWorkbook { return "Choose a search result" }
        if hasSearchQuery { return "No matching pages" }
        if filter == .trash { return "Trash is empty" }
        if filter == .favorites { return "No favorite pages" }
        return pageCreationParent == nil ? "Choose a chapter or topic" : "Room for a new idea"
    }

    private var emptyPageDescription: String {
        if searchingWorkbook { return "Open a chapter, topic, or tagged page from the sidebar." }
        if hasSearchQuery { return "Try another search or clear it to return to your pages." }
        if filter == .trash { return "Deleted pages appear here until you restore them or empty Trash." }
        if filter == .favorites { return "Mark a page as a favorite to find it here." }
        if pageCreationParent != nil { return "Use the + below to add this chapter or topic's first page. Browse pages also shows its nested topics." }
        return "Choose a chapter or topic in the sidebar to add a page, or browse this notebook's existing pages below."
    }

    @ViewBuilder private func pageActions(_ sheet: NoteNode, inBrowser: Bool = false) -> some View {
        if sheet.isTrashed { Button("Restore page") { store.restore(sheet.id) } }
        else {
            Button(sheet.isFavorite ? "Remove from favorites" : "Add to favorites") { store.update(sheet.id) { $0.isFavorite.toggle() } }
            Button("Rename…") {
                showPageBrowser = false
                nameRequest = NameRequest(kind: .sheet, renameID: sheet.id, title: sheet.title)
            }
            Button("Duplicate") {
                if let id = store.duplicate(sheet.id, selectInLegacyWorkspace: workbookID == nil), workbookID != nil {
                    sheetID = id
                }
            }
            Button("Save page as template…") {
                showPageBrowser = false
                templateRequest = .save(pageID: sheet.id)
            }
            MoveMenu(node: sheet)
            Button("Move earlier") { movePage(sheet, later: false, inBrowser: inBrowser) }
                .disabled(!canMovePage(sheet, later: false, inBrowser: inBrowser))
            Button("Move later") { movePage(sheet, later: true, inBrowser: inBrowser) }
                .disabled(!canMovePage(sheet, later: true, inBrowser: inBrowser))
            Divider()
            Button("Move to Trash", role: .destructive) { store.trash(sheet.id) }
        }
    }

    private func canMovePage(_ sheet: NoteNode, later: Bool, inBrowser: Bool) -> Bool {
        guard filter == .all, !hasSearchQuery, !(inBrowser && hasBrowserQuery),
              let parent = sheet.parentID else { return false }
        let pages = store.library.children(of: parent).filter { $0.kind == .sheet }
        guard let index = pages.firstIndex(where: { $0.id == sheet.id }) else { return false }
        let adjacent = index + (later ? 1 : -1)
        return pages.indices.contains(adjacent)
    }

    private func movePage(_ sheet: NoteNode, later: Bool, inBrowser: Bool) {
        guard canMovePage(sheet, later: later, inBrowser: inBrowser), let parent = sheet.parentID else { return }
        let pages = store.library.children(of: parent).filter { $0.kind == .sheet }
        guard let index = pages.firstIndex(where: { $0.id == sheet.id }) else { return }
        let target = later ? (pages.indices.contains(index + 2) ? pages[index + 2].id : nil) : pages[index - 1].id
        _ = store.reorderSheet(sheet.id, before: target)
    }

    private var sheetList: some View {
        let pages = browserSheets
        return VStack(spacing: 0) {
            HStack {
                Text("Browse pages").font(.headline)
                Spacer()
                Button("Done") { showPageBrowser = false }
            }.padding(.horizontal, 12).padding(.top, 12)
            searchField(focused: false)
            // Native list highlighting can change at mouse-down. Activate only
            // on a completed click or Return so a drag keeps this popover open.
            List(selection: $browserSelection) {
                ForEach(pages) { sheet in
                    browserRow(sheet)
                        .tag(sheet.id)
                }
            }
            .listStyle(.inset).scrollContentBackground(workspaceTheme == "classic" ? .visible : .hidden)
            .transaction { SiblingReorderAnimation.apply(to: &$0, for: .sheet) }
            .onChange(of: sheetID, initial: true) { _, selected in browserSelection = selected }
            .onKeyPress(.return) {
                guard let id = browserSelection, pages.contains(where: { $0.id == id }) else { return .ignored }
                chooseBrowserPage(id)
                return .handled
            }
            if pages.isEmpty {
                Text(hasBrowserQuery ? "No matching notes" : filter == .trash ? "Trash is empty" : "No pages here yet")
                    .font(.callout).foregroundStyle(.secondary).padding()
            }
            HStack {
                let count = pages.count
                Text(count == 1 ? "1 page" : "\(count) pages").font(.caption).foregroundStyle(.secondary)
                Spacer()
            }.padding(12)
        }
        .background { WorkspaceScenery() }
        .navigationTitle(hasBrowserQuery ? "Search results" : (folderID.flatMap(store.library.node(id:))?.title ?? filter.rawValue))
        .environment(\.workbookWorkspace, workbookWorkspace(inBrowser: true))
    }

    private func chooseBrowserPage(_ id: UUID) {
        if workbookID != nil, filter == .all, hasBrowserQuery, let sheet = store.library.node(id: id) {
            folderID = sheet.parentID
        }
        sheetID = id
        showPageBrowser = false
    }

    private func browserRow(_ sheet: NoteNode) -> some View {
        let pageNumber = sheet.numberedPageTitle ?? "Page"
        let unsaved = store.showsUnsavedIndicator(for: sheet.id)
        let choose = { chooseBrowserPage(sheet.id) }
        return Button(action: choose) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text(sheet.displayTitle).font(.headline).lineLimit(2)
                        .accessibilityLabel(unsaved ? sheet.displayTitle + ", unsaved changes" : sheet.displayTitle)
                    if sheet.isFavorite { Image(systemName: "star.fill").font(.caption2).foregroundStyle(.orange) }
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        if !sheet.title.isEmpty {
                            Text(pageNumber)
                            Text("·")
                        }
                        Text(sheet.createdAt, format: .dateTime.day().month(.abbreviated).year())
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        if !sheet.title.isEmpty { Text(pageNumber) }
                        Text(sheet.createdAt, format: .dateTime.day().month(.abbreviated).year())
                    }
                }.font(.caption2).foregroundStyle(.secondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel((sheet.title.isEmpty ? "" : pageNumber + ", ") + "Created \(sheet.createdAt.formatted(date: .abbreviated, time: .omitted))")
                Text(browserExcerpt(sheet))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Text(store.breadcrumb(sheet.parentID)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .overlay(alignment: .topTrailing) {
                if unsaved { UnsavedDot(nodeID: sheet.id, location: "browser-row").padding(.top, 11) }
            }
            .background {
                if workspaceTheme != "classic", browserSelection != sheet.id {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(WorkspaceTheme(preferenceValue: workspaceTheme)
                            .surface(isDark: colorScheme == .dark).opacity(0.92))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { pageActions(sheet, inBrowser: true) }
        #if os(macOS)
        .background {
            if let diagnosticControls {
                WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: "browse-pages-result-\(sheet.id)",
                                                action: choose)
            }
        }
        #endif
        .modifier(SiblingReorderTarget(id: sheet.id, parentID: sheet.parentID, surface: .browser,
                                       title: sheet.displayTitle, click: choose))
    }

    private func browserExcerpt(_ sheet: NoteNode) -> String {
        // A row shows two lines. A long body already contains the entire preview.
        let limit = 320
        let body = sheet.body.prefix(limit)
        let hasObjectText = !sheet.textBoxes.isEmpty || !sheet.equations.isEmpty || !sheet.diagrams.isEmpty
        let text = body.endIndex == sheet.body.endIndex && hasObjectText ? sheet.plainTextExport.prefix(limit) : body
        if !text.isEmpty { return text.replacingOccurrences(of: "\n", with: " ") }
        if !sheet.diagrams.isEmpty { return "Diagram notes" }
        if !sheet.images.isEmpty { return "Image notes" }
        if !sheet.strokes.isEmpty || sheet.pencilKitData != nil { return "Handwritten notes" }
        return "Empty page"
    }

    private func newSheet() {
        guard let target = pageCreationParent else { return }
        createPage(in: target, using: .workbookDefault)
    }

    private func createPage(in parent: UUID, using choice: NewPageTemplateChoice) {
        showPageBrowser = false
        if let id = store.create(.sheet, parent: parent, usingTemplate: choice, selectInLegacyWorkspace: workbookID == nil),
           workbookID != nil {
            filter = .all; search = ""; folderID = parent; sheetID = id
        }
    }

    private func createFolder(_ kind: NoteKind, title: String, parent: UUID?) {
        if let id = store.create(kind, title: title, parent: parent, selectInLegacyWorkspace: workbookID == nil),
           workbookID != nil {
            filter = .all; search = ""; folderID = id; sheetID = nil
        }
    }

    private func chooseFolder(_ id: UUID) {
        if workbookID == nil {
            store.chooseFolder(id, directPagesOnly: true)
        } else {
            folderID = id; filter = .all; search = ""
            sheetID = store.library.children(of: id).first { $0.kind == .sheet }?.id
        }
    }

    private func move(_ id: UUID, _ parent: UUID) {
        guard store.move(id, to: parent, selectInLegacyWorkspace: false) else { return }
        filter = .all; search = ""; folderID = parent
        sheetID = store.library.node(id: id)?.kind == .sheet ? id : visibleSheets.first?.id
    }

    private func restoreWorkbookSelection() {
        guard let workbookID, !restoredWorkbook else { return }
        restoredWorkbook = true
        expandedFolderIDs.insert(workbookID)
        if let id = store.cachedWorkspacePage(for: workbookID), let page = store.library.node(id: id) {
            folderID = page.parentID
            scopedSheetID = id
        }
    }

    private func resetNavigationChrome() {
        expandedFolderIDs = Set([workbookID].compactMap { $0 })
        showPageBrowser = false
        browserSelection = nil
    }

    private func clearWorkspaceSelection() {
        guard let workbookID else { store.clearWorkspaceCache(); return }
        guard store.clearWorkspacePage(for: workbookID) else { return }
        search = ""; filter = .all; folderID = nil; sheetID = nil
        resetNavigationChrome()
    }

    private func focusWorkbookSearch() {
        presentation.fullPage = false
        columnVisibility = .all
        showPageBrowser = false
        #if os(macOS)
        if presentation.floatsWorkbookPanes { floatingSidebarVisible = true }
        #endif
        searchFocused = true
    }

    private func exportWorkbook(_ workbookID: UUID) {
        let snapshot = store.library
        Task { @MainActor in
            do {
                let bytes = try await Task.detached(priority: .userInitiated) {
                    guard let workbook = snapshot.workbookSnapshots(among: [workbookID]).first?.library else {
                        throw LibraryError.nodeNotFound
                    }
                    return try LibraryArchive.encode(workbook)
                }.value
                exportDocument = BackupDocument(data: bytes)
                showExporter = true
            } catch { store.errorMessage = error.localizedDescription }
        }
    }

    private func exportLibrary() {
        do { exportDocument = BackupDocument(data: try store.archiveData()); showExporter = true }
        catch { store.errorMessage = error.localizedDescription }
    }

    private func chooseBackupFolder(_ destination: BackupDestination) {
        #if os(macOS)
        MacFileActions.chooseBackupFolder(store, destination: destination)
        #else
        backupFolderDestination = destination
        showImporter = true
        #endif
    }
}

struct FolderTreeRow: View {
    @EnvironmentObject private var store: NotesStore
    @Environment(\.showPageTemplates) private var showPageTemplates
    @Environment(\.colorScheme) private var colorScheme
    #if os(macOS)
    @Environment(\.workspaceDiagnosticControls) private var diagnosticControls
    #endif
    @AppStorage("workspaceTheme") private var workspaceTheme = "classic"
    var node: NoteNode
    @Binding var expandedFolderIDs: Set<UUID>
    var selectedFolderID: UUID?
    var choose: (UUID) -> Void
    var request: (NameRequest) -> Void
    private var expansion: Binding<Bool> {
        Binding(get: { expandedFolderIDs.contains(node.id) }, set: { open in
            if open { expandedFolderIDs.insert(node.id) }
            else { expandedFolderIDs.remove(node.id) }
        })
    }

    private var sidebarSecondary: AnyShapeStyle {
        WorkspaceTheme(preferenceValue: workspaceTheme).sidebarSecondary(isDark: colorScheme == .dark)
    }

    var body: some View {
        let unsaved = store.showsUnsavedIndicator(for: node.id)
        DisclosureGroup(isExpanded: expansion) {
            ForEach(store.children(node.id)) { child in
                FolderTreeRow(node: child, expandedFolderIDs: $expandedFolderIDs, selectedFolderID: selectedFolderID,
                              choose: choose, request: request)
            }
        } label: {
            HStack(spacing: 4) {
                let chooseRow = { expansion.wrappedValue = true; choose(node.id) }
                Button(action: chooseRow) {
                    HStack(spacing: 8) {
                        Image(systemName: node.kind.symbol).frame(width: 18)
                            .overlay(alignment: .topTrailing) {
                                if unsaved { UnsavedDot(nodeID: node.id, location: "folder").offset(x: 3, y: -2) }
                            }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(node.title).lineLimit(1).fontWeight(selectedFolderID == node.id ? .semibold : .regular)
                            Text(node.kind.displayName).font(.caption2).foregroundStyle(sidebarSecondary)
                        }
                        Spacer(minLength: 0)
                    }.foregroundStyle(selectedFolderID == node.id ? Color.accentColor : Color.primary)
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.vertical, 4)
                    .accessibilityLabel("\(node.kind.displayName): \(node.title)")
                    .accessibilityValue(unsaved ? "Unsaved changes" : "")
                    .contextMenu {
                        Button(node.kind == .workbook ? "New chapter…" : "New topic…") { request(NameRequest(kind: childKind, parent: node.id)) }
                        if node.kind == .workbook {
                            Button("Workbook page template…") { showPageTemplates(.manage(workbookID: node.id)) }
                        } else {
                            Menu("New page from template") { NewPageTemplateButtons(parentID: node.id) }
                        }
                        #if os(macOS)
                        Divider()
                        NotebookExportButtons(folder: node)
                        #endif
                        Divider()
                        Button("Rename…") { request(NameRequest(kind: node.kind, renameID: node.id, title: node.title)) }
                        MoveMenu(node: node)
                        Divider()
                        Button("Move to Trash", role: .destructive) { store.trash(node.id) }
                    }
                    #if os(macOS)
                    .background {
                        if let diagnosticControls {
                            WorkspaceDiagnosticControlProbe(controls: diagnosticControls,
                                identifier: "workspace-folder-\(node.id)", action: chooseRow)
                        }
                    }
                    #endif
                    .modifier(SiblingReorderTarget(id: node.id, parentID: node.kind == .chapter ? node.parentID : nil,
                                                   surface: .chapter, title: node.title, click: chooseRow))
                Button {
                    expansion.wrappedValue = true
                    request(NameRequest(kind: childKind, parent: node.id))
                } label: { Image(systemName: "plus.circle").frame(width: 26, height: 30) }
                    .buttonStyle(.plain).foregroundStyle(sidebarSecondary)
                    .help("Add \(childKind.displayName.lowercased()) to \(node.title)")
                    .accessibilityLabel("Add \(childKind.displayName.lowercased()) to \(node.title)")
            }
        }
        #if os(macOS)
        .background {
            if let diagnosticControls {
                WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: "folder-disclosure-\(node.id)",
                    value: expansion.wrappedValue ? "expanded" : "collapsed", action: { expansion.wrappedValue.toggle() })
            }
        }
        #endif
        .onChange(of: store.children(node.id).map(\.id)) { previous, current in
            if current.contains(where: { !previous.contains($0) }) { expansion.wrappedValue = true }
        }
    }

    private var childKind: NoteKind { node.kind == .workbook ? .chapter : .topic }
}

struct MoveMenu: View {
    @EnvironmentObject private var store: NotesStore
    @Environment(\.workbookWorkspace) private var workspace
    let node: NoteNode
    private var destinations: [NoteNode] {
        let scope = workspace.map { store.library.subtreeIDs(rootID: $0.workbookID) }
        return store.folders.filter { destination in
            (scope?.contains(destination.id) ?? true) &&
            destination.id != node.parentID && !store.isDescendant(destination.id, of: node.id) &&
            (node.kind == .chapter ? destination.kind == .workbook : (node.kind == .sheet || node.kind == .topic) && destination.kind != .workbook)
        }
    }
    var body: some View {
        if node.kind != .workbook && (node.kind != .chapter || workspace == nil) {
            Menu("Move to") {
                ForEach(destinations) { folder in
                    Button(store.breadcrumb(folder.id)) {
                        if let workspace { workspace.move(node.id, folder.id) }
                        else { store.move(node.id, to: folder.id) }
                    }
                }
                if destinations.isEmpty { Text("No other destinations") }
            }
        }
    }
}

/// The title is independent of the page body. Keep an editing draft so the
/// model's whitespace normalization never removes a space as it is being typed.
struct SheetTitleField: View {
    let title: String
    var isReadOnly = false
    var onChange: (String) -> Bool
    @ViewState private var draft: String

    init(title: String, isReadOnly: Bool = false, onChange: @escaping (String) -> Bool) {
        self.title = title
        self.isReadOnly = isReadOnly
        self.onChange = onChange
        _draft = ViewState(wrappedValue: title)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            #if os(macOS)
            MacHeadingField(text: $draft, role: .title, isReadOnly: isReadOnly)
                .id(MacHeadingFieldRole.title)
            #else
            TextField("Page title", text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 28, weight: .semibold, design: .serif))
                .disabled(isReadOnly)
                .accessibilityLabel("Page title")
                .accessibilityHint("Optional. Leave blank to identify the page by its number.")
            #endif
            Rectangle().fill(.secondary.opacity(0.4)).frame(height: 1)
        }
        .onChange(of: draft) { _, value in
            let limited = String(value.prefix(256))
            if limited != value { draft = limited }
            let normalized = limited.trimmingCharacters(in: .whitespacesAndNewlines)
            if normalized != title, !onChange(normalized) { draft = title }
        }
        .onChange(of: title) { _, value in
            // External renames update the field. Our own normalized write must
            // leave an in-progress trailing space in the editing draft intact.
            if value != draft.trimmingCharacters(in: .whitespacesAndNewlines) { draft = value }
        }
    }
}

struct NameDialog: View {
    @Environment(\.dismiss) private var dismiss
    @ViewState var request: NameRequest
    var completion: (String) -> Void
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Label(request.renameID == nil ? "New \(request.kind.displayName.lowercased())" : "Rename \(request.kind.displayName.lowercased())", systemImage: request.kind.symbol)
                .font(.title2.weight(.semibold))
            TextField(request.kind == .sheet ? "Title (optional)" : "Name", text: $request.title).textFieldStyle(.roundedBorder).focused($focused)
                .onSubmit { submit() }
            if request.kind == .sheet {
                Text("Leave the title blank to identify this page by its number.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(request.renameID == nil ? "Create" : "Rename", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled((request.kind != .sheet && request.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) || request.title.count > 256)
            }
        }.padding(28).frame(minWidth: 340).onAppear { focused = true }
    }
    private func submit() {
        let title = request.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (request.kind == .sheet || !title.isEmpty), title.count <= 256 else { return }
        completion(title); dismiss()
    }
}

private struct StorageDashboard: View {
    @ObservedObject var store: NotesStore

    private func size(_ bytes: Int64) -> String {
        if bytes == 0 { return "0 bytes" }
        if bytes < 1_048_576 { return String(format: "%.1f KiB", Double(bytes) / 1024) }
        return String(format: "%.1f MiB", Double(bytes) / 1_048_576)
    }

    var body: some View {
        let usage = store.storageUsage
        let target = BackupRetentionPolicy().maximumBytes
        VStack(alignment: .leading, spacing: 14) {
            Label("Storage & backups", systemImage: "internaldrive").font(.title2.bold())
            #if INOTES_STORAGE_QA
            Label("Storage QA 1 uses a separate copy. Edits here stay in this test app.",
                  systemImage: "testtube.2").font(.callout)
            #endif
            if let available = usage.available {
                LabeledContent("Available on this device",
                               value: ByteCountFormatter.string(fromByteCount: available, countStyle: .file))
                if usage.lowSpace {
                    Label("Less than 512 MiB free. Free up disk space before adding more files.",
                          systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    LabeledContent("Saved notes", value: size(usage.liveBytes)).font(.headline)
                    ForEach(usage.workbooks) { book in
                        VStack(alignment: .leading, spacing: 4) {
                            LabeledContent(book.inTrash ? book.name + " (Trash)" : book.name, value: size(book.bytes))
                            ProgressView(value: Double(book.bytes), total: Double(max(1, usage.liveBytes)))
                                .tint(.accentColor)
                                .accessibilityLabel("Share of saved notes")
                        }
                    }
                    Text("Each bar shows a workbook’s share of saved notes. The total includes Trash, templates and the library index. There is no shared workbook size limit.")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(6)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Version history on this device", systemImage: "clock.arrow.circlepath").font(.headline)
                    if let used = store.deviceHistoryBytes {
                        LabeledContent("History target", value: size(used) + " / " + size(target))
                        ProgressView(value: Double(min(used, target)), total: Double(target))
                            .tint(used >= target ? Color.orange : Color.accentColor)
                        if used >= target * 9 / 10 {
                            Text("History is near or above its target. Older versions may rotate out. Saved notes are unaffected.")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    } else if store.deviceHistoryWarning == nil {
                        ProgressView("Measuring history…").controlSize(.small)
                    }
                    if let warning = store.deviceHistoryWarning {
                        Label(warning, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                    }
                }.padding(6)
            }
        }
        .monospacedDigit()
        .task { await store.measureDeviceHistory() }
    }
}

struct StorageInfoView: View {
    @EnvironmentObject private var store: NotesStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 18) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    StorageDashboard(store: store)
                    Text(store.autoSaveEnabled ? "Auto Save is on for this device."
                         : "Auto Save is off. Choose Save or press ⌘S before leaving iNotes.")
                    Text("iNotes keeps the previous local save for recovery. Version History can restore an earlier page or workbook as a separate copy.")
                    ForEach([BackupDestination.iCloudDrive, .googleDrive]) { destination in
                        VStack(alignment: .leading, spacing: 5) {
                            Label("Backups to \(destination.title)", systemImage: destination.symbol).font(.headline)
                            Text("Connected folder: \(store.backupFolder(for: destination)?.lastPathComponent ?? "None")")
                            Text(store.backupStatus(for: destination)).foregroundStyle(.secondary)
                        }.font(.callout)
                    }
                    #if os(macOS)
                    Text("Use Automatic backups in the toolbar to connect a folder in iCloud Drive or Google Drive for desktop. Automatic backups start after connecting. Google Drive continues independently when iCloud Drive is unavailable.")
                    #else
                    Text("Use Automatic backups in the toolbar, choose a service, then select its folder in Files. Enable iCloud Drive or the Google Drive Files location first. Automatic backups start after connecting; Google Drive continues independently when iCloud Drive is unavailable. Some providers may ask you to reconnect their folder after restarting.")
                    #endif
                    Text("Each workbook keeps its own history on this device and at each connected destination. iNotes checks for new versions two minutes after saved changes and skips unchanged workbooks. Choose Save Version Now on this device or Back up now for a connected folder to record the latest local save.").font(.callout)
                    Text("Each workbook can keep up to 20 recent revisions and the last available revision from each of the past 10 completed UTC days and 12 completed UTC months. The 500 MiB target is shared across workbooks at each destination. iNotes protects the two newest verified revisions per workbook, then gives space to monthly, daily and additional recent revisions. iNotes also keeps versions created before the storage upgrade. Protected revisions or unavailable files can leave history above target.").font(.callout)
                    Text("Earlier backup archives stay in their original folders. Review older backups shows eligible archives at the top level of iNotes Backups. Folder writes retry independently. The provider handles cloud uploads after iNotes saves to the folder.").font(.callout)
                    Text("To transfer notes between devices, export a library backup and import the .inotes file on the other device. Import adds a separate copy with new identifiers.").font(.callout)
                    Text("Each workbook has its own files. The attachment picker accepts files up to 10 MiB. A single portable .inotes file can contain up to 512 MiB. Use Export workbook archive… for individual copies.").font(.caption).foregroundStyle(.secondary)
                    Text("iNotes \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development") · Open source under the MIT license")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.padding(28).frame(maxWidth: 520, idealHeight: 620)
    }
}

struct BackupCleanupView: View {
    let destination: BackupDestination
    @EnvironmentObject private var store: NotesStore
    @Environment(\.dismiss) private var dismiss
    @ViewState private var preview: LegacyBackupPreview?
    @ViewState private var selected = Set<String>()
    @ViewState private var isBusy = false
    @ViewState private var showConfirmation = false
    @ViewState private var errorMessage: String?
    @ViewState private var resultMessage: String?

    private var selectedBytes: Int64 {
        preview?.entries.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.byteCount } ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Review older backups").font(.title2.weight(.semibold))
            Text("\(destination.title) · \(preview?.folderURL.lastPathComponent ?? store.backupFolder(for: destination)?.lastPathComponent ?? "Backup folder")")
                .font(.headline)
            Text("This review lists eligible older archives at the top level of iNotes Backups. Select only copies you no longer need. The two newest valid copies are kept for recovery.")
                .font(.callout)
            if isBusy { ProgressView("Checking backups…").controlSize(.small) }
            if let warning = preview?.warning { Text(warning).font(.callout).foregroundStyle(.orange) }
            if let errorMessage { Text(errorMessage).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
            if let resultMessage { Text(resultMessage).font(.callout) }
            if let preview {
                if preview.entries.isEmpty {
                    Text("No eligible older archives were found in iNotes Backups.")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    List(preview.entries) { entry in
                        Toggle(isOn: Binding(get: { selected.contains(entry.id) }, set: { value in
                            if value && entry.canDelete { selected.insert(entry.id) }
                            else { selected.remove(entry.id) }
                        })) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(entry.date, format: .dateTime.year().month().day().hour().minute())
                                    Spacer()
                                    Text(ByteCountFormatter.string(fromByteCount: entry.byteCount, countStyle: .file))
                                }
                                Text(entry.fileName).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(entry.fileName)
                                if !entry.canDelete { Text("Kept for recovery").font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                        #if os(macOS)
                        .toggleStyle(.checkbox)
                        #endif
                        .disabled(!entry.canDelete || isBusy)
                    }.frame(minHeight: 220, idealHeight: 300)
                    HStack {
                        Button("Select eligible copies") { selected = Set(preview.entries.filter(\.canDelete).map(\.id)) }
                        Button("Clear selection") { selected.removeAll() }
                    }.disabled(isBusy)
                }
            }
            HStack {
                Text("\(selected.count) selected · \(ByteCountFormatter.string(fromByteCount: selectedBytes, countStyle: .file))")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction).disabled(isBusy)
                Button("Delete selected…", role: .destructive) { showConfirmation = true }
                    .disabled(selected.isEmpty || isBusy)
            }
        }
        .padding(24).frame(minWidth: 480, idealWidth: 640)
        .interactiveDismissDisabled(isBusy)
        .task { await reload() }
        .confirmationDialog("Permanently delete \(selected.count) older backups?", isPresented: $showConfirmation, titleVisibility: .visible) {
            Button("Delete selected backups", role: .destructive) { Task { await removeSelected() } }
        } message: {
            Text("This removes \(ByteCountFormatter.string(fromByteCount: selectedBytes, countStyle: .file)) from the backup folder. Your cloud provider may sync these deletions to other devices. A current backup will be verified first. Your open notes are unchanged.")
        }
    }

    @MainActor private func reload() async {
        isBusy = true
        defer { isBusy = false }
        selected.removeAll()
        preview = nil
        do { preview = try await store.previewOlderBackups(for: destination) }
        catch { errorMessage = error.localizedDescription }
    }

    @MainActor private func removeSelected() async {
        guard let preview, !selected.isEmpty else { return }
        isBusy = true
        errorMessage = nil
        resultMessage = nil
        do {
            let result = try await store.removeOlderBackups(selected, from: preview, destination: destination)
            resultMessage = "Removed \(result.removedCount) older backups (\(ByteCountFormatter.string(fromByteCount: result.removedBytes, countStyle: .file)))."
            if let warning = result.warning { errorMessage = warning }
        } catch { errorMessage = error.localizedDescription }
        await reload()
    }
}
