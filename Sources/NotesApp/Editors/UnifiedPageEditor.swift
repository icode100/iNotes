#if os(macOS)
import SwiftUI
import AppKit
import QuartzCore
import NotesCore

private struct PageNavigationScrollerBackingKey: EnvironmentKey {
    static let defaultValue = false
}

private struct FloatingPageInsetsKey: EnvironmentKey {
    static let defaultValue: EdgeInsets? = nil
}

extension EnvironmentValues {
    var showsPageNavigationScrollerBacking: Bool {
        get { self[PageNavigationScrollerBackingKey.self] }
        set { self[PageNavigationScrollerBackingKey.self] = newValue }
    }

    var floatingPageInsets: EdgeInsets? {
        get { self[FloatingPageInsetsKey.self] }
        set { self[FloatingPageInsetsKey.self] = newValue }
    }
}

/// The sheet owns its toolbar commands. A second window or a detached editor
/// must never receive a clipboard operation intended for this page.
@MainActor
final class MacPageClipboard: ObservableObject {
    fileprivate weak var page: UnifiedMacPageView?

    func copy() { perform(.copy) }
    func paste() { perform(.paste) }

    private func perform(_ command: PageSelectionCommand) {
        guard let page, let controller = page.selectionController, page.inkView.isInputEnabled,
              !page.isHiddenOrHasHiddenAncestor, let window = page.window,
              window.isKeyWindow, window.attachedSheet == nil, NSApp.modalWindow == nil else { return }

        var editor = window.firstResponder as? NSTextView
        if editor == nil, page.activeTool == .text, controller.selection.isEmpty {
            // A keyboard-focused toolbar button can own first responder. Keep
            // the caret/selection in this page's last body or text-box editor.
            editor = NotesTextView.activeEditor.flatMap { $0.isDescendant(of: page) ? $0 : nil } ?? page.textView
            if command == .paste, !window.makeFirstResponder(editor) { return }
        }
        if let editor {
            if command == .copy {
                page.clipboardPasteboard.copyText(from: editor)
                return
            }
            if !editor.isDescendant(of: page) {
                page.clipboardPasteboard.pasteText(into: editor)
                return
            }
        }
        if command == .copy {
            controller.copySelection(to: page.clipboardPasteboard)
        } else {
            controller.perform(.paste)
        }
    }
}

extension NSPasteboard {
    @MainActor func copyText(from editor: NSTextView) {
        guard editor.isSelectable, editor.selectedRange().length > 0 else { return }
        if name == .general { editor.copy(nil) }
        else { _ = editor.writeSelection(to: self, types: editor.writablePasteboardTypes) }
    }

    @MainActor func pasteText(into editor: NSTextView) {
        guard editor.isEditable else { return }
        if name == .general { editor.paste(nil) }
        else { _ = editor.readSelection(from: self) }
    }
}

