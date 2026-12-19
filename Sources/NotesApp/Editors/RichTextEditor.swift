import SwiftUI
import NotesCore

enum RichTextCommand: String, CaseIterable {
    case bold, italic, underline, heading, body, bullet, checklist
}

#if os(macOS)
import AppKit

/// An AppKit text system keeps typing, selection, spelling and undo native.
struct RichTextEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var rtfData: Data?
    var theme: PageTheme = .light
    var onChange: ((String, Data?) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let editor = Self.makeNativeTextView()
        editor.delegate = context.coordinator
        editor.isEditable = context.environment.isEnabled
        scrollView.documentView = editor
        context.coordinator.load(text: text, rtf: rtfData, into: editor)
        return scrollView
    }

    static func makeNativeTextView() -> NotesTextView {
        let editor = NotesTextView(frame: NSRect(x: 0, y: 0, width: 640, height: 480))
        editor.isRichText = true
        editor.importsGraphics = false
        editor.allowsUndo = true
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = true
        editor.isAutomaticLinkDetectionEnabled = true
        editor.isAutomaticQuoteSubstitutionEnabled = true
        editor.usesFindPanel = true
        editor.usesFontPanel = true
        editor.usesRuler = true
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.minSize = .zero
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        editor.textContainerInset = NSSize(width: 30, height: 26)
        editor.font = .systemFont(ofSize: 16)
        editor.textColor = .textColor
        editor.backgroundColor = .textBackgroundColor
        editor.usesAdaptiveColorMappingForDarkAppearance = false
        editor.setAccessibilityLabel("Page text")
        editor.setAccessibilityHelp("Rich text editor. Use the Format menu to style selected text.")
        return editor
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let editor = scrollView.documentView as? NSTextView else { return }
        editor.isEditable = context.environment.isEnabled
        if context.coordinator.lastText != text || context.coordinator.lastRTF != rtfData || context.coordinator.lastTheme != theme {
            let contentChanged = context.coordinator.lastText != text || context.coordinator.lastRTF != rtfData
            context.coordinator.load(text: text, rtf: rtfData, into: editor)
            if contentChanged { editor.undoManager?.removeAllActions() }
        }
    }

    static func perform(_ command: RichTextCommand) {
        // Toolbar controls can temporarily hold focus; remember only our editor,
        // never a title/search field's shared Cocoa field editor.
        let firstResponder = NSApp.keyWindow?.firstResponder
        if let fieldEditor = firstResponder as? NSTextView, !(fieldEditor is NotesTextView) { return }
        guard let editor = firstResponder as? NotesTextView ?? NotesTextView.activeEditor,
              editor.isEditable, editor.window != nil, !editor.isHiddenOrHasHiddenAncestor,
              NSApp.keyWindow == nil || editor.window === NSApp.keyWindow else { return }
        switch command {
        case .bold, .italic:
            let manager = NSFontManager.shared
            let range = editor.selectedRange()
            let font: NSFont
            if range.location < editor.attributedString().length,
               let selectedFont = editor.attributedString().attribute(.font, at: range.location, effectiveRange: nil) as? NSFont {
                font = selectedFont
            } else {
                font = editor.typingAttributes[.font] as? NSFont ?? .systemFont(ofSize: 16)
            }
            manager.setSelectedFont(font, isMultiple: range.length > 0)
            let trait: NSFontTraitMask = command == .bold ? .boldFontMask : .italicFontMask
            let sender = NSMenuItem()
            sender.tag = Int(trait.rawValue)
            let previousTarget = manager.target
            let previousAction = manager.action
            manager.target = editor
            manager.action = #selector(NSTextView.changeFont(_:))
            defer { manager.target = previousTarget; manager.action = previousAction }
            if manager.traits(of: font).contains(trait) {
                manager.removeFontTrait(sender)
            } else {
                manager.addFontTrait(sender)
            }
        case .underline:
            editor.underline(nil)
        case .heading, .body:
            let font = command == .heading
                ? NSFont.systemFont(ofSize: 26, weight: .semibold)
                : NSFont.systemFont(ofSize: 16)
            let range = editor.selectedRange()
            if range.length > 0 {
                guard editor.shouldChangeText(in: range, replacementString: nil) else { return }
                editor.textStorage?.addAttribute(.font, value: font, range: range)
                editor.didChangeText()
            } else {
                editor.typingAttributes[.font] = font
            }
            editor.pageTextFormatting?.recordSize(Int(font.pointSize))
        case .bullet, .checklist:
            let string = editor.string as NSString
            let selected = editor.selectedRange()
            let lineRange = string.lineRange(for: NSRange(location: min(selected.location, string.length), length: 0))
            let line = string.substring(with: lineRange)
            if command == .checklist, line.hasPrefix("☐ ") || line.hasPrefix("☑ ") {
                let replacement = line.hasPrefix("☐ ") ? "☑ " : "☐ "
                editor.insertText(replacement, replacementRange: NSRange(location: lineRange.location, length: 2))
            } else {
                editor.insertText(command == .bullet ? "• " : "☐ ", replacementRange: NSRange(location: lineRange.location, length: 0))
            }
        }
        RuledTextLayout.refresh(editor)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RichTextEditor
        var lastText: String?
        var lastRTF: Data?
        var lastTheme: PageTheme?
        private var isLoading = false
        private weak var editor: NSTextView?
        private var undoObservers: [NSObjectProtocol] = []

        init(_ parent: RichTextEditor) {
            self.parent = parent
            super.init()
            // Cocoa can replay an undo directly into text storage without
            // delivering NSTextViewDelegate.textDidChange on every SDK.
            for name in [Notification.Name.NSUndoManagerDidUndoChange, Notification.Name.NSUndoManagerDidRedoChange] {
                undoObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                    MainActor.assumeIsolated {
                        guard let self, let editor = self.editor,
                              let manager = notification.object as? UndoManager,
                              manager === editor.undoManager else { return }
                        // The page manager also undoes objects and ink. Those
                        // actions must not serialize unchanged native text and
                        // materialize RTF for a legacy plain-text snapshot.
                        guard !self.matchesLastLoadedCanonicalText(editor) else { return }
                        self.persist(editor)
                    }
                })
            }
        }

        deinit {
            for observer in undoObservers { NotificationCenter.default.removeObserver(observer) }
        }

        func load(text: String, rtf: Data?, into editor: NSTextView) {
            self.editor = editor
            isLoading = true
            defer { isLoading = false }
            let selected = editor.selectedRange()
            let canonical: NSAttributedString
            if let rtf,
               let richText = ThemeTextAttributes.readRTF(rtf, text: text) {
                canonical = richText
            } else {
                canonical = NSAttributedString(string: text, attributes: [
                    .font: NSFont.systemFont(ofSize: 16), .foregroundColor: ThemeTextAttributes.color(PageTheme.light.textHex)
                ])
            }
            editor.appearance = NSAppearance(named: parent.theme.isDark ? .darkAqua : .aqua)
            editor.backgroundColor = ThemeTextAttributes.color(parent.theme.paperHex)
            let display = ThemeTextAttributes.display(canonical, theme: parent.theme)
            let styled = (editor as? NotesTextView).map {
                MarkdownPresentation.highlighted(display, in: $0, theme: parent.theme)
            } ?? display
            editor.textStorage?.setAttributedString(styled)
            editor.setSelectedRange(ThemeTextAttributes.clipped(selected, length: (text as NSString).length))
            editor.typingAttributes[.foregroundColor] = ThemeTextAttributes.color(parent.theme.resolvedInkHex(PageTheme.light.textHex))
            editor.typingAttributes[ThemeTextAttributes.canonicalColorKey] = ThemeTextAttributes.color(PageTheme.light.textHex)
            (editor as? PageNativeTextView)?.formattingTheme = parent.theme
            lastText = text
            lastRTF = rtf
            lastTheme = parent.theme
            MarkdownPresentation.highlight(editor, theme: parent.theme)
            if let view = editor as? NotesTextView { view.mathLayout.update(in: view, reload: true) }
            RuledTextLayout.refresh(editor)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let editor = notification.object as? NotesTextView else { return }
            if !isLoading, editor.string == lastText {
                MarkdownPresentation.updateFenceVisibility(in: editor)
                if editor.mathLayout.update(in: editor) { (editor.superview as? MacPageTextBoxView)?.resizeAfterMathEdit() }
            }
            editor.pageTextFormatting?.scheduleRefresh()
        }

        func textDidEndEditing(_ notification: Notification) {
            if let editor = notification.object as? NotesTextView, editor.mathLayout.update(in: editor, endEditing: true) {
                (editor.superview as? MacPageTextBoxView)?.resizeAfterMathEdit()
            }
        }

        func textDidChange(_ notification: Notification) {
            guard !isLoading, let editor = notification.object as? NSTextView else { return }
            persist(editor)
        }

        private func matchesLastLoadedCanonicalText(_ editor: NSTextView) -> Bool {
            guard let lastText, editor.string == lastText else { return false }
            let expected: NSAttributedString
            if let lastRTF,
               let rich = ThemeTextAttributes.readRTF(lastRTF, text: lastText) {
                expected = rich
            } else {
                expected = NSAttributedString(string: lastText, attributes: [
                    .font: NSFont.systemFont(ofSize: 16),
                    .foregroundColor: ThemeTextAttributes.color(PageTheme.light.textHex)
                ])
            }
            // Native text storage fixes fallback fonts (including Unicode and
            // emoji) and paragraph attributes during layout. Apply those same
            // fixes to the expected value; real font/paragraph differences in
            // an undo must still differ after this normalization.
            let expectedStorage = NSTextStorage(attributedString:
                ThemeTextAttributes.display(expected, theme: parent.theme))
            expectedStorage.fixAttributes(in: NSRange(location: 0, length: expectedStorage.length))
            func comparisonValue(_ source: NSAttributedString) -> NSAttributedString {
                let value = NSMutableAttributedString(attributedString:
                    ThemeTextAttributes.canonical(source, theme: parent.theme))
                // Layout records a font-substitution provenance attribute for
                // some Unicode runs. It is not a user formatting change; retain
                // the actual NSFont and every other attribute in the comparison.
                value.removeAttribute(NSAttributedString.Key("NSOriginalFont"),
                                      range: NSRange(location: 0, length: value.length))
                return value
            }
            return comparisonValue(editor.attributedString()).isEqual(to: comparisonValue(expectedStorage))
        }

        private func persist(_ editor: NSTextView) {
            guard !isLoading else { return }
            let text = editor.string
            let canonical = ThemeTextAttributes.canonical(editor.attributedString(), theme: parent.theme)
            let rtf = ThemeTextAttributes.rtf(canonical)
            guard text != lastText || rtf != lastRTF else { return }
            refreshDisplay(editor, canonical: canonical)
            lastText = text
            lastRTF = rtf
            if let onChange = parent.onChange {
                onChange(text, rtf)
            } else {
                parent.text = text
                parent.rtfData = rtf
            }
        }

        func refreshDisplay(_ editor: NSTextView, canonical: NSAttributedString? = nil) {
            guard !isLoading, !editor.hasMarkedText() else { return }
            let canonical = canonical ?? ThemeTextAttributes.canonical(editor.attributedString(), theme: parent.theme)
            let themed = ThemeTextAttributes.display(canonical, theme: parent.theme)
            let display = (editor as? NotesTextView).map {
                MarkdownPresentation.highlighted(themed, in: $0, theme: parent.theme)
            } ?? themed
            if !editor.attributedString().isEqual(to: display) {
                isLoading = true
                let selected = editor.selectedRange()
                let undo = editor.undoManager
                let registering = undo?.isUndoRegistrationEnabled == true
                if registering { undo?.disableUndoRegistration() }
                if let storage = editor.textStorage { ThemeTextAttributes.applyDisplayAttributes(display, to: storage) }
                editor.setSelectedRange(ThemeTextAttributes.clipped(selected, length: display.length))
                if registering { undo?.enableUndoRegistration() }
                isLoading = false
            }
            MarkdownPresentation.highlight(editor, theme: parent.theme)
            if let view = editor as? NotesTextView { view.mathLayout.update(in: view, reload: true) }
        }
    }
}