/// One paper surface: text and pressure ink share coordinates, scrolling and zoom.
struct UnifiedPageEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var rtfData: Data?
    @Binding var strokes: [InkStroke]
    @Binding var pencilKitData: Data?
    @Binding var textBoxes: [PageTextBox]
    @Binding var equations: [NoteEquation]
    @Binding var images: [PageImage]
    @Binding var diagrams: [PageDiagram]
    var diagramKind: PageDiagram.Kind = .rectangle
    var connectorRoute: PageDiagram.ConnectorRoute = .straight
    var arrowHeads: PageDiagram.ArrowHeads = .end
    var tableRows = 3
    var tableColumns = 3
    var diagramFill = false
    var roundedTableCorners = false
    var tool: InkTool = .pen
    var colorHex = "#314D43"
    var lineWidth: Double = InkNibPreset.defaultWidth(for: .pen)
    var paper: InkPaper = .dotted
    var theme: PageTheme = .light
    var linePattern: LinePattern = .solid
    var pageTemplate: PageTemplate = .none
    var templateLinePattern: LinePattern = .solid
    var penSmoothing = InkSmoothing.defaultLevel
    var onPageChange: ((PageContent) -> Void)? = nil
    var onPageValidate: ((PageContent) -> Bool)? = nil
    var onPageError: ((String) -> Void)? = nil
    var onEquationEdit: ((NoteEquation) -> Void)? = nil
    var onTextChange: ((String, Data?) -> Void)? = nil
    var onInkChange: (([InkStroke], Data?) -> Bool)? = nil
    var onInputChange: ((String) -> Void)? = nil
    var onObjectPlacement: (() -> Void)? = nil
    var onTextBoxPlacement: (() -> Void)? = nil
    var toolbarHistory: PageToolbarHistory?
    var zoomSession: PageZoomSession?
    var inkSelectionStyle: PageInkSelectionStyle?
    var textFormatting: PageTextFormatting?
    private var diagramSelectionStyle: MacDiagramSelectionStyle?
    private var toolbarClipboard: MacPageClipboard?

    init(text: Binding<String>, rtfData: Binding<Data?>, strokes: Binding<[InkStroke]>, pencilKitData: Binding<Data?>,
         textBoxes: Binding<[PageTextBox]> = .constant([]), equations: Binding<[NoteEquation]> = .constant([]), images: Binding<[PageImage]> = .constant([]),
         diagrams: Binding<[PageDiagram]> = .constant([]),
         tool: InkTool = .pen, colorHex: String = "#314D43", lineWidth: Double? = nil,
         paper: InkPaper = .dotted, theme: PageTheme = .light,
         linePattern: LinePattern = .solid, pageTemplate: PageTemplate = .none, templateLinePattern: LinePattern = .solid,
         penSmoothing: Int = InkSmoothing.defaultLevel,
         diagramKind: PageDiagram.Kind = .rectangle, connectorRoute: PageDiagram.ConnectorRoute = .straight,
         arrowHeads: PageDiagram.ArrowHeads = .end, tableRows: Int = 3, tableColumns: Int = 3, diagramFill: Bool = false,
         roundedTableCorners: Bool = false,
         onTextChange: ((String, Data?) -> Void)? = nil, onInkChange: (([InkStroke], Data?) -> Bool)? = nil,
         onInputChange: ((String) -> Void)? = nil, onPageChange: ((PageContent) -> Void)? = nil,
         onEquationEdit: ((NoteEquation) -> Void)? = nil, onPageValidate: ((PageContent) -> Bool)? = nil, onPageError: ((String) -> Void)? = nil,
         onObjectPlacement: (() -> Void)? = nil, onTextBoxPlacement: (() -> Void)? = nil,
         toolbarHistory: PageToolbarHistory? = nil,
         zoomSession: PageZoomSession? = nil) {
        _text = text; _rtfData = rtfData; _strokes = strokes; _pencilKitData = pencilKitData
        _textBoxes = textBoxes; _equations = equations; _images = images; _diagrams = diagrams
        self.diagramKind = diagramKind; self.connectorRoute = connectorRoute; self.arrowHeads = arrowHeads
        self.tableRows = tableRows; self.tableColumns = tableColumns; self.diagramFill = diagramFill
        self.roundedTableCorners = roundedTableCorners
        self.tool = tool; self.colorHex = colorHex
        self.lineWidth = lineWidth ?? InkNibPreset.defaultWidth(for: tool); self.paper = paper; self.theme = theme
        self.linePattern = linePattern; self.pageTemplate = pageTemplate; self.templateLinePattern = templateLinePattern
        self.penSmoothing = penSmoothing
        self.onTextChange = onTextChange; self.onInkChange = onInkChange; self.onInputChange = onInputChange
        self.onPageChange = onPageChange; self.onEquationEdit = onEquationEdit; self.onPageValidate = onPageValidate; self.onPageError = onPageError
        self.onObjectPlacement = onObjectPlacement
        self.onTextBoxPlacement = onTextBoxPlacement
        self.toolbarHistory = toolbarHistory
        self.zoomSession = zoomSession
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func observingDiagramSelection(_ style: MacDiagramSelectionStyle) -> Self {
        var editor = self
        editor.diagramSelectionStyle = style
        return editor
    }

    func observingClipboard(_ clipboard: MacPageClipboard) -> Self {
        var editor = self
        editor.toolbarClipboard = clipboard
        return editor
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = PageZoomScrollView()
        scroll.contentView = CenteredPageClipView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.allowsMagnification = true
        scroll.minMagnification = 0.25
        scroll.maxMagnification = 4
        scroll.backgroundColor = .windowBackgroundColor
        let page = UnifiedMacPageView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
        scroll.documentView = page
        page.theme = theme
        page.textView.delegate = context.coordinator.richText
        page.selectionController = context.coordinator.selection
        page.textView.pageUndoManager = context.coordinator.selection.history
        page.inkView.pageSelectionHistory = context.coordinator.selection.history
        context.coordinator.selection.page = page
        page.selectionView.controller = context.coordinator.selection
        context.coordinator.richText.load(text: text, rtf: rtfData, into: page.textView)
        configure(page, coordinator: context.coordinator, isEnabled: context.environment.isEnabled)
        scroll.showsNavigationBacking = context.environment.showsPageNavigationScrollerBacking
        scroll.configureFloatingPage(context.environment.floatingPageInsets, paperHex: theme.paperHex)
        scroll.connectZoom(to: zoomSession)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let page = scroll.documentView as? UnifiedMacPageView else { return }
        if let scroll = scroll as? PageZoomScrollView {
            scroll.connectZoom(to: zoomSession)
            scroll.showsNavigationBacking = context.environment.showsPageNavigationScrollerBacking
            scroll.configureFloatingPage(context.environment.floatingPageInsets, paperHex: theme.paperHex)
        }
        context.coordinator.parent = self
        context.coordinator.richText.parent = textEditor
        configure(page, coordinator: context.coordinator, isEnabled: context.environment.isEnabled)
    }

    static func dismantleNSView(_ scroll: NSScrollView, coordinator: Coordinator) {
        (scroll as? PageZoomScrollView)?.connectZoom(to: nil)
        if let clipboard = coordinator.parent.toolbarClipboard, clipboard.page === scroll.documentView {
            clipboard.page = nil
        }
    }

    private var textEditor: RichTextEditor {
        RichTextEditor(text: $text, rtfData: $rtfData, theme: theme, onChange: onTextChange)
    }

    private func configure(_ page: UnifiedMacPageView, coordinator: Coordinator, isEnabled: Bool) {
        toolbarClipboard?.page = page
        page.textView.pageTextFormatting = textFormatting
        textFormatting?.target = { [weak page] in
            guard isEnabled, let page, page.activeTool == .text, page.selectionController?.canRecolorSelection != true else { return nil }
            if let first = page.window?.firstResponder as? NSTextView {
                guard let editor = first as? NotesTextView, editor.isDescendant(of: page) else { return nil }
                return editor
            }
            if let active = NotesTextView.activeEditor, active.isDescendant(of: page) { return active }
            return page.textView
        }
        textFormatting?.validate = { [weak page, weak coordinator] editor, text, rtf in
            guard isEnabled, let page, let coordinator else { return false }
            var candidate = coordinator.selection.content
            if editor === page.textView {
                candidate.text = text
                candidate.rtfData = rtf
            } else if let id = page.textBoxViews.first(where: { $0.value.editor === editor })?.key,
                      let index = candidate.textBoxes.firstIndex(where: { $0.id == id }) {
                candidate.textBoxes[index].text = text
                candidate.textBoxes[index].rtfData = rtf
                let frames = page.externalAnchorFrames(in: candidate, measuringTextBoxes: [id])
                candidate.diagrams = PageDiagramGeometry.routedConnectors(in: candidate.diagrams, frames: frames,
                    movedDiagramIDs: [], movedObjectIDs: [.textBox: [id]])
            } else { return false }
            return coordinator.parent.onPageValidate?(candidate) != false
        }
        textFormatting?.scheduleRefresh()
        toolbarHistory?.bind { [weak history = coordinator.selection.history] in isEnabled ? history : nil }
        let value = PageContent(text: text, rtfData: rtfData, strokes: strokes, pencilKitData: pencilKitData, textBoxes: textBoxes, equations: equations, images: images, diagrams: diagrams)
        coordinator.selection.load(value)
        page.inkView.isInputEnabled = isEnabled
        page.activeTool = tool
        // A drag is a transient page snapshot until mouse-up. A SwiftUI
        // toolbar/theme/layout refresh must render that same snapshot, rather
        // than replacing its objects or promoted body text with saved values.
        let displayed = coordinator.selection.displayedContent
        let themeChanged = page.theme != theme
        page.theme = theme
        if coordinator.richText.lastText != displayed.text || coordinator.richText.lastRTF != displayed.rtfData || themeChanged {
            coordinator.richText.load(text: displayed.text, rtf: displayed.rtfData, into: page.textView)
        }
        page.textView.pageUndoManager = coordinator.selection.history
        coordinator.richText.parent.onChange = { [weak coordinator] text, rtf in coordinator?.nativeTextChanged(text, rtf: rtf) }
        page.inkView.pageSelectionHistory = coordinator.selection.history
        coordinator.selection.onEquationEdit = onEquationEdit
        coordinator.selection.onValidate = onPageValidate
        coordinator.selection.onPasteError = onPageError
        coordinator.selection.onObjectPlacement = { [weak coordinator] in coordinator?.parent.onObjectPlacement?() }
        coordinator.selection.onTextBoxPlacement = { [weak coordinator] in coordinator?.parent.onTextBoxPlacement?() }
        coordinator.selection.onRender = { [weak page, weak coordinator] content in
            guard let page, let coordinator else { return }
            coordinator.richText.parent = RichTextEditor(text: .constant(content.text), rtfData: .constant(content.rtfData), theme: theme,
                                                        onChange: { [weak coordinator] text, rtf in coordinator?.nativeTextChanged(text, rtf: rtf) })
            if coordinator.richText.lastText != content.text || coordinator.richText.lastRTF != content.rtfData {
                coordinator.richText.load(text: content.text, rtf: content.rtfData, into: page.textView)
            }
            page.inkView.strokes = content.strokes
            page.inkView.needsDisplay = true
            coordinator.renderObjects(content, on: page, enabled: isEnabled)
            page.resizePaperToContent()
        }
        coordinator.selection.onCommit = { content in
            if let onPageChange { onPageChange(content) }
            else {
                text = content.text; rtfData = content.rtfData; strokes = content.strokes
                pencilKitData = content.pencilKitData; textBoxes = content.textBoxes; equations = content.equations; images = content.images; diagrams = content.diagrams
            }
        }
        coordinator.selection.diagramSelectionStyle = diagramSelectionStyle
        diagramSelectionStyle?.bind(coordinator.selection)
        page.diagramOptions = MacDiagramOptions(kind: diagramKind, route: connectorRoute, arrowHeads: arrowHeads,
                                               rows: tableRows, columns: tableColumns, fill: diagramFill,
                                               roundedTableCorners: roundedTableCorners)
        coordinator.selection.inkSelectionStyle = inkSelectionStyle
        inkSelectionStyle?.bind(coordinator.selection)
        page.theme = theme
        page.textView.isEditable = isEnabled && tool == .text
        page.textView.isSelectable = isEnabled && tool == .text
        page.inkView.showsTipCursor = tool != .text && !tool.usesSelectionOverlay
        page.inkView.tool = tool == .text ? .pen : tool
        page.inkView.colorHex = colorHex
        page.inkView.lineWidth = max(0.5, min(30, lineWidth))
        page.inkView.linePattern = linePattern
        page.inkView.penSmoothing = penSmoothing
        page.paperView.pageTemplate = pageTemplate
        page.paperView.templateLinePattern = templateLinePattern
        if page.inkView.paper != paper { page.inkView.paper = paper; page.inkView.needsDisplay = true }
        if page.paperView.paper != paper { page.paperView.paper = paper; page.paperView.needsDisplay = true }
        RuledTextLayout.attach(to: page.textView, paper: paper, pageOriginY: page.textView.frame.minY)
        coordinator.renderObjects(displayed, on: page, enabled: isEnabled)
        if !isEnabled { page.hideEquationControls() }
        if !page.inkView.isDrawing, page.inkView.strokes != displayed.strokes {
            page.inkView.strokes = displayed.strokes
            page.inkView.needsDisplay = true
        }
        page.inkView.commitStrokes = { value in
            if let onInkChange {
                guard onInkChange(value, nil) else { return false }
            } else { strokes = value; pencilKitData = nil }
            coordinator.selection.content.strokes = value
            coordinator.selection.content.pencilKitData = nil
            return true
        }
        page.inkView.onInputChange = onInputChange
        page.onInputChange = onInputChange
        page.resizePaperToContent()
    }

    @MainActor
    final class Coordinator {
        var parent: UnifiedPageEditor
        let richText: RichTextEditor.Coordinator
        let selection = MacPageSelectionController()
        private var toolFocusObserver: NSObjectProtocol?

        init(_ parent: UnifiedPageEditor) {
            self.parent = parent
            richText = RichTextEditor.Coordinator(parent.textEditor)
            toolFocusObserver = NotificationCenter.default.addObserver(forName: .noteToolFocus, object: nil, queue: .main) { [weak self] notification in
                MainActor.assumeIsolated {
                    guard let self, let page = self.selection.page, page.window?.isKeyWindow == true,
                          let tool = notification.object as? InkTool else { return }
                    page.focus(tool: tool)
                }
            }
        }

        deinit { if let toolFocusObserver { NotificationCenter.default.removeObserver(toolFocusObserver) } }

        func nativeTextChanged(_ text: String, rtf: Data?) {
            selection.content.text = text; selection.content.rtfData = rtf
            if let callback = parent.onTextChange { callback(text, rtf) }
            else { parent.text = text; parent.rtfData = rtf }
        }

        func renderObjects(_ content: PageContent, on page: UnifiedMacPageView, enabled: Bool) {
            page.displayObjects(textBoxes: content.textBoxes, equations: content.equations, images: content.images, diagrams: content.diagrams, editable: enabled,
                                onTextBoxChange: { [weak self, weak page] id, text, rtf in
                guard let self, let page, let index = self.selection.content.textBoxes.firstIndex(where: { $0.id == id }) else { return }
                var value = self.selection.content
                value.textBoxes[index].text = text; value.textBoxes[index].rtfData = rtf
                if value.diagrams.contains(where: {
                    [$0.startAttachment, $0.endAttachment].contains { $0?.targetKind == .textBox && $0?.targetDiagramID == id }
                }) {
                    // AppKit's live typing attributes and the saved RTF can have
                    // different font metrics. Measure the canonical snapshot with
                    // the same view used for reopening and export. Keep the active
                    // field's selection, marked text and native undo transaction.
                    let frames = page.externalAnchorFrames(in: value, measuringTextBoxes: [id])
                    let projected = PageDiagramGeometry.routedConnectors(in: value.diagrams, frames: frames,
                        movedDiagramIDs: [], movedObjectIDs: [.textBox: [id]])
                    if projected != value.diagrams {
                        value.diagrams = projected
                        guard self.selection.onValidate?(value) != false else {
                            page.textBoxViews[id]?.reloadAfterRejectedEdit()
                            self.selection.cancelPreview()
                            return
                        }
                        page.diagramView.diagrams = PageDiagramGeometry.routedConnectors(in: page.diagramView.diagrams, frames: frames,
                            movedDiagramIDs: [], movedObjectIDs: [.textBox: [id]])
                    }
                }
                self.selection.content = value
                self.selection.onCommit?(value)
                page.resizePaperToContent()
            }, onEquationEdit: parent.onEquationEdit)
            for box in page.textBoxViews.values { box.editor.pageTextFormatting = parent.textFormatting }
        }
    }
}

/// Menu actions target only the visible page in the current window, including
/// when a title or search field owns keyboard focus.
@MainActor
enum PageZoomActions {
    static func direction(for event: NSEvent) -> PageZoomDirection? {
        guard event.type == .keyDown else { return nil }
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard flags == .command || flags == [.command, .shift] else { return nil }
        switch event.charactersIgnoringModifiers {
        case "=", "+": return .zoomIn
        case "-" where flags == .command: return .zoomOut
        default: return nil
        }
    }

    @discardableResult
    static func perform(_ direction: PageZoomDirection, in window: NSWindow? = NSApp.keyWindow) -> Bool {
        guard let window, window.isKeyWindow, window.attachedSheet == nil, NSApp.modalWindow == nil,
              let content = window.contentView, let page = page(in: content) else { return false }
        return page.zoom(direction)
    }

    @discardableResult
    static func fit(_ setting: PageZoomSetting, in window: NSWindow? = NSApp.keyWindow) -> Bool {
        guard let window, window.isKeyWindow, window.attachedSheet == nil, NSApp.modalWindow == nil,
              let content = window.contentView,
              let scroll = page(in: content)?.enclosingScrollView as? PageZoomScrollView else { return false }
        scroll.applyZoom(setting)
        return true
    }

    private static func page(in view: NSView) -> UnifiedMacPageView? {
        guard !view.isHiddenOrHasHiddenAncestor else { return nil }
        if let page = view as? UnifiedMacPageView, page.visibleRect.width > 0, page.visibleRect.height > 0 { return page }
        return view.subviews.lazy.compactMap { page(in: $0) }.first
    }
}

/// Extends the footer behind a fading overlay scrollbar without taking its mouse events.
private final class PageNavigationScrollerBacking: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.intersection(bounds).fill()
    }
}