@MainActor
final class NotesTextView: NSTextView {
    var markdown = MarkdownDocument("")
    var revealedFence: NSRange?
    var codeBlockRanges: [NSRange] = [] {
        didSet { if oldValue != codeBlockRanges { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        if !drawsBackground { drawCodeBlocks(in: dirtyRect) }
        super.draw(dirtyRect)
        for (formula, frame) in mathLayout.placements(in: self) where frame.intersects(dirtyRect) {
            formula.image.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
    }

    let mathLayout = MarkdownMathLayout()
    lazy var equationControls = MarkdownEquationControls(self)
    private(set) var equationPopover: NSPopover?

    override func mouseDown(with event: NSEvent) {
        if !mathLayout.starts.isEmpty && equationControls.handleMouseDown(event) { return }
        super.mouseDown(with: event)
    }

    func openEquationEditor(for range: NSRange, at frame: CGRect) {
        guard isEditable, let draft = MarkdownEquationDraft(editor: self, range: range) else { return }
        equationPopover?.close()
        let popover = NSPopover()
        popover.behavior = .transient
        let panel = MarkdownEquationPanel(draft: draft) { [weak popover] in popover?.performClose(nil) }
        popover.contentViewController = NSHostingController(rootView: panel)
        equationPopover = popover
        popover.show(relativeTo: frame, of: self, preferredEdge: .maxY)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        if drawsBackground { drawCodeBlocks(in: rect) }
    }

    private func drawCodeBlocks(in dirtyRect: NSRect) {
        guard !codeBlockRanges.isEmpty else { return }
        NSGraphicsContext.saveGraphicsState()
        MarkdownPresentation.blockColor(formattingTheme).setFill()
        for rect in MarkdownPresentation.blockRects(in: self) where rect.intersects(dirtyRect) {
            NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    weak var pageTextFormatting: PageTextFormatting?
    var formattingTheme: PageTheme = .light
    private var performingTextCommand = false

    override func insertText(_ string: Any, replacementRange: NSRange) {
        if let text = string as? String, !hasMarkedText() {
            pageTextFormatting?.prepareTyping(in: self)
            if MarkdownTyping.handlesInsertion(text),
               replacementRange.location == NSNotFound || replacementRange == selectedRange(),
               applyMarkdown(.insert(text)) { return }
        }
        super.insertText(string, replacementRange: replacementRange)
    }

    override func insertNewline(_ sender: Any?) {
        if !applyMarkdown(.insert("\n")) { super.insertNewline(sender) }
    }

    override func deleteBackward(_ sender: Any?) {
        if !applyMarkdown(.backspace) { super.deleteBackward(sender) }
    }

    private func applyMarkdown(_ input: MarkdownTyping.Input) -> Bool {
        guard !performingTextCommand, isEditable, !hasMarkedText(), selectedRanges.count == 1,
              undoManager?.isUndoing != true, undoManager?.isRedoing != true,
              let storage = textStorage,
              let edit = MarkdownTyping.edit(input, in: string, selection: selectedRange()) else { return false }
        if !edit.movesCaretOnly {
            performingTextCommand = true
            defer { performingTextCommand = false }
            let expected = storage.length - edit.range.length + edit.replacement.utf16.count
            breakUndoCoalescing()
            if edit.wrapsSelection {
                // insertText normalizes point sizes to the current typing
                // attributes. Preserve every run inside the two delimiters.
                guard shouldChangeText(in: edit.range, replacementString: edit.replacement) else { return true }
                let replacement = NSMutableAttributedString(string: edit.replacement, attributes: typingAttributes)
                replacement.replaceCharacters(in: NSRange(location: 1, length: edit.range.length),
                                              with: storage.attributedSubstring(from: edit.range))
                storage.replaceCharacters(in: edit.range, with: replacement)
                didChangeText()
            } else {
                super.insertText(edit.replacement, replacementRange: edit.range)
            }
            breakUndoCoalescing()
            guard storage.length == expected else { return true }
        }
        setSelectedRange(edit.selection)
        scrollRangeToVisible(edit.selection)
        return true
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if !hasMarkedText() { pageTextFormatting?.prepareTyping(in: self) }
        let previous = performingTextCommand
        performingTextCommand = true
        defer { performingTextCommand = previous }
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }

    override func unmarkText() {
        // AppKit can send the committed text to insertText after clearing
        // hasMarkedText. Keep the entire composition outside Markdown edits.
        let previous = performingTextCommand
        performingTextCommand = true
        defer { performingTextCommand = previous }
        let wasMarked = hasMarkedText()
        super.unmarkText()
        if wasMarked { (delegate as? RichTextEditor.Coordinator)?.refreshDisplay(self) }
    }

    // A single spell-check pass can cover both prose and source code. Filter
    // replacements and spelling marks in code, preserving prose settings.
    private func allowsCheckingResult(_ result: NSTextCheckingResult) -> Bool {
        let substitutions: NSTextCheckingResult.CheckingType = [.quote, .dash, .replacement, .correction, .spelling, .grammar]
        return substitutions.intersection(result.resultType).isEmpty || !markdown.isInCodeBlock(at: result.range.location)
    }

    override func handleTextCheckingResults(_ results: [NSTextCheckingResult], forRange range: NSRange,
                                            types checkingTypes: NSTextCheckingTypes,
                                            options: [NSSpellChecker.OptionKey: Any],
                                            orthography: NSOrthography, wordCount: Int) {
        super.handleTextCheckingResults(results.filter(allowsCheckingResult), forRange: range, types: checkingTypes,
                                        options: options, orthography: orthography, wordCount: wordCount)
    }

    // Late native cursor updates must follow the tool that owns the page.
    var pageCursorProvider: ((NSPoint?) -> NSCursor?)?
    var onPageSelectAll: (() -> Bool)?
    var canSelectAllPage: (() -> Bool)?
    var allowsPageTextUndo: (() -> Bool)?
    var onPageUndoComplete: (() -> Void)?

    override func resetCursorRects() {
        // The ink/selection layer covers the page in these modes. Avoid an
        // overlapping text rectangle that could cache an old nib width/zoom.
        if pageCursorProvider?(nil) == nil { super.resetCursorRects() }
    }

    override func cursorUpdate(with event: NSEvent) {
        if let cursor = pageCursorProvider?(event.locationInWindow) { cursor.set() }
        else { super.cursorUpdate(with: event) }
    }

    var usesRuledPaper = false
    override var textContainerOrigin: NSPoint {
        var origin = super.textContainerOrigin
        // Vertically resizable text views otherwise subtract the first used
        // fragment's padding, cancelling its page-aligned baseline phase.
        if usesRuledPaper { origin.y = textContainerInset.height }
        return origin
    }
    static weak var activeEditor: NotesTextView?
    var pageUndoManager: UndoManager? {
        didSet {
            guard pageUndoManager !== oldValue else { return }
            if let state = undoInteractionState {
                undoInteractionState = nil
                isEditable = state.editable
                isSelectable = state.selectable
            }
            for observer in pageUndoObservers { NotificationCenter.default.removeObserver(observer) }
            pageUndoObservers = []
            guard let pageUndoManager else { return }
            for name in [Notification.Name.NSUndoManagerWillUndoChange, .NSUndoManagerWillRedoChange] {
                pageUndoObservers.append(NotificationCenter.default.addObserver(forName: name, object: pageUndoManager, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, !self.isEditable, self.allowsPageTextUndo?() == true else { return }
                        self.undoInteractionState = (self.isEditable, self.isSelectable)
                        // AppKit's native text undo refuses edits to a read-only
                        // text view. Allow only this synchronous history action.
                        self.isEditable = true
                    }
                })
            }
            for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                pageUndoObservers.append(NotificationCenter.default.addObserver(forName: name, object: pageUndoManager, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, let state = self.undoInteractionState else { return }
                        self.undoInteractionState = nil
                        self.isEditable = state.editable
                        self.isSelectable = state.selectable
                        self.onPageUndoComplete?()
                        self.window?.invalidateCursorRects(for: self)
                        if let window = self.window, window.isKeyWindow, !self.isHiddenOrHasHiddenAncestor,
                           self.visibleRect.contains(self.convert(window.mouseLocationOutsideOfEventStream, from: nil)) {
                            self.pageCursorProvider?(window.mouseLocationOutsideOfEventStream)?.set()
                        }
                    }
                })
            }
        }
    }
    private var pageUndoObservers: [NSObjectProtocol] = []
    private var undoInteractionState: (editable: Bool, selectable: Bool)?
    deinit { for observer in pageUndoObservers { NotificationCenter.default.removeObserver(observer) } }
    override var undoManager: UndoManager? { pageUndoManager ?? super.undoManager }
    var onPagePaste: (() -> Bool)?
    var canPastePage: (() -> Bool)?
    override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(paste(_:)), canPastePage?() == true { return true }
        if menuItem.action == #selector(selectAll(_:)), canSelectAllPage?() == true { return true }
        return super.validateMenuItem(menuItem)
    }
    override func paste(_ sender: Any?) {
        let previous = performingTextCommand
        performingTextCommand = true
        defer { performingTextCommand = previous }
        if onPagePaste?() == true { return }
        super.paste(sender)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        let previous = performingTextCommand
        performingTextCommand = true
        defer { performingTextCommand = previous }
        super.pasteAsPlainText(sender)
    }
    override func selectAll(_ sender: Any?) {
        if onPageSelectAll?() == true { return }
        super.selectAll(sender)
    }
    var onTabletProximity: ((NSEvent) -> Void)?
    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            Self.activeEditor = self
            pageTextFormatting?.scheduleRefresh()
        }
        return accepted
    }

    override func tabletProximity(with event: NSEvent) {
        onTabletProximity?(event)
    }
}

extension NotesTextView {
    static func checkMarkdownTyping() throws -> Int {
        _ = NSApplication.shared
        var count = 0
        func check(_ condition: Bool, _ reason: String) throws {
            guard condition else { throw LibraryError.invalidData("Markdown typing failed at " + reason) }
            count += 1
        }
        let frame = NSRect(x: -3000, y: -3000, width: 500, height: 300)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let body = RichTextEditor.makeNativeTextView()
        let box = MacPageTextBoxView(frame: NSRect(origin: .zero, size: frame.size))
        for editor in [body, box.editor] {
            window.contentView = editor === body ? body : box
            let seed = "-- 🧪\n```swift\nfoo"
            editor.string = seed
            let start = (seed as NSString).length
            editor.setSelectedRange(NSRange(location: start, length: 0))
            try check(window.makeFirstResponder(editor), "focus")
            let history = UndoManager()
            history.groupsByEvent = false
            editor.pageUndoManager = history
            defer { editor.pageUndoManager = nil; history.removeAllActions() }
            func edit(_ command: () -> Void) {
                history.beginUndoGrouping()
                command()
                editor.breakUndoCoalescing()
                history.endUndoGrouping()
            }
            func type(_ value: String) {
                edit { editor.insertText(value, replacementRange: editor.selectedRange()) }
            }
            type("(")
            try check(editor.string == seed + "()" && editor.selectedRange().location == start + 1, "pair")
            history.undo()
            try check(editor.string == seed, "pair undo")
            history.redo()
            try check(editor.string == seed + "()", "pair redo")
            editor.setSelectedRange(NSRange(location: start + 1, length: 0))
            type("[")
            edit { editor.deleteBackward(nil) }
            try check(editor.string == seed + "()" && editor.selectedRange().location == start + 1, "paired delete")
            type(")")
            try check(editor.string == seed + "()" && editor.selectedRange().location == start + 2, "skip existing closer")
            type("{")
            edit { editor.insertNewline(nil) }
            try check(editor.string == seed + "(){\n    \n}" && editor.selectedRange().location == start + 8, "indent")
            type("\"")
            try check(editor.string.hasSuffix("{\n    \"\"\n}"), "straight quotes")
            editor.markdown = MarkdownDocument(editor.string)
            let quote = NSTextCheckingResult.quoteCheckingResult(
                range: NSRange(location: editor.selectedRange().location - 1, length: 1), replacementString: "“")
            let prose = NSTextCheckingResult.dashCheckingResult(
                range: NSRange(location: 0, length: 2), replacementString: "—")
            try check(!editor.allowsCheckingResult(quote) && editor.allowsCheckingResult(prose), "smart replacements")
            editor.setSelectedRange(NSRange(location: start - 3, length: 3))
            editor.textStorage?.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: 23), range: editor.selectedRange())
            type("[")
            let selection = editor.selectedRange()
            let font = editor.textStorage?.attribute(.font, at: selection.location, effectiveRange: nil) as? NSFont
            try check(editor.string.contains("[foo]") && selection == NSRange(location: start - 2, length: 3)
                      && font?.pointSize == 23, "wrapped attributed selection")
            history.undo()
            try check(editor.string.contains("foo()"), "wrap undo")
            history.redo()
            let restored = editor.textStorage?.attribute(.font, at: selection.location, effectiveRange: nil) as? NSFont
            try check(editor.string.contains("[foo]") && restored?.pointSize == 23, "wrap redo")
            editor.setSelectedRange(NSRange(location: (editor.string as NSString).length, length: 0))
            let pasteboard = NSPasteboard.withUniqueName()
            defer { pasteboard.releaseGlobally() }
            let prior = editor.string
            try check(pasteboard.setString("(", forType: .string), "private text pasteboard")
            edit { _ = editor.readSelection(from: pasteboard) }
            try check(editor.string == prior + "(", "single-character paste")
            edit {
                editor.setMarkedText("[", selectedRange: NSRange(location: 1, length: 0),
                                     replacementRange: editor.selectedRange())
            }
            try check(editor.string == prior + "([" && editor.hasMarkedText(), "marked text stays unpaired")
            edit { editor.unmarkText() }
            try check(editor.string == prior + "([" && !editor.hasMarkedText(), "marked commit stays unpaired")
            type("\n```\n* item")
            edit { editor.insertNewline(nil) }
            try check(editor.string.hasSuffix("* item\n* "), "bullet continuation")
            edit { editor.insertNewline(nil) }
            try check(editor.string.hasSuffix("* item\n"), "exit empty bullet")
            type("(")
            try check(editor.string.hasSuffix("* item\n("), "ordinary typing outside code")
        }
        return count
    }
}