/// Owns native magnification and keeps fitted paper inside the visible editor.
@MainActor
final class PageZoomScrollView: NSScrollView, PageZoomViewport {
    private static let paperGutter: CGFloat = 8
    private(set) var zoomSetting: PageZoomSetting = .scale(1)
    var fitsPageWidth: Bool { zoomSetting == .fitWidth }
    private weak var zoomSession: PageZoomSession?
    private var applyingZoom = false
    private var updatingNativeGeometry = false
    private let navigationBacking = PageNavigationScrollerBacking()
    private var floatingInsets: EdgeInsets?
    fileprivate var usesFloatingPage: Bool { floatingInsets != nil }
    private var floatingPaperHex: String?
    private var needsInitialFloatingPosition = false
    var showsNavigationBacking = false {
        didSet {
            if showsNavigationBacking != oldValue { reportHorizontalScrollerClearance() }
        }
    }

    /// Content insets move the scroll limits without clipping the native page
    /// viewport to the uncovered portion of the window. Ink can pass beneath
    /// the overlay cards while the page edges can scroll back into the clear.
    func configureFloatingPage(_ insets: EdgeInsets?, paperHex: String) {
        let background = insets == nil ? nil : paperHex
        if background != floatingPaperHex {
            floatingPaperHex = background
            let desk = background.map { hex in
                let paper = InkRenderer.color(hex)
                let lift = paper.redComponent + paper.greenComponent + paper.blueComponent < 1.5 ? 0.07 : 0.0
                return NSColor(srgbRed: paper.redComponent * 0.93 + lift, green: paper.greenComponent * 0.93 + lift,
                               blue: paper.blueComponent * 0.93 + lift, alpha: 1)
            }
            backgroundColor = desk ?? .windowBackgroundColor
            (documentView as? UnifiedMacPageView)?.configurePaperBoundary(rounded: desk != nil)
        }
        let gutter = insets == nil ? 0 : Self.paperGutter
        let insets = insets.map { EdgeInsets(top: $0.top + gutter, leading: $0.leading + gutter,
                                            bottom: $0.bottom + gutter, trailing: $0.trailing + gutter) }
        guard floatingInsets != insets else { return }
        let clip = contentView
        let origin = clip.bounds.origin
        let tolerance = 1 / max(magnification, 1)
        let previousStart = leadingScrollOrigin()
        let tracksLeading = abs(origin.x - previousStart.x) <= tolerance
        let tracksTop = abs(origin.y - previousStart.y) <= tolerance
        let wasLayingOut = updatingNativeGeometry
        updatingNativeGeometry = true
        let cursorScopeChanged = (floatingInsets == nil) != (insets == nil)
        if floatingInsets == nil || insets == nil { needsInitialFloatingPosition = insets != nil }
        floatingInsets = insets
        automaticallyAdjustsContentInsets = insets == nil
        (clip as? CenteredPageClipView)?.honorsFloatingInsets = insets != nil
        if let insets {
            contentInsets = NSEdgeInsets(top: insets.top, left: insets.leading, bottom: insets.bottom, right: insets.trailing)
        } else {
            contentInsets = NSEdgeInsets()
        }
        // The gutter is part of the paper's scroll room. Keep the native
        // tracks at their existing window and pane edges.
        scrollerInsets = NSEdgeInsets(top: -gutter, left: -gutter, bottom: -(insets?.bottom ?? 0), right: -gutter)
        if !needsInitialFloatingPosition {
            let nextStart = leadingScrollOrigin()
            clip.scroll(to: NSPoint(x: tracksLeading ? nextStart.x : origin.x,
                                    y: tracksTop ? nextStart.y : origin.y))
        }
        updatingNativeGeometry = wasLayingOut
        if cursorScopeChanged { (documentView as? UnifiedMacPageView)?.updateDocumentCursor() }
        needsLayout = true
        updateFittedZoom()
    }

    private func leadingScrollOrigin() -> NSPoint {
        let clip = contentView
        let frame = documentView?.frame ?? .zero
        let leading = NSPoint(x: frame.minX - clip.bounds.width, y: frame.minY - clip.bounds.height)
        return clip.constrainBoundsRect(NSRect(origin: leading, size: clip.bounds.size)).origin
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let nativeHit = super.hitTest(point)
        guard floatingInsets != nil, nativeHit === self || nativeHit === contentView,
              let page = documentView as? UnifiedMacPageView else { return nativeHit }
        let location = convert(point, from: superview)
        guard contentView.frame.contains(location) else { return nativeHit }
        for scroller in [horizontalScroller, verticalScroller].compactMap({ $0 }) {
            if scroller.isDescendant(of: self), !scroller.isHiddenOrHasHiddenAncestor,
               convert(scroller.bounds, from: scroller).contains(location) { return nativeHit }
        }
        // AppKit rejects document hits within content insets even when a
        // scrolled part of the document is visible there. Let the real paper
        // decide the hit while staying below SwiftUI panes and native scrollers.
        return page.hitTest(contentView.convert(point, from: superview)) ?? nativeHit
    }

    func connectZoom(to session: PageZoomSession?) {
        guard session !== zoomSession else { return }
        zoomSession?.detach(self)
        zoomSession = session
        session?.attach(self)
        reportHorizontalScrollerClearance()
    }

    override var magnification: CGFloat {
        get { super.magnification }
        set {
            guard !applyingZoom && !updatingNativeGeometry else { super.magnification = newValue; return }
            setManualZoom(newValue) { super.magnification = $0 }
        }
    }

    override func setMagnification(_ magnification: CGFloat, centeredAt point: NSPoint) {
        guard !applyingZoom && !updatingNativeGeometry else {
            super.setMagnification(magnification, centeredAt: point)
            return
        }
        setManualZoom(magnification) { super.setMagnification($0, centeredAt: point) }
    }

    override func magnify(with event: NSEvent) {
        // Native gesture magnification can also update the clip view directly.
        // Read the actual scale after AppKit handles each pinch event.
        applyingZoom = true
        if minMagnification != PageZoomSetting.manualRange.lowerBound { minMagnification = PageZoomSetting.manualRange.lowerBound }
        super.magnify(with: event)
        applyingZoom = false
        recordManualZoom()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { needsLayout = true }
    }

    override func layout() {
        let previous = updatingNativeGeometry
        updatingNativeGeometry = true
        super.layout()
        updatingNativeGeometry = previous
        updateFittedZoom()
        // AppKit can reset the origin when the new scroll view receives its
        // first frame. Apply the starting position once that viewport exists.
        if needsInitialFloatingPosition && window != nil && !contentView.bounds.isEmpty {
            needsInitialFloatingPosition = false
            contentView.scroll(to: leadingScrollOrigin())
            reflectScrolledClipView(contentView)
        }
        reportHorizontalScrollerClearance()
    }