#elseif os(iOS)
import UIKit

struct RichTextEditor: UIViewRepresentable {
    @Binding var text: String
    @Binding var rtfData: Data?
    var theme: PageTheme = .light
    var onChange: ((String, Data?) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let editor = UITextView()
        editor.delegate = context.coordinator
        editor.isEditable = context.environment.isEnabled
        editor.allowsEditingTextAttributes = true
        editor.alwaysBounceVertical = true
        editor.font = .preferredFont(forTextStyle: .body)
        editor.adjustsFontForContentSizeCategory = true
        editor.textContainerInset = UIEdgeInsets(top: 24, left: 24, bottom: 32, right: 24)
        editor.backgroundColor = .systemBackground
        editor.accessibilityLabel = "Page text"
        context.coordinator.load(text: text, rtf: rtfData, into: editor)
        return editor
    }

    func updateUIView(_ editor: UITextView, context: Context) {
        context.coordinator.parent = self
        editor.isEditable = context.environment.isEnabled
        if context.coordinator.lastText != text || context.coordinator.lastRTF != rtfData || context.coordinator.lastTheme != theme {
            context.coordinator.load(text: text, rtf: rtfData, into: editor)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: RichTextEditor
        var lastText: String?
        var lastRTF: Data?
        var lastTheme: PageTheme?
        private var isLoading = false
        private weak var editor: UITextView?
        private var undoObservers: [NSObjectProtocol] = []

        init(_ parent: RichTextEditor) {
            self.parent = parent
            super.init()
            for name in [Notification.Name.NSUndoManagerDidUndoChange, Notification.Name.NSUndoManagerDidRedoChange] {
                undoObservers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                    MainActor.assumeIsolated {
                        guard let self, let editor = self.editor,
                              let manager = notification.object as? UndoManager,
                              manager === editor.undoManager else { return }
                        self.textViewDidChange(editor)
                    }
                })
            }
        }

        deinit {
            for observer in undoObservers { NotificationCenter.default.removeObserver(observer) }
        }