    override func tile() {
        let previous = updatingNativeGeometry
        updatingNativeGeometry = true
        super.tile()
        updatingNativeGeometry = previous
        updateFittedZoom()
        reportHorizontalScrollerClearance()
    }

    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        reportHorizontalScrollerClearance()
    }

    private func reportHorizontalScrollerClearance() {
        guard let zoomSession, window != nil else { return }
        var clearance: CGFloat = 0
        if hasHorizontalScroller, let scroller = horizontalScroller, let document = documentView {
            let viewport = contentView.convert(contentView.bounds, to: document)
            let overlap = floatingInsets.map { ($0.leading + $0.trailing) / magnification } ?? 0
            if viewport.width > overlap, document.bounds.width > viewport.width - overlap {
                // An overlay scroller can fade or expand under the pointer. Keep
                // its hit lane stable for the whole time the paper overflows.
                clearance = NSScroller.scrollerWidth(for: scroller.controlSize, scrollerStyle: scrollerStyle)
                if scroller.isDescendant(of: self) {
                    let lane = convert(scroller.bounds, from: scroller).intersection(bounds)
                    if !lane.isEmpty {
                        let extent = isFlipped ? bounds.maxY - lane.minY : lane.maxY - bounds.minY
                        clearance = max(clearance, extent)
                    }
                }
            }
        }
        clearance = min(bounds.height, clearance)
        if showsNavigationBacking, scrollerStyle == .overlay, clearance > 0 {
            if navigationBacking.superview == nil {
                navigationBacking.identifier = NSUserInterfaceItemIdentifier("page-navigation-scroller-backing")
                navigationBacking.setAccessibilityElement(false)
                navigationBacking.clipsToBounds = true
                addSubview(navigationBacking, positioned: .above, relativeTo: contentView)
            }
            let frame = CGRect(x: bounds.minX, y: isFlipped ? bounds.maxY - clearance : bounds.minY,
                               width: bounds.width, height: clearance)
            if navigationBacking.frame != frame { navigationBacking.frame = frame }
        } else if navigationBacking.superview != nil {
            navigationBacking.removeFromSuperview()
        }
        zoomSession.reportScrollerClearance(clearance, from: self)
    }

    func applyZoom(_ setting: PageZoomSetting) {
        guard setting.isValid else { return }
        zoomSetting = setting
        switch setting {
        case .scale(let scale):
            let visible = documentView?.visibleRect ?? .zero
            setMagnification(scale, centeredAt: CGPoint(x: visible.midX, y: visible.midY))
        case .fitWidth, .fitPage:
            updateFittedZoom()
            needsLayout = true
        }
    }

    private func setManualZoom(_ value: CGFloat, perform: (CGFloat) -> Void) {
        guard value.isFinite else { return }
        applyingZoom = true
        if minMagnification != PageZoomSetting.manualRange.lowerBound { minMagnification = PageZoomSetting.manualRange.lowerBound }
        perform(min(maxMagnification, max(minMagnification, value)))
        applyingZoom = false
        recordManualZoom()
    }

    private func recordManualZoom() {
        let actual = magnification
        guard actual.isFinite else { return }
        let range = PageZoomSetting.manualRange
        // AppKit may briefly overshoot a limit during a trackpad gesture.
        let bounded = min(range.upperBound, max(range.lowerBound, actual))
        zoomSetting = .scale(bounded)
        zoomSession?.report(zoomSetting, scale: bounded, from: self)
        (documentView as? UnifiedMacPageView)?.refreshToolCursor()
    }

    func updateFittedZoom() {
        guard zoomSetting == .fitWidth || zoomSetting == .fitPage,
              !applyingZoom && !updatingNativeGeometry, window != nil, allowsMagnification,
              let document = documentView, document.bounds.width > 0, document.bounds.height > 0 else { return }
        applyingZoom = true
        defer { applyingZoom = false }
        // Native scrollers can disappear as the page shrinks. Account for both
        // axes tiling before reporting the fitted percentage.
        for _ in 0..<3 {
            let viewport = contentView.convert(contentView.visibleRect, to: self)
            let width = floatingInsets.map { max(1, viewport.width - $0.leading - $0.trailing) } ?? viewport.width
            let height = floatingInsets.map { max(1, viewport.height - $0.top - $0.bottom) } ?? viewport.height
            let widthScale = width / document.bounds.width
            let heightScale = height / document.bounds.height
            let fitted = zoomSetting == .fitWidth ? widthScale : min(widthScale, heightScale)
            let target = min(maxMagnification, fitted)
            guard target.isFinite, target > 0 else { return }
            // Extended pages can need less than 25% to fit inside the viewport.
            let minimum = min(PageZoomSetting.manualRange.lowerBound, target)
            if minMagnification != minimum { minMagnification = minimum }
            guard abs(magnification - target) > 0.000001 else { break }
            let anchor = zoomSetting == .fitPage ? document.bounds : document.visibleRect
            super.setMagnification(target, centeredAt: CGPoint(x: anchor.midX, y: anchor.midY))
            (document as? UnifiedMacPageView)?.refreshToolCursor()
        }
        zoomSession?.report(zoomSetting, scale: magnification, from: self)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let direction = PageZoomActions.direction(for: event),
           PageZoomActions.perform(direction, in: window) { return true }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
enum UnifiedPageExport {
    static func pdf(text: String, rtfData: Data?, strokes: [InkStroke], paper: InkPaper, theme: PageTheme = .light, pageTemplate: PageTemplate = .none, templateLinePattern: LinePattern = .solid, textBoxes: [PageTextBox] = [], equations: [NoteEquation] = [], images: [PageImage] = [], diagrams: [PageDiagram] = []) -> Data {
        let page = makePage(text: text, rtfData: rtfData, strokes: strokes, paper: paper, theme: theme, pageTemplate: pageTemplate, templateLinePattern: templateLinePattern, textBoxes: textBoxes, equations: equations, images: images, diagrams: diagrams)
        return page.dataWithPDF(inside: page.bounds)
    }

    static func png(text: String, rtfData: Data?, strokes: [InkStroke], paper: InkPaper, theme: PageTheme = .light, pageTemplate: PageTemplate = .none, templateLinePattern: LinePattern = .solid, textBoxes: [PageTextBox] = [], equations: [NoteEquation] = [], images: [PageImage] = [], diagrams: [PageDiagram] = []) -> Data? {
        let page = makePage(text: text, rtfData: rtfData, strokes: strokes, paper: paper, theme: theme, pageTemplate: pageTemplate, templateLinePattern: templateLinePattern, textBoxes: textBoxes, equations: equations, images: images, diagrams: diagrams)
        // AppKit caches at the current backing scale (normally 2x Retina).
        // Bound actual raster pixels before allocating a giant object page.
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        guard page.bounds.width.isFinite, page.bounds.height.isFinite,
              page.bounds.width * page.bounds.height * scale * scale <= 40_000_000 else { return nil }
        guard let bitmap = page.bitmapImageRepForCachingDisplay(in: page.bounds) else { return nil }
        page.cacheDisplay(in: page.bounds, to: bitmap)
        return bitmap.representation(using: .png, properties: [:])
    }

    private static func makePage(text: String, rtfData: Data?, strokes: [InkStroke], paper: InkPaper, theme: PageTheme, pageTemplate: PageTemplate, templateLinePattern: LinePattern, textBoxes: [PageTextBox], equations: [NoteEquation], images: [PageImage], diagrams: [PageDiagram]) -> UnifiedMacPageView {
        let page = UnifiedMacPageView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
        page.theme = theme
        let richText = RichTextEditor(text: .constant(text), rtfData: .constant(rtfData), theme: theme)
        let coordinator = RichTextEditor.Coordinator(richText)
        coordinator.load(text: text, rtf: rtfData, into: page.textView)
        page.textView.isEditable = false
        page.textView.isSelectable = false
        page.inkView.strokes = strokes
        page.inkView.paper = paper
        page.paperView.paper = paper
        page.paperView.pageTemplate = pageTemplate
        page.paperView.templateLinePattern = templateLinePattern
        page.inkView.isInputEnabled = false
        let budget = MarkdownPresentation.MathBudget()
        MarkdownPresentation.renderForExport(page.textView, theme: theme, budget: budget)
        page.displayObjects(textBoxes: textBoxes, equations: equations, images: images, diagrams: diagrams,
                            editable: false, exportBudget: budget, onTextBoxChange: { _,_,_ in }, onEquationEdit: nil)
        page.resizePaperToContent()
        return page
    }
}

extension InkTool {
    var usesSelectionOverlay: Bool { self == .select || self == .lasso || self == .diagram || self == .textBox }
}

@MainActor
final class UnifiedMacPageView: NSView {
    lazy var clipboardPasteboard = NSPasteboard.general
    let paperView = UnifiedMacPaperView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
    let inkView = InkDocumentView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
    let textView = RichTextEditor.makeNativeTextView()
    let diagramView = MacPageDiagramView(frame: .zero)
    var diagramOptions = MacDiagramOptions()
    let selectionView = MacPageSelectionView(frame: .zero)
    private(set) var quickAdd: MacDiagramQuickAdd?
    weak var selectionController: MacPageSelectionController? {
        didSet {
            if selectionController != nil && quickAdd == nil { quickAdd = MacDiagramQuickAdd(page: self) }
        }
    }
    var textBoxViews: [UUID: MacPageTextBoxView] = [:]
    lazy var textBoxMeasurement = MacPageTextBoxView(frame: .zero)
    var equationViews: [UUID: EquationDisplayView] = [:]
    var imageViews: [UUID: MacPageImageView] = [:]
    private var toolTrackingArea: NSTrackingArea?
    private var cornerTrackingAreas: [NSTrackingArea] = []
    private lazy var cornerTracker = PaperCornerTracker(page: self)
    var activeTool: InkTool = .pen {
        didSet {
            guard activeTool != oldValue else { return }
            selectionController?.dismissPageSelection()
            focus(tool: activeTool)
        }
    }
    var theme: PageTheme = .light {
        didSet {
            guard theme != oldValue else { return }
            paperView.theme = theme
            inkView.theme = theme
            diagramView.theme = theme
            textView.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
        }
    }
    var onInputChange: ((String) -> Void)?
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityLabel("Shared note page")
        addSubview(paperView)
        addSubview(diagramView)
        addSubview(textView)
        addSubview(inkView)
        addSubview(selectionView)
        inkView.drawsPaper = false
        textView.drawsBackground = false
        textView.isEditable = false
        textView.isSelectable = false
        textView.backgroundColor = .clear
        textView.appearance = NSAppearance(named: .aqua)
        textView.usesAdaptiveColorMappingForDarkAppearance = false
        textView.textColor = InkRenderer.color(theme.textHex)
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.autoresizingMask = []
        textView.textContainer?.widthTracksTextView = true
        textView.onTabletProximity = { [weak inkView] event in inkView?.tabletProximity(with: event) }
        textView.pageCursorProvider = { [weak self] point in self?.overridingTextCursor(at: point) }
        textView.allowsPageTextUndo = { [weak self] in self?.inkView.isInputEnabled == true }
        textView.onPagePaste = { [weak self] in self?.handlePagePaste() ?? false }
        textView.canPastePage = { [weak self] in self?.canPastePage() ?? false }
        textView.onPageSelectAll = { [weak self] in self?.selectAllPageContent() ?? false }
        textView.canSelectAllPage = { [weak self] in self?.inkView.isInputEnabled == true && self?.selectionController != nil }
        textView.onPageUndoComplete = { [weak self] in self?.refreshToolCursor() }
        inkView.onTipCursorChange = { [weak self] in self?.updateDocumentCursor() }
        positionLayers()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshToolCursor()
    }

    override func updateTrackingAreas() {
        if let toolTrackingArea { removeTrackingArea(toolTrackingArea) }
        toolTrackingArea = nil
        for area in cornerTrackingAreas { removeTrackingArea(area) }
        cornerTrackingAreas.removeAll()
        super.updateTrackingAreas()
        if activeTool != .text {
            let area = NSTrackingArea(rect: .zero, options: [.cursorUpdate, .activeInKeyWindow, .inVisibleRect],
                                      owner: self, userInfo: nil)
            addTrackingArea(area)
            toolTrackingArea = area
        }
        if paperView.cornerRadius > 0 {
            let visible = visibleRect
            for corner in PaperContour.corners(in: bounds) {
                let rect = visible.intersection(corner.quadrant)
                guard !rect.isEmpty else { continue }
                let area = NSTrackingArea(rect: rect, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow],
                                          owner: cornerTracker, userInfo: nil)
                addTrackingArea(area)
                cornerTrackingAreas.append(area)
            }
        }
    }

    override func resetCursorRects() {
        if let cursor = activePageCursor ?? (usesFloatingPage ? .iBeam : nil) { addCursorRect(visibleRect, cursor: cursor) }
    }

    override func cursorUpdate(with event: NSEvent) {
        // Updates from the top selection layer travel through this parent,
        // not through its sibling ink view.
        if isInPaperGutter(at: event.locationInWindow) { NSCursor.arrow.set(); return }
        let point = selectionView.convert(event.locationInWindow, from: nil)
        if activeTool == .select, let cursor = selectionView.tableDividerCursor(at: point) { cursor.set() }
        else if let cursor = activePageCursor { cursor.set() }
        else { super.cursorUpdate(with: event) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let location = convert(point, from: superview)
        return inputView(at: location, event: NSApp.currentEvent)
    }

    static func inputIsTablet(event: NSEvent?) -> Bool {
        event.map { $0.isPenPointEvent || $0.isPenProximityEvent } ?? false
    }

    func inputView(at location: NSPoint, event: NSEvent?) -> NSView? {
        guard containsPaper(at: location) else { return nil }
        if let addButton = quickAdd?.buttonHit(at: location) { return addButton }
        if activeTool.usesSelectionOverlay { return selectionView }
        if event?.type == .leftMouseDown {
            selectionController?.clearToolIndependentSelection()
        }
        // The active tool owns pointer routing. Text accepts mouse and tablet
        // caret selection; an attached or hovering pen never changes the tool.
        // Both native text and handwriting remain visible on the same paper.
        if activeTool == .text {
            onInputChange?("Keyboard / text")
            let target = textInput(at: location)
            if let editor = target as? NotesTextView, !editor.mathLayout.starts.isEmpty,
               let button = editor.equationControls.buttonHit(at: editor.convert(location, from: self)) {
                return button
            }
            return target
        }
        return inkView
    }

    func textInput(at location: NSPoint) -> NSView {
        if let box = subviews.reversed().first(where: { $0 is MacPageTextBoxView && $0.frame.contains(location) }) as? MacPageTextBoxView {
            return box.editor
        }
        if let equation = equationViews.values.first(where: { $0.frame.contains(location) }) { return equation }
        return textView
    }

    fileprivate func hideEquationControls() {
        if !textView.mathLayout.starts.isEmpty { textView.equationControls.hide() }
        for box in textBoxViews.values where !box.editor.mathLayout.starts.isEmpty { box.editor.equationControls.hide() }
    }

    func focus(tool: InkTool) {
        selectionController?.clearToolIndependentSelection()
        textView.breakUndoCoalescing()
        for box in textBoxViews.values { box.editor.breakUndoCoalescing() }
        // NSTextView's internal hover tracking also sets an I-beam. Retire
        // native text interaction while another tool owns the shared page.
        let editsText = inkView.isInputEnabled && tool == .text
        if !editsText { hideEquationControls() }
        for editor in [textView] + textBoxViews.values.map(\.editor) {
            editor.isEditable = editsText
            editor.isSelectable = editsText
        }
        if tool == .text { window?.makeFirstResponder(textView) }
        else if tool.usesSelectionOverlay { window?.makeFirstResponder(selectionView) }
        else { window?.makeFirstResponder(inkView) }
        refreshToolCursor()
    }

    /// Text keeps AppKit's native cursor handling. Every other tool owns the
    /// cursor over both blank paper and the text layers underneath its ink.
    var activePageCursor: NSCursor? {
        switch activeTool {
        case .text: nil
        case .select: .arrow
        case .lasso, .diagram, .textBox: .crosshair
        default: inkView.tipCursor()
        }
    }

    private var usesFloatingPage: Bool { (enclosingScrollView as? PageZoomScrollView)?.usesFloatingPage == true }

    func configurePaperBoundary(rounded: Bool) {
        let radius = rounded ? PaperContour.radius : 0
        guard paperView.cornerRadius != radius else { return }
        if rounded { wantsLayer = true }
        clipsToBounds = rounded
        if let layer {
            // The native rounded clip covers every paper layer, including
            // images and ink. AppKit keeps its usual scrolling backing.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.cornerCurve = .circular
            layer.cornerRadius = radius
            layer.masksToBounds = rounded
            CATransaction.commit()
        }
        paperView.cornerRadius = radius
        if !rounded { wantsLayer = false }
        updateTrackingAreas()
        window?.invalidateCursorRects(for: self)
    }

    private func containsPaper(at location: NSPoint) -> Bool {
        guard bounds.contains(location) else { return false }
        let radius = paperView.cornerRadius
        guard radius > 0 else { return true }
        let center = bounds.insetBy(dx: radius, dy: radius)
        let dx = max(center.minX - location.x, 0, location.x - center.maxX)
        let dy = max(center.minY - location.y, 0, location.y - center.maxY)
        return dx * dx + dy * dy <= radius * radius
    }

    func isInPaperGutter(at windowPoint: NSPoint) -> Bool {
        guard usesFloatingPage, let clip = enclosingScrollView?.contentView else { return false }
        return !containsPaper(at: convert(windowPoint, from: nil)) && clip.visibleRect.contains(clip.convert(windowPoint, from: nil))
    }

    fileprivate func updatePaperCornerCursor(with event: NSEvent) {
        guard let scroll = enclosingScrollView, let root = window?.contentView else { return }
        let point = event.locationInWindow
        let target = root.hitTest(root.superview?.convert(point, from: nil) ?? point)
        if let target, target.isDescendant(of: self), !isInPaperGutter(at: point) {
            if activeTool == .text { NSCursor.iBeam.set() }
            else { cursorUpdate(with: event) }
        } else if (target === scroll || target === scroll.contentView) && isInPaperGutter(at: point) {
            NSCursor.arrow.set()
        }
    }

    func overridingTextCursor(at windowPoint: NSPoint?) -> NSCursor? {
        guard let cursor = activePageCursor else { return nil }
        if let windowPoint, isInPaperGutter(at: windowPoint) { return .arrow }
        return cursor
    }

    func refreshToolCursor() {
        quickAdd?.hide()
        inkView.tool = activeTool == .text ? .pen : activeTool
        inkView.showsTipCursor = activeTool != .text && !activeTool.usesSelectionOverlay
        updateTrackingAreas()
        updateDocumentCursor()
        let cursorViews: [NSView] = [textView, inkView, selectionView] + textBoxViews.values.map(\.editor)
        for view in cursorViews {
            window?.invalidateCursorRects(for: view)
        }
        guard let window, window.isKeyWindow, !isHiddenOrHasHiddenAncestor,
              visibleRect.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) else { return }
        if isInPaperGutter(at: window.mouseLocationOutsideOfEventStream) { NSCursor.arrow.set(); return }
        let point = selectionView.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        let dividerCursor = activeTool == .select ? selectionView.tableDividerCursor(at: point) : nil
        (dividerCursor ?? activePageCursor ?? .iBeam).set()
    }

    @discardableResult
    func zoom(_ direction: PageZoomDirection) -> Bool {
        guard let scroll = enclosingScrollView, scroll.allowsMagnification else { return false }
        guard let next = direction.nextScale(from: scroll.magnification) else { return true }
        let target = min(scroll.maxMagnification, max(scroll.minMagnification, next))
        let center = NSPoint(x: visibleRect.midX, y: visibleRect.midY)
        scroll.setMagnification(target, centeredAt: center)
        refreshToolCursor()
        return true
    }

    fileprivate func updateDocumentCursor() {
        // A floating clip includes the surrounding desk. The document's own
        // cursor rectangles and tracking supply the tool only on its paper.
        enclosingScrollView?.documentCursor = usesFloatingPage ? .arrow : (activePageCursor ?? .iBeam)
        window?.invalidateCursorRects(for: self)
    }

    override func tabletProximity(with event: NSEvent) { inkView.tabletProximity(with: event) }

    // The ink view's responder chain reaches this shared document, so Cmd-V
    // also inserts an image while Pen/Pencil/Marker is the active tool.
    @objc func paste(_ sender: Any?) { selectionController?.perform(.paste) }

    /// Ink and page objects use this responder-chain action; native body and
    /// movable-text editors explicitly delegate here without affecting other fields.
    override func selectAll(_ sender: Any?) { _ = selectAllPageContent() }

    @discardableResult
    func selectAllPageContent() -> Bool {
        guard inkView.isInputEnabled, let selectionController else { return false }
        selectionController.perform(.selectAll)
        return true
    }

    func resizePaperToContent() {
        quickAdd?.contentDidChange()
        RuledTextLayout.attach(to: textView, paper: paperView.paper, pageOriginY: textView.frame.minY)
        let manager = textView.layoutManager
        if let container = textView.textContainer { manager?.ensureLayout(for: container) }
        let usedHeight = textView.textContainer.flatMap { manager?.usedRect(for: $0).height } ?? 0
        // AppKit may defer its layout manager's usedRect until a window draws.
        // Measure the attributed text too, so imports and offscreen PDF exports
        // grow correctly before their first display pass.
        let width = max(100, textView.bounds.width - textView.textContainerInset.width * 2
                        - (textView.textContainer?.lineFragmentPadding ?? 0) * 2)
        let measuredHeight = textView.attributedString().boundingRect(
            with: NSSize(width: width, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        ).height
        let textHeight = max(usedHeight, measuredHeight) + 104
        let inkHeight = inkView.strokes.lazy.flatMap(\.points).map(\.y).max().map { $0 + 80 } ?? 0
        let objectHeight = max(textBoxViews.values.map { $0.frame.maxY + 80 }.max() ?? 0,
                               equationViews.values.map { $0.frame.maxY + 80 }.max() ?? 0)
        // Page size is a resource boundary independent of archive validation.
        // Offscreen export and restored native state must never allocate a
        // document whose size is controlled by an extreme coordinate.
        let imageHeight = imageViews.values.map { $0.frame.maxY + 80 }.max() ?? 0
        let diagramHeight = diagramView.contentBounds.map { $0.maxY + 80 } ?? 0
        let finiteHeights = [textHeight, inkHeight, objectHeight, imageHeight, diagramHeight].filter(\.isFinite)
        let height = min(CGFloat(InkGeometryLimits.maximumPageDimension),
                         max(InkExport.paperSize.height, finiteHeights.max() ?? 0))
        if abs(frame.height - height) > 1 {
            setFrameSize(NSSize(width: InkExport.paperSize.width, height: height))
            (enclosingScrollView as? PageZoomScrollView)?.updateFittedZoom()
        }
        positionLayers()
        enclosingScrollView?.contentView.scroll(to: enclosingScrollView?.contentView.bounds.origin ?? .zero)
    }

    private func positionLayers() {
        paperView.frame = bounds
        diagramView.frame = bounds
        inkView.frame = bounds
        selectionView.frame = bounds
        textView.frame = NSRect(x: 40, y: 40, width: bounds.width - 80, height: bounds.height - 80)
        textView.textContainer?.containerSize = NSSize(width: textView.bounds.width, height: CGFloat.greatestFiniteMagnitude)
        RuledTextLayout.attach(to: textView, paper: paperView.paper, pageOriginY: textView.frame.minY)
    }
}

/// Center a smaller magnified document by moving the clip origin, preserving
/// the page's coordinate space, responder chain and native cursor ownership.
@MainActor
final class CenteredPageClipView: NSClipView {
    var honorsFloatingInsets = false

    override func scroll(to point: NSPoint) {
        // NSClipView.scroll(to:) does not call constrainBoundsRect itself.
        // Programmatic page updates must obey the same centering as zooming.
        super.scroll(to: constrainBoundsRect(NSRect(origin: point, size: bounds.size)).origin)
    }

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var constrained = super.constrainBoundsRect(proposedBounds)
        guard let document = documentView else { return constrained }
        let visible = visibleRect
        let inset = honorsFloatingInsets ? contentInsets : NSEdgeInsets()
        if document.frame.width + inset.left + inset.right < proposedBounds.width {
            let center = bounds.width > 0 && !visible.isEmpty ? (visible.midX - bounds.minX) / bounds.width : 0.5
            constrained.origin.x = document.frame.midX - proposedBounds.width * center - (inset.left - inset.right) / 2
        }
        if document.frame.height + inset.top + inset.bottom < proposedBounds.height {
            let center = bounds.height > 0 && !visible.isEmpty ? (visible.midY - bounds.minY) / bounds.height : 0.5
            constrained.origin.y = document.frame.midY - proposedBounds.height * center - (inset.top - inset.bottom) / 2
        }
        return constrained
    }
}