        func load(text: String, rtf: Data?, into editor: UITextView) {
            self.editor = editor
            isLoading = true
            defer { isLoading = false }
            let selected = editor.selectedRange
            let canonical: NSAttributedString
            if let rtf,
               let richText = ThemeTextAttributes.readRTF(rtf, text: text) {
                canonical = richText
            } else {
                canonical = NSAttributedString(string: text, attributes: [
                    .font: UIFont.preferredFont(forTextStyle: .body), .foregroundColor: ThemeTextAttributes.color(PageTheme.light.textHex)
                ])
            }
            editor.overrideUserInterfaceStyle = parent.theme.isDark ? .dark : .light
            let display = ThemeTextAttributes.display(canonical, theme: parent.theme)
            editor.attributedText = (editor as? IOSPageTextView).map {
                MarkdownPresentation.highlighted(display, in: $0, theme: parent.theme)
            } ?? display
            editor.selectedRange = ThemeTextAttributes.clipped(selected, length: canonical.length)
            editor.typingAttributes[.foregroundColor] = ThemeTextAttributes.color(parent.theme.resolvedInkHex(PageTheme.light.textHex))
            editor.typingAttributes[ThemeTextAttributes.canonicalColorKey] = ThemeTextAttributes.color(PageTheme.light.textHex)
            (editor as? PageNativeTextView)?.formattingTheme = parent.theme
            lastText = text
            lastRTF = rtf
            lastTheme = parent.theme
            if let view = editor as? IOSPageTextView { view.mathLayout.update(in: view, reload: true) }
            RuledTextLayout.refresh(editor)
        }

        func textViewDidChangeSelection(_ editor: UITextView) {
            guard let view = editor as? IOSPageTextView else { return }
            if !isLoading, view.text == lastText, view.mathLayout.update(in: view) {
                (view.superview as? IOSTextBoxView)?.resize()
            }
            if !isLoading, view.revealedFence != MarkdownPresentation.editingFence(in: view) {
                refreshDisplay(editor)
            }
            view.pageTextFormatting?.scheduleRefresh()
        }

        func textViewDidEndEditing(_ editor: UITextView) {
            if let view = editor as? IOSPageTextView, view.mathLayout.update(in: view, endEditing: true) {
                (view.superview as? IOSTextBoxView)?.resize()
            }
        }

        func textViewDidChange(_ editor: UITextView) {
            guard !isLoading else { return }
            let text = editor.text ?? ""
            let canonical = ThemeTextAttributes.canonical(editor.attributedText, theme: parent.theme)
            let rtf = ThemeTextAttributes.rtf(canonical)
            guard text != lastText || rtf != lastRTF else { return }
            refreshDisplay(editor, canonical: canonical)
            lastText = text
            lastRTF = rtf
            if let onChange = parent.onChange {
                onChange(text, rtf)
            } else {
                parent.text = text
                parent.rtfData = rtf
            }
        }

        func refreshDisplay(_ editor: UITextView, canonical: NSAttributedString? = nil) {
            guard !isLoading, editor.markedTextRange == nil else { return }
            let canonical = canonical ?? ThemeTextAttributes.canonical(editor.attributedText, theme: parent.theme)
            let themed = ThemeTextAttributes.display(canonical, theme: parent.theme)
            let display = (editor as? IOSPageTextView).map {
                MarkdownPresentation.highlighted(themed, in: $0, theme: parent.theme)
            } ?? themed
            if !editor.attributedText.isEqual(to: display) {
                isLoading = true
                let selected = editor.selectedRange
                let undo = editor.undoManager
                let registering = undo?.isUndoRegistrationEnabled == true
                if registering { undo?.disableUndoRegistration() }
                ThemeTextAttributes.applyDisplayAttributes(display, to: editor.textStorage)
                editor.selectedRange = ThemeTextAttributes.clipped(selected, length: display.length)
                if registering { undo?.enableUndoRegistration() }
                isLoading = false
            }
            if let view = editor as? IOSPageTextView { view.mathLayout.update(in: view, reload: true) }
        }
    }
}
#endif

#if os(macOS) || os(iOS)
#if os(macOS)
typealias NoteTextColor = NSColor
typealias PageNativeTextView = NotesTextView
typealias NoteTextFont = NSFont
#else
typealias NoteTextColor = UIColor
typealias PageNativeTextView = IOSPageTextView
typealias NoteTextFont = UIFont
#endif

@MainActor
final class PageTextFormatting: ObservableObject {
    static let sizes = [10, 12, 14, 16, 18, 20, 24, 26, 32, 36, 48, 64, 72]
    static let systemFamily = "System"
    static let installedFamilies: [String] = {
        #if os(macOS)
        let names = NSFontManager.shared.availableFontFamilies
        #else
        let names = UIFont.familyNames
        #endif
        return Set(names.filter { !$0.hasPrefix(".") && $0 != systemFamily })
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }()
    static let popularFamilies = [
        "Helvetica Neue", "Arial", "Avenir Next", "Inter", "Roboto", "Verdana", "Trebuchet MS",
        "Calibri", "Aptos", "Futura", "Gill Sans", "Times New Roman", "Georgia", "Palatino",
        "Baskerville", "Charter", "Garamond", "Cambria", "American Typewriter", "Marker Felt",
        "Chalkboard SE", "Noteworthy", "Bradley Hand", "Menlo", "Monaco", "Courier New", "JetBrains Mono"
    ].filter { installedFamilies.contains($0) }
    private static let systemFontName = NoteTextFont.systemFont(ofSize: 16).familyName

    private static func family(of font: NoteTextFont) -> String {
        if font.familyName == systemFontName { return systemFamily }
        #if os(macOS)
        return font.familyName ?? systemFamily
        #else
        return font.familyName
        #endif
    }

    private static func converted(_ font: NoteTextFont, to family: String) -> NoteTextFont {
        if self.family(of: font) == family { return font }
        #if os(macOS)
        // AppKit selects the closest matching face and keeps the run's size.
        let name = family == systemFamily ? (systemFontName ?? family) : family
        return NSFontManager.shared.convert(font, toFamily: name)
        #else
        let base = family == systemFamily ? UIFont.systemFont(ofSize: font.pointSize)
            : UIFont(descriptor: UIFontDescriptor(fontAttributes: [.family: family]), size: font.pointSize)
        let traits = font.fontDescriptor.symbolicTraits.intersection([.traitBold, .traitItalic])
        guard let descriptor = base.fontDescriptor.withSymbolicTraits(traits) else { return base }
        return UIFont(descriptor: descriptor, size: font.pointSize)
        #endif
    }

    @Published private(set) var pointSize = 16
    @Published private(set) var selectionPointSize: CGFloat? = 16
    @Published private(set) var selectionFamily: String? = systemFamily
    // A typing choice follows the editor when its caret moves. Choosing a
    // family in one text box must not override the page or another text box.
    private let typingFamilies = NSMapTable<PageNativeTextView, NSString>.weakToStrongObjects()
    private var refreshScheduled = false
    private var chosenSize: Int?
    private var colorHex: String?
    var target: (() -> PageNativeTextView?)?
    var validate: ((PageNativeTextView, String, Data) -> Bool)?
    #if os(iOS)
    weak var lastActiveEditor: IOSPageTextView?
    #endif