private enum PaperContour {
    static let radius: CGFloat = 28

    static func corners(in bounds: NSRect) -> [(quadrant: NSRect, center: NSPoint)] {
        let right = bounds.maxX - radius
        let bottom = bounds.maxY - radius
        return [
            (NSRect(x: bounds.minX, y: bounds.minY, width: radius, height: radius),
             NSPoint(x: bounds.minX + radius, y: bounds.minY + radius)),
            (NSRect(x: right, y: bounds.minY, width: radius, height: radius),
             NSPoint(x: right, y: bounds.minY + radius)),
            (NSRect(x: bounds.minX, y: bottom, width: radius, height: radius),
             NSPoint(x: bounds.minX + radius, y: bottom)),
            (NSRect(x: right, y: bottom, width: radius, height: radius),
             NSPoint(x: right, y: bottom)),
        ]
    }
}

@MainActor
private final class PaperCornerTracker: NSResponder {
    private weak var page: UnifiedMacPageView?

    init(page: UnifiedMacPageView) {
        self.page = page
        super.init()
    }

    required init?(coder: NSCoder) { return nil }

    override func mouseEntered(with event: NSEvent) { page?.updatePaperCornerCursor(with: event) }
    override func mouseMoved(with event: NSEvent) { page?.updatePaperCornerCursor(with: event) }
    override func mouseExited(with event: NSEvent) { page?.updatePaperCornerCursor(with: event) }
}