    init(color: String? = UserDefaults.standard.string(forKey: "inkColor")) {
        colorHex = color.flatMap(Self.validHex)
    }

    private static func validHex(_ value: String) -> String? {
        PageTheme.isRGBHex(value) ? value.uppercased() : nil
    }

    func chooseColor(_ hex: String, applyToTextSelection: Bool = true) {
        guard let hex = Self.validHex(hex) else { return }
        colorHex = hex
        if applyToTextSelection { apply(.color(hex)) }
    }

    func chooseSize(_ points: Int) {
        guard Self.sizes.contains(points) else { return }
        recordSize(points)
        apply(.size(points))
    }

    func chooseFamily(_ family: String) {
        guard family == Self.systemFamily || Self.installedFamilies.contains(family) else { return }
        apply(.family(family))
    }

    fileprivate func recordSize(_ points: Int) {
        chosenSize = points
        if pointSize != points { pointSize = points }
        scheduleRefresh()
    }

    func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshScheduled = false
            let editor = self.target?()
            let style = editor.flatMap { self.displayedStyle(in: $0) }
            if self.selectionPointSize != style?.size { self.selectionPointSize = style?.size }
            if self.selectionFamily != style?.family { self.selectionFamily = style?.family }
        }
    }

    private func displayedStyle(in editor: PageNativeTextView) -> (size: CGFloat?, family: String?)? {
        #if os(macOS)
        guard let storage = editor.textStorage else { return nil }
        let ranges = editor.selectedRanges.map(\.rangeValue)
        #else
        let storage = editor.textStorage
        let ranges = [editor.selectedRange]
        #endif
        let selected = ranges.filter { $0.length > 0 && NSMaxRange($0) <= storage.length }
        if selected.isEmpty {
            let font = editor.typingAttributes[.font] as? NoteTextFont ?? .systemFont(ofSize: 16)
            let family = typingFamilies.object(forKey: editor) as String? ?? Self.family(of: font)
            return (chosenSize.map { CGFloat($0) } ?? font.pointSize, family)
        }
        var size: CGFloat?
        var family: String?
        var mixedSize = false, mixedFamily = false
        for range in selected {
            storage.enumerateAttribute(.font, in: range) { value, _, stop in
                let font = value as? NoteTextFont ?? .systemFont(ofSize: 16)
                let name = Self.family(of: font)
                if let size, size != font.pointSize { mixedSize = true }
                else { size = font.pointSize }
                if let family, family != name { mixedFamily = true }
                else { family = name }
                if mixedSize && mixedFamily { stop.pointee = true }
            }
            if mixedSize && mixedFamily { return (nil, nil) }
        }
        return (mixedSize ? nil : size, mixedFamily ? nil : family)
    }

    @MainActor private enum Attribute {
        case color(String), size(Int), family(String)

        func values(for run: [NSAttributedString.Key: Any], theme: PageTheme) -> [NSAttributedString.Key: Any] {
            switch self {
            case let .color(hex):
                return [.foregroundColor: ThemeTextAttributes.color(theme.resolvedInkHex(hex)),
                        ThemeTextAttributes.canonicalColorKey: ThemeTextAttributes.color(hex)]
            case let .size(points):
                let font = MarkdownPresentation.sourceFont(in: run) ?? run[.font] as? NoteTextFont ?? .systemFont(ofSize: 16)
                return [.font: ThemeTextAttributes.resizedFont(font, to: CGFloat(points))]
            case let .family(family):
                let font = MarkdownPresentation.sourceFont(in: run) ?? run[.font] as? NoteTextFont ?? .systemFont(ofSize: 16)
                return [.font: PageTextFormatting.converted(font, to: family)]
            }
        }
    }

    func prepareTyping(in editor: PageNativeTextView) {
        let family = typingFamilies.object(forKey: editor) as String?
        guard colorHex != nil || chosenSize != nil || family != nil else { return }
        var attributes = editor.typingAttributes
        if let colorHex { attributes.merge(Attribute.color(colorHex).values(for: attributes, theme: editor.formattingTheme)) { _, new in new } }
        if let chosenSize { attributes.merge(Attribute.size(chosenSize).values(for: attributes, theme: editor.formattingTheme)) { _, new in new } }
        if let family { attributes.merge(Attribute.family(family).values(for: attributes, theme: editor.formattingTheme)) { _, new in new } }
        if !(attributes as NSDictionary).isEqual(to: editor.typingAttributes) { editor.typingAttributes = attributes }
    }

    private func apply(_ attribute: Attribute) {
        guard let editor = target?(), editor.isEditable else { return }
        #if os(macOS)
        guard !editor.hasMarkedText(), let storage = editor.textStorage else { return }
        let ranges = editor.selectedRanges.map(\.rangeValue)
        #else
        guard editor.markedTextRange == nil else { return }
        let storage = editor.textStorage
        let ranges = [editor.selectedRange]
        #endif
        var replacements: [(NSRange, NSAttributedString)] = []
        for range in ranges where range.length > 0 && NSMaxRange(range) <= storage.length {
            let original = storage.attributedSubstring(from: range)
            let styled = NSMutableAttributedString(attributedString: original)
            original.enumerateAttributes(in: NSRange(location: 0, length: original.length)) { run, part, _ in
                styled.addAttributes(attribute.values(for: run, theme: editor.formattingTheme), range: part)
            }
            if !original.isEqual(to: styled) {
                let updated = ThemeTextAttributes.canonical(styled, theme: editor.formattingTheme)
                guard !updated.isEqual(to: ThemeTextAttributes.canonical(original, theme: editor.formattingTheme)) else { continue }
                replacements.append((range, updated))
            }
        }
        if !replacements.isEmpty {
            guard Self.restore(replacements, in: editor) else { return }
        }
        if case let .family(family) = attribute {
            typingFamilies.setObject(family as NSString, forKey: editor)
        }
        if ranges.allSatisfy({ $0.length == 0 }) { prepareTyping(in: editor) }
        scheduleRefresh()
    }

    // Native text input keeps its own undo. One formatting command changes
    // only attributes, so undo and redo never replace characters or the caret.
    @discardableResult
    private static func restore(_ replacements: [(NSRange, NSAttributedString)], in editor: PageNativeTextView) -> Bool {
        #if os(macOS)
        guard let storage = editor.textStorage else { return false }
        #else
        let storage = editor.textStorage
        #endif
        var inverse: [(NSRange, NSAttributedString)] = []
        for (range, replacement) in replacements {
            guard NSMaxRange(range) <= storage.length else { return false }
            let previous = storage.attributedSubstring(from: range)
            guard previous.string == replacement.string else { return false }
            inverse.append((range, ThemeTextAttributes.canonical(previous, theme: editor.formattingTheme)))
        }
        #if os(macOS)
        let pageHistory = editor.undoManager as? PageUndoManager
        if pageHistory?.isRejectingRemainingActions == true {
            pageHistory?.retainRejectedAction(withTarget: editor, actionName: "Format Text") { restore(replacements, in: $0) }
            return false
        }
        #endif
        if let validate = editor.pageTextFormatting?.validate {
            let candidate = NSMutableAttributedString(attributedString: ThemeTextAttributes.canonical(storage, theme: editor.formattingTheme))
            for (range, replacement) in replacements { candidate.replaceCharacters(in: range, with: replacement) }
            guard let data = ThemeTextAttributes.rtf(candidate), validate(editor, candidate.string, data) else {
                #if os(macOS)
                pageHistory?.retainRejectedAction(withTarget: editor, actionName: "Format Text") { restore(replacements, in: $0) }
                #endif
                return false
            }
        }
        #if os(macOS)
        if editor.undoManager?.isUndoing != true && editor.undoManager?.isRedoing != true { editor.breakUndoCoalescing() }
        #endif
        editor.undoManager?.registerUndo(withTarget: editor) { target in restore(inverse, in: target) }
        editor.undoManager?.setActionName("Format Text")
        storage.beginEditing()
        for (range, replacement) in replacements {
            let display = ThemeTextAttributes.display(replacement, theme: editor.formattingTheme)
            display.enumerateAttributes(in: NSRange(location: 0, length: display.length)) { attributes, part, _ in
                storage.setAttributes(attributes, range: NSRange(location: range.location + part.location, length: part.length))
            }
        }
        storage.endEditing()
        #if os(macOS)
        editor.didChangeText()
        #else
        editor.delegate?.textViewDidChange?(editor)
        #endif
        editor.pageTextFormatting?.scheduleRefresh()
        RuledTextLayout.refresh(editor)
        return true
    }
}

#if os(macOS)
extension PageTextFormatting {
    static func checkFontFamilies() throws -> Int {
        _ = NSApplication.shared
        var count = 0
        func check(_ condition: Bool, _ reason: String) throws {
            guard condition else { throw LibraryError.invalidData("Font family check failed: " + reason) }
            count += 1
        }
        let names = NSFontManager.shared
        let body = NSMutableAttributedString(string: "Bold italic rest", attributes: [.font: NSFont.systemFont(ofSize: 16)])
        body.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: 18), range: NSRange(location: 0, length: 4))
        body.addAttribute(.font, value: names.convert(.systemFont(ofSize: 24), toHaveTrait: .italicFontMask),
                          range: NSRange(location: 5, length: 6))
        let box = PageTextBox(x: 40, y: 120, text: "Text box")
        var value = PageContent(text: body.string, rtfData: ThemeTextAttributes.rtf(body), textBoxes: [box])
        let formatting = PageTextFormatting(color: nil)
        var allow = true
        let editor = UnifiedPageEditor(
            text: Binding(get: { value.text }, set: { value.text = $0 }),
            rtfData: Binding(get: { value.rtfData }, set: { value.rtfData = $0 }),
            strokes: .constant([]), pencilKitData: .constant(nil),
            textBoxes: Binding(get: { value.textBoxes }, set: { value.textBoxes = $0 }),
            tool: .text, theme: .rubyDark, onPageChange: { value = $0 }, onPageValidate: { _ in allow }
        ).observingTextFormatting(formatting)
        let host = NSHostingView(rootView: editor)
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 720, height: 480),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        func findPage(_ view: NSView) -> UnifiedMacPageView? {
            if let page = view as? UnifiedMacPageView { return page }
            return view.subviews.lazy.compactMap(findPage).first
        }
        guard let page = findPage(host), let positioned = page.textBoxViews[box.id]?.editor,
              let history = page.textView.pageUndoManager else { throw LibraryError.invalidData("Missing font fixture.") }
        let text = page.textView
        let selected = NSRange(location: 0, length: 11)
        try check(window.makeFirstResponder(text), "page focus")
        text.setSelectedRange(selected)
        history.removeAllActions()
        history.groupsByEvent = false
        defer { history.removeAllActions(); history.groupsByEvent = true }
        func choose(_ family: String) {
            history.beginUndoGrouping()
            formatting.chooseFamily(family)
            history.endUndoGrouping()
        }
        func savedFont(_ string: String, _ rtf: Data?, _ index: Int) throws -> NSFont {
            guard let rtf, let rich = ThemeTextAttributes.readRTF(rtf, text: string), index < rich.length,
                  let font = rich.attribute(.font, at: index, effectiveRange: nil) as? NSFont else {
                throw LibraryError.invalidData("Font missing from saved rich text.")
            }
            return font
        }
        let original = value
        allow = false
        // An explicitly opened empty UndoManager group itself makes canUndo
        // true on macOS. A rejected choice must not register anything.
        formatting.chooseFamily("Georgia")
        try check(value == original && !history.canUndo, "rejected choice preserves the note")
        allow = true
        choose("Georgia")
        let bold = try savedFont(value.text, value.rtfData, 0)
        let italic = try savedFont(value.text, value.rtfData, 5)
        try check(bold.familyName == "Georgia" && bold.pointSize == 18 && names.traits(of: bold).contains(.boldFontMask), "bold run")
        try check(italic.familyName == "Georgia" && italic.pointSize == 24 && names.traits(of: italic).contains(.italicFontMask), "italic run")
        try check(try savedFont(value.text, value.rtfData, 13).familyName != "Georgia", "unselected run")
        try check(text.selectedRange() == selected && value.textBoxes == [box] && window.firstResponder === text, "selection and focus")
        history.undo()
        try check(try savedFont(value.text, value.rtfData, 0).familyName != "Georgia", "undo")
        history.redo()
        try check(try savedFont(value.text, value.rtfData, 5).familyName == "Georgia", "redo")
        let saved = value.rtfData
        try check(window.makeFirstResponder(positioned), "box focus")
        positioned.setSelectedRange(NSRange(location: 0, length: 4))
        choose("Menlo")
        try check(try savedFont(box.text, value.textBoxes[0].rtfData, 0).familyName == "Menlo", "box selection")
        let beforeTyping = value
        positioned.setSelectedRange(NSRange(location: 8, length: 0))
        choose("Georgia")
        try check(value == beforeTyping, "caret choice does not edit content")
        history.beginUndoGrouping()
        positioned.insertText("X", replacementRange: positioned.selectedRange())
        positioned.breakUndoCoalescing()
        history.endUndoGrouping()
        try check(try savedFont("Text boxX", value.textBoxes[0].rtfData, 8).familyName == "Georgia", "new typing")
        try check(value.rtfData == saved, "box edits leave the body untouched")
        return count
    }
}
#endif

extension UnifiedPageEditor {
    func observingTextFormatting(_ formatting: PageTextFormatting) -> Self {
        var editor = self
        editor.textFormatting = formatting
        return editor
    }
}

/// Display colors carry their original foreground as transient metadata. Only
/// canonical colors enter RTF, so switching appearance never rewrites the note.
@MainActor
enum ThemeTextAttributes {
    static let canonicalColorKey = NSAttributedString.Key("io.inotes.canonicalForeground")

    static func resizedFont(_ font: NoteTextFont, to pointSize: CGFloat) -> NoteTextFont {
        #if os(macOS)
        return NSFontManager.shared.convert(font, toSize: pointSize)
        #else
        return font.withSize(pointSize)
        #endif
    }