@MainActor
final class UnifiedMacPaperView: NSView {
    private static let lightShadow = NSGradient(starting: NSColor.black.withAlphaComponent(0.18), ending: .clear)
    private static let darkShadow = NSGradient(starting: NSColor.white.withAlphaComponent(0.15), ending: .clear)
    var cornerRadius: CGFloat = 0 { didSet { if oldValue != cornerRadius { needsDisplay = true } } }
    var paper: InkPaper = .dotted
    var pageTemplate: PageTemplate = .none { didSet { if oldValue != pageTemplate { needsDisplay = true } } }
    var templateLinePattern: LinePattern = .solid { didSet { if oldValue != templateLinePattern { needsDisplay = true } } }
    var theme: PageTheme = .light {
        didSet { if theme != oldValue { needsDisplay = true } }
    }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { cornerRadius == 0 }
    override func draw(_ dirtyRect: NSRect) {
        let dirty = dirtyRect.intersection(bounds)
        guard !dirty.isEmpty else { return }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if cornerRadius > 0 {
            NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius).addClip()
        }
        InkRenderer.draw(strokes: [], paper: paper, in: dirty, theme: theme,
                         pageTemplate: pageTemplate, templateLinePattern: templateLinePattern, pageBounds: bounds)
        let depth: CGFloat = 8
        guard cornerRadius > 0, !bounds.insetBy(dx: cornerRadius, dy: cornerRadius).contains(dirty),
              let shadow = theme.isDark ? Self.darkShadow : Self.lightShadow else { return }

        // Straight gradients meet radial gradients at the tangents. Every
        // part of the shadow uses the same rounded silhouette as the paper.
        let interior = bounds.insetBy(dx: cornerRadius, dy: cornerRadius)
        let edges: [(band: NSRect, start: NSPoint, end: NSPoint)] = [
            (NSRect(x: bounds.minX, y: interior.minY, width: depth, height: interior.height),
             NSPoint(x: bounds.minX, y: dirty.midY), NSPoint(x: bounds.minX + depth, y: dirty.midY)),
            (NSRect(x: bounds.maxX - depth, y: interior.minY, width: depth, height: interior.height),
             NSPoint(x: bounds.maxX, y: dirty.midY), NSPoint(x: bounds.maxX - depth, y: dirty.midY)),
            (NSRect(x: interior.minX, y: bounds.minY, width: interior.width, height: depth),
             NSPoint(x: dirty.midX, y: bounds.minY), NSPoint(x: dirty.midX, y: bounds.minY + depth)),
            (NSRect(x: interior.minX, y: bounds.maxY - depth, width: interior.width, height: depth),
             NSPoint(x: dirty.midX, y: bounds.maxY), NSPoint(x: dirty.midX, y: bounds.maxY - depth)),
        ]
        for edge in edges where dirty.intersects(edge.band) {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: dirty.intersection(edge.band)).addClip()
            shadow.draw(from: edge.start, to: edge.end, options: [])
            NSGraphicsContext.restoreGraphicsState()
        }
        for corner in PaperContour.corners(in: bounds) where dirty.intersects(corner.quadrant) {
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: dirty.intersection(corner.quadrant)).addClip()
            shadow.draw(fromCenter: corner.center, radius: cornerRadius,
                        toCenter: corner.center, radius: cornerRadius - depth, options: [])
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}
#endif