    // Earlier dark editors saved white as their automatic text color. Mark RTF
    // with intentional white using an ignorable destination understood by RTF
    // readers. Other colors keep their original native RTF representation.
    private static let rtfHeader = Data(#"{\rtf1"#.utf8)
    private static let legacyWhite: Set<String> = ["#FFFFFF", "#FEFEFE", "#FDFDFD"]

    static func readRTF(_ data: Data, text: String) -> NSAttributedString? {
        guard let value = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf],
                                                  documentAttributes: nil), value.string == text else { return nil }
        if data.starts(with: PageContent.explicitWhiteRTFPrefix) { return value }
        var migrated: NSMutableAttributedString?
        value.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: value.length)) { foreground, range, _ in
            guard let foreground = foreground as? NoteTextColor, legacyWhite.contains(hex(foreground)) else { return }
            if migrated == nil { migrated = NSMutableAttributedString(attributedString: value) }
            migrated?.addAttribute(.foregroundColor, value: color(PageTheme.light.textHex), range: range)
        }
        return migrated ?? value
    }

    static func rtf(_ canonical: NSAttributedString) -> Data? {
        let range = NSRange(location: 0, length: canonical.length)
        guard var data = try? canonical.data(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]) else { return nil }
        var explicitWhite = false
        canonical.enumerateAttribute(.foregroundColor, in: range) { foreground, _, stop in
            if let foreground = foreground as? NoteTextColor, legacyWhite.contains(hex(foreground)) {
                explicitWhite = true
                stop.pointee = true
            }
        }
        if explicitWhite, data.starts(with: rtfHeader) {
            data.replaceSubrange(data.startIndex..<rtfHeader.count, with: PageContent.explicitWhiteRTFPrefix)
        }
        return data
    }

    /// Display attributes must not replace characters: native typing undo tracks
    /// those edits, even when a replacement string happens to be identical.
    static func applyDisplayAttributes(_ display: NSAttributedString, to storage: NSMutableAttributedString) {
        guard display.string == storage.string else { return }
        storage.beginEditing()
        display.enumerateAttributes(in: NSRange(location: 0, length: display.length)) { attributes, range, _ in
            if let color = attributes[.foregroundColor] { storage.addAttribute(.foregroundColor, value: color, range: range) }
            let paragraphKey = MarkdownPresentation.sourceParagraphKey
            if let base = attributes[paragraphKey] {
                storage.addAttribute(paragraphKey, value: base, range: range)
                if let style = attributes[.paragraphStyle] { storage.addAttribute(.paragraphStyle, value: style, range: range) }
            } else {
                storage.enumerateAttribute(paragraphKey, in: range) { previous, run, _ in
                    guard previous != nil else { return }
                    storage.removeAttribute(paragraphKey, range: run)
                    if let style = attributes[.paragraphStyle] { storage.addAttribute(.paragraphStyle, value: style, range: run) }
                    else { storage.removeAttribute(.paragraphStyle, range: run) }
                }
            }
            let key = MarkdownPresentation.sourceFontKey
            if let base = attributes[key] { storage.addAttribute(key, value: base, range: range) }
            else { storage.removeAttribute(key, range: range) }
            if let font = attributes[.font] { storage.addAttribute(.font, value: font, range: range) }
            #if os(iOS)
            if let tint = attributes[MarkdownPresentation.tintKey] {
                storage.addAttribute(MarkdownPresentation.tintKey, value: tint, range: range)
            } else {
                storage.removeAttribute(MarkdownPresentation.tintKey, range: range)
            }
            #endif
            if let canonical = attributes[canonicalColorKey] { storage.addAttribute(canonicalColorKey, value: canonical, range: range) }
        }
        storage.endEditing()
    }

    static func clipped(_ range: NSRange, length: Int) -> NSRange {
        let location = min(range.location, length)
        return NSRange(location: location, length: min(range.length, length - location))
    }

    static func color(_ hex: String) -> NoteTextColor {
        let value = UInt64(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0
        let red = CGFloat((value >> 16) & 255) / 255
        let green = CGFloat((value >> 8) & 255) / 255
        let blue = CGFloat(value & 255) / 255
        #if os(macOS)
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
        #else
        return UIColor(red: red, green: green, blue: blue, alpha: 1)
        #endif
    }

    static func hex(_ source: NoteTextColor) -> String {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 1
        #if os(macOS)
        var resolved: NSColor?
        NSAppearance(named: .aqua)?.performAsCurrentDrawingAppearance {
            resolved = source.usingColorSpace(.sRGB)
        }
        guard let resolved else { return PageTheme.light.textHex }
        resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        #else
        let resolved = source.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = resolved.cgColor.converted(to: space, intent: .relativeColorimetric, options: nil),
              UIColor(cgColor: converted).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return PageTheme.light.textHex }
        #endif
        // Native pickers can provide extended or Display P3 colors. Keep the
        // canonical archive/picker value bounded to opaque six-digit sRGB.
        func byte(_ value: CGFloat) -> Int {
            value.isFinite ? Int((min(1, max(0, value)) * 255).rounded()) : 0
        }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    static func display(_ source: NSAttributedString, theme: PageTheme) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: source)
        source.enumerateAttributes(in: NSRange(location: 0, length: source.length)) { attributes, range, _ in
            let original = attributes[canonicalColorKey] as? NoteTextColor
                ?? attributes[.foregroundColor] as? NoteTextColor
                ?? color(PageTheme.light.textHex)
            result.addAttribute(canonicalColorKey, value: original, range: range)
            result.addAttribute(.foregroundColor, value: color(theme.resolvedInkHex(hex(original))), range: range)
        }
        return result
    }

    static func canonical(_ source: NSAttributedString, theme: PageTheme) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: source)
        source.enumerateAttributes(in: NSRange(location: 0, length: source.length)) { attributes, range, _ in
            if let original = attributes[MarkdownPresentation.sourceParagraphKey] {
                if let style = original as? NSParagraphStyle { result.addAttribute(.paragraphStyle, value: style, range: range) }
                else { result.removeAttribute(.paragraphStyle, range: range) }
                result.removeAttribute(MarkdownPresentation.sourceParagraphKey, range: range)
            }
            if attributes[MarkdownPresentation.sourceFontKey] != nil {
                if let font = MarkdownPresentation.sourceFont(in: attributes) {
                    result.addAttribute(.font, value: font, range: range)
                }
                result.removeAttribute(MarkdownPresentation.sourceFontKey, range: range)
            }
            let displayed = attributes[.foregroundColor] as? NoteTextColor ?? color(theme.textHex)
            let original = attributes[canonicalColorKey] as? NoteTextColor
            let canonical: NoteTextColor
            #if os(iOS)
            let tint = attributes[MarkdownPresentation.tintKey] as? NoteTextColor
            result.removeAttribute(MarkdownPresentation.tintKey, range: range)
            #else
            let tint: NoteTextColor? = nil
            #endif
            if let original, tint == displayed || hex(displayed) == theme.resolvedInkHex(hex(original)).uppercased() {
                canonical = original
            } else {
                canonical = color(theme.isDark ? theme.canonicalInkHex(hex(displayed)) : hex(displayed))
            }
            result.addAttribute(.foregroundColor, value: canonical, range: range)
            result.removeAttribute(canonicalColorKey, range: range)
        }
        return result
    }
}
#endif
