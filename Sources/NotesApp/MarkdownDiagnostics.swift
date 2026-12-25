#if os(macOS)
import AppKit
import PDFKit
import SwiftUI
import NotesCore

@MainActor
enum MarkdownDiagnostics {
    static func run() throws -> Int {
        _ = NSApplication.shared
        var checks = 0
        func check(_ value: Bool, _ reason: String) throws {
            guard value else { throw LibraryError.invalidData("Markdown presentation failed at " + reason) }
            checks += 1
        }
        func attributes(_ token: String, in text: NSAttributedString) throws -> [NSAttributedString.Key: Any] {
            let offset = (text.string as NSString).range(of: token).location
            guard offset != NSNotFound else { throw LibraryError.invalidData("Missing Markdown text “\(token)”.") }
            return text.attributes(at: offset, effectiveRange: nil)
        }
        let source = #"""
        # Notebook
        **Heavy** and *Slanted*
        * Example
        ```swift
        let total = 42 // answer
        ```
        Inline \(\sqrt{x^2+1}\) and display $$\frac{1}{2}$$
        """#
        guard let font = NSFont(name: "Georgia", size: 17) else {
            throw LibraryError.invalidData("Missing Georgia font for Markdown checks.")
        }
        let canonical = NSAttributedString(string: source, attributes: [
            .font: font, .foregroundColor: ThemeTextAttributes.color(PageTheme.light.textHex)
        ])
        guard let rtf = ThemeTextAttributes.rtf(canonical) else { throw CocoaError(.fileWriteUnknown) }

        try checkLiveCodeFonts(font, check: check)
        try checkLiveMath(check: check)
        try checkEquationTyping(check: check)
        try checkCodeBlockDrawing(check: check)
        try checkBoxReflow(check: check)

        // Code uses temporary colors and a live monospaced font. Neither
        // should replace the user's formatting in the saved rich text.
        let editor = RichTextEditor.makeNativeTextView()
        var edits = [(String, Data?)]()
        let coordinator = RichTextEditor.Coordinator(RichTextEditor(
            text: .constant(source), rtfData: .constant(rtf), theme: .dark,
            onChange: { edits.append(($0, $1)) }
        ))
        editor.delegate = coordinator
        coordinator.load(text: source, rtf: rtf, into: editor)
        let keyword = (source as NSString).range(of: "let")
        func highlight() -> NSColor? {
            editor.layoutManager?.temporaryAttributes(atCharacterIndex: keyword.location,
                                                       effectiveRange: nil)[.foregroundColor] as? NSColor
        }
        let initialColor = highlight()
        let original = try attributes("let", in: editor.attributedString())
        try check(initialColor != nil && initialColor != original[.foregroundColor] as? NSColor, "temporary keyword color")
        try check(editor.string == source && coordinator.lastRTF == rtf && edits.isEmpty, "opening rich text without a write")
        try check((original[.font] as? NSFont)?.isFixedPitch == true, "live code font")
        editor.textStorage?.replaceCharacters(in: keyword, with: "123")
        editor.didChangeText()
        try check(highlight() != nil && highlight() != initialColor, "refreshing token colors on edit")
        let changed = source.replacingOccurrences(of: "let", with: "123")
        guard let edit = edits.last, let saved = edit.1, let reloaded = ThemeTextAttributes.readRTF(saved, text: changed) else {
            throw LibraryError.invalidData("Markdown edit did not round-trip through RTF.")
        }
        let persisted = try attributes("123", in: reloaded)
        let savedColor = (persisted[.foregroundColor] as? NSColor).map(ThemeTextAttributes.hex)
        try check(edit.0 == changed && edits.count == 1 && !reloaded.containsAttachments, "one edit preserves raw markup and math")
        try check(savedColor == PageTheme.light.textHex && (persisted[.font] as? NSFont)?.familyName == font.familyName,
                  "syntax colors and monospacing stay out of RTF")
        coordinator.load(text: changed.replacingOccurrences(of: "```", with: "   "), rtf: nil, into: editor)
        try check(highlight() == nil && edits.count == 1, "stale highlighting clears when the fences disappear")

        for theme in [PageTheme.light, .dark] {
            let display = ThemeTextAttributes.display(canonical, theme: theme)
            let rendered = MarkdownPresentation.rendered(display, theme: theme, width: 640)
            func renderedFont(_ token: String) throws -> NSFont {
                guard let result = try attributes(token, in: rendered)[.font] as? NSFont else {
                    throw LibraryError.invalidData("Missing rendered font for \(token).")
                }
                return result
            }
            try check(display.string == source && ThemeTextAttributes.rtf(ThemeTextAttributes.canonical(display, theme: theme)) == rtf,
                      "preview leaves the source intact")
            try check(try renderedFont("Notebook").pointSize > font.pointSize, "larger heading")
            let bold = try renderedFont("Heavy"), italic = try renderedFont("Slanted")
            try check(bold.familyName == font.familyName && NSFontManager.shared.traits(of: bold).contains(.boldFontMask),
                      "bold preserves chosen family")
            try check(italic.familyName == font.familyName && NSFontManager.shared.traits(of: italic).contains(.italicFontMask),
                      "italic preserves chosen family")
            try check(rendered.string.contains("•") && rendered.string.contains("Example")
                      && !rendered.string.contains("*") && !rendered.string.contains("```"), "lists and hidden delimiters")
            try check(try renderedFont("let").familyName == "Menlo", "monospaced code")
            let colors = try ["let", "42", "// answer"].compactMap { token -> String? in
                let color = try attributes(token, in: rendered)[.foregroundColor] as? NSColor
                return color.map(ThemeTextAttributes.hex)
            }
            try check(Set(colors).count == 3, "distinct keyword, number and comment colors")
            var attachments: [NSTextAttachment] = []
            rendered.enumerateAttribute(.attachment, in: NSRange(location: 0, length: rendered.length)) { value, _, _ in
                if let attachment = value as? NSTextAttachment { attachments.append(attachment) }
            }
            try check(attachments.count == 2 && !rendered.string.contains(#"\sqrt"#)
                      && !rendered.string.contains(#"\frac"#), "inline and display math")
            for attachment in attachments {
                let image = attachment.image ?? (attachment.attachmentCell as? NSTextAttachmentCell)?.image
                try check(hasVisibleGlyphs(image, on: theme), "visible equation glyphs on \(theme.rawValue) paper")
            }
            let invalid = #"\(\unsupportedcommand{x}\)"#
            let fallback = MarkdownPresentation.rendered(NSAttributedString(string: invalid), theme: theme, width: 640)
            try check(fallback.string == invalid && !fallback.containsAttachments, "unsupported LaTeX stays editable as typed")
        }

        try check(MarkdownPresentation.mathSource("πr^2 + f'(x)") == #"\pi r^2 + f^{\prime}(x)"#,
                  "Greek letters and derivatives keep every term")
        let unknown = #"\(x + 🚀\)"#
        let preserved = MarkdownPresentation.rendered(NSAttributedString(string: unknown), theme: .light, width: 300)
        try check(preserved.string == unknown, "no silent glyph loss")
        let table = "| One | Two |\n|:---|---:|\n| A | *italic* |"
        let columns = MarkdownPresentation.rendered(NSAttributedString(string: table), theme: .light, width: 300)
        try check(columns.string.filter { $0 == "\t" }.count == 2 && !columns.string.contains("|"),
                  "table columns and separator")
        let columnFont = try attributes("italic", in: columns)[.font] as? NSFont
        try check(columnFont.map { NSFontManager.shared.traits(of: $0).contains(.italicFontMask) } == true,
                  "formatted cell")
        let limited = MarkdownPresentation.MathBudget()
        limited.attempts = 1
        let one = MarkdownPresentation.rendered(NSAttributedString(string: "$x$ $y$"), theme: .light, width: 300, budget: limited)
        try check(one.containsAttachments && one.string.hasSuffix("$y$"), "excess formulas keep source")
        let formulaPDF = UnifiedPageExport.pdf(text: #"$$\int_0^1 x^2 dx = \frac{1}{3}$$"#, rtfData: nil,
                                               strokes: [], paper: .blank)
        let blankPDF = UnifiedPageExport.pdf(text: "", rtfData: nil, strokes: [], paper: .blank)
        let blankInk = try printedInk(blankPDF)
        try check(try printedInk(formulaPDF) > blankInk + 40 &&
                  PDFDocument(data: formulaPDF)?.string?.contains("frac") != true, "math glyphs printed in a standalone PDF")

        let box = PageTextBox(x: 80, y: 480, text: "**BoxLabel**")
        var note = NoteNode(kind: .sheet, title: "Preview", body: source)
        note.textBoxes = [box]
        let host = NSHostingView(rootView: MarkdownReader(sheet: note, theme: .dark))
        let window = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 700, height: 540),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.close() }
        func findPreview(_ view: NSView) -> NSTextView? {
            if let text = view as? NSTextView, text.string.contains("BoxLabel") { return text }
            return view.subviews.lazy.compactMap(findPreview).first
        }
        let deadline = Date(timeIntervalSinceNow: 2)
        repeat {
            host.layoutSubtreeIfNeeded()
            if findPreview(host) != nil { break }
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        } while Date() < deadline
        let preview = findPreview(host)
        try check(preview?.string.contains("Notebook") == true && preview?.isEditable == false &&
                  preview?.isSelectable == true && preview?.attributedString().containsAttachments == true,
                  "selectable preview includes text boxes and math")

        let data = UnifiedPageExport.pdf(text: source, rtfData: rtf, strokes: [], paper: .blank, textBoxes: [box])
        guard let pdf = PDFDocument(data: data), let text = pdf.string else { throw CocoaError(.fileReadCorruptFile) }
        try check(pdf.pageCount == 1 && text.contains("Notebook") && text.contains("Heavy") && text.contains("BoxLabel"),
                  "searchable page and text box in PDF")
        try check(!text.contains("**") && !text.contains("```") && !text.contains(#"\frac"#), "rendered Markdown in PDF")
        return checks
    }

    private static func checkEquationTyping(check: (Bool, String) throws -> Void) throws {
        let source = "```\n#include<iostream>\nint main(){\n\n}\n```\n$$\n\\sum_9^8 x+y\n$"
        let editor = RichTextEditor.makeNativeTextView()
        let window = NSWindow(contentRect: NSRect(x: -3200, y: -3200, width: 520, height: 340),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = editor
        defer { window.close() }
        var changes: [String] = []
        let coordinator = RichTextEditor.Coordinator(RichTextEditor(text: .constant(source), rtfData: .constant(nil),
                                                                   theme: .dark, onChange: { text, _ in changes.append(text) }))
        editor.delegate = coordinator
        coordinator.load(text: source, rtf: nil, into: editor)
        try check(window.makeFirstResponder(editor), "focus for typed math")
        editor.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
        editor.insertText("$", replacementRange: editor.selectedRange())
        guard let display = editor.mathLayout.placements(in: editor).first else {
            throw LibraryError.invalidData("The closing delimiter did not typeset a display equation.")
        }
        try check(changes == [source + "$"] && editor.selectedRange().location == source.utf16.count + 1,
                  "closing the equation preserves the caret and produces one change")
        try check(display.frame.minY >= (MarkdownPresentation.blockRects(in: editor).first?.maxY ?? .infinity),
                  "typeset sum follows the code box")
        let formulaRect = display.frame.integral
        guard let bitmap = editor.bitmapImageRepForCachingDisplay(in: formulaRect) else {
            throw LibraryError.invalidData("Could not capture the typeset formula.")
        }
        editor.cacheDisplay(in: formulaRect, to: bitmap)
        var ink = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                if let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), pixel.redComponent > 0.7 { ink += 1 }
            }
        }
        try check(ink > 20, "visible math at its original location on dark paper")
        let point = editor.convert(CGPoint(x: display.frame.midX, y: display.frame.midY), to: nil)
        guard let click = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [],
                                             timestamp: 1, windowNumber: window.windowNumber,
                                             context: nil, eventNumber: 1, clickCount: 2, pressure: 0) else {
            throw LibraryError.invalidData("Missing double-click event.")
        }
        editor.mouseDown(with: click)
        try check(editor.equationPopover?.contentViewController != nil, "double-click opens equation editor")
        editor.equationPopover?.close()
        try check(changes == [source + "$"], "closing the edit panel leaves math unchanged")
        withExtendedLifetime(coordinator) {}
    }

    private static func checkLiveMath(check: (Bool, String) throws -> Void) throws {
        let source = "A \\(x^2\\) here\n$$\n\\sum_9^8 x+y\n$$"
        let expected = (source as NSString).range(of: "$$\n\\sum_9^8 x+y\n$$")
        let window = NSWindow(contentRect: NSRect(x: -3200, y: -3200, width: 500, height: 320),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        for paper in [InkPaper.dotted, .ruled] {
            var changes: [(String, Data?)] = []
            let save: (String, Data?) -> Void = { changes.append(($0, $1)) }
            let coordinator = RichTextEditor.Coordinator(RichTextEditor(
                text: .constant(source), rtfData: .constant(nil), theme: .dark, onChange: save))
            let body = RichTextEditor.makeNativeTextView()
            body.delegate = coordinator
            RuledTextLayout.attach(to: body, paper: paper, pageOriginY: 0)
            coordinator.load(text: source, rtf: nil, into: body)
            let box = MacPageTextBoxView(frame: .zero)
            box.configure(PageTextBox(width: 460, text: source), theme: .dark, paper: paper, editable: true, onChange: save)
            for editor in [body, box.editor] {
                let host = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 320))
                window.contentView = host
                body.frame = host.bounds
                host.addSubview(editor === body ? body : box)
                editor.drawsBackground = false
                host.layoutSubtreeIfNeeded()
                try check(window.makeFirstResponder(editor), "math focus")
                let history = UndoManager()
                history.groupsByEvent = false
                editor.pageUndoManager = history
                defer { editor.pageUndoManager = nil; history.removeAllActions() }
                changes.removeAll()
                editor.setSelectedRange(NSRange(location: NSMaxRange(expected), length: 0))
                let math = editor.mathLayout
                let frames = math.placements(in: editor)
                guard let display = frames.first(where: { $0.formula.range == expected }),
                      let inline = frames.first(where: { $0.formula.range.location == 2 }),
                      let layout = editor.layoutManager else {
                    throw LibraryError.invalidData("Missing live math on \(paper).")
                }
                let glyph = layout.glyphIndexForCharacter(at: expected.location)
                let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                try check(display.frame.minY >= inline.frame.maxY && fragment.height >= display.frame.height,
                          "display formula fits without covering inline text")
                try check(layout.propertyForGlyph(at: glyph).contains(.controlCharacter)
                          && layout.propertyForGlyph(at: glyph + 2).contains(.null), "source glyphs replaced in place")
                try check(editor.string == source && !editor.attributedString().containsAttachments && changes.isEmpty,
                          "live math leaves typed note untouched")
                editor.equationControls.track(CGPoint(x: display.frame.midX, y: display.frame.midY))
                try check(editor.equationControls.button?.isHidden == false, "hover pencil")
                editor.equationControls.hide()
                editor.setSelectedRange(NSRange(location: expected.location + 4, length: 0))
                try check(math.starts.count == 1 && changes.isEmpty, "editing restores only the current formula")
                editor.setSelectedRange(NSRange(location: NSMaxRange(expected), length: 0))
                try check(math.starts.count == 2 && !history.canUndo, "end of formula renders with no undo step")
                guard let draft = MarkdownEquationDraft(editor: editor, range: expected) else {
                    throw LibraryError.invalidData("Missing equation edit draft.")
                }
                try check(!draft.commit(#"\invalidcommand{"#) && changes.isEmpty, "invalid draft does not overwrite source")
                let result = source.replacingOccurrences(of: #"\sum_9^8 x+y"#, with: #"\frac{x}{y}"#)
                history.beginUndoGrouping()
                let accepted = draft.commit(#"\frac{x}{y}"#)
                history.endUndoGrouping()
                try check(accepted && editor.string == result && changes.last?.0 == result, "tick saves just the expression")
                try check(math.starts.count == 2 && !draft.commit("Z"), "edited math renders and stale draft cannot overwrite")
                history.undo()
                try check(editor.string == source, "one undo restores original LaTeX")
                history.redo()
                try check(editor.string == result, "redo restores edited LaTeX")
            }
            withExtendedLifetime(coordinator) {}
        }
    }

    private static func checkLiveCodeFonts(_ base: NSFont, check: (Bool, String) throws -> Void) throws {
        let source = "Before `inline()` after\n```swift\nlet closed = 1\n```\nProse\n```swift\nlet draft = 2"
        let rich = NSMutableAttributedString(string: source, attributes: [
            .font: base, .foregroundColor: ThemeTextAttributes.color(PageTheme.light.textHex)
        ])
        let samples: [(String, CGFloat)] = [("inline()", 14), ("closed", 17), ("draft", 23)]
        for (token, size) in samples {
            rich.addAttribute(.font, value: ThemeTextAttributes.resizedFont(base, to: size),
                              range: (source as NSString).range(of: token))
        }
        guard let rtf = ThemeTextAttributes.rtf(rich) else { throw CocoaError(.fileWriteUnknown) }
        func font(_ token: String, in value: NSAttributedString) throws -> NSFont {
            let offset = (value.string as NSString).range(of: token).location
            guard offset != NSNotFound, let font = value.attribute(.font, at: offset, effectiveRange: nil) as? NSFont else {
                throw LibraryError.invalidData("Missing live Markdown font for \(token).")
            }
            return font
        }
        for theme in [PageTheme.light, .dark] {
            let body = RichTextEditor.makeNativeTextView()
            let box = MacPageTextBoxView(frame: .zero)
            var edits = [(String, Data?)]()
            let save: (String, Data?) -> Void = { edits.append(($0, $1)) }
            let coordinator = RichTextEditor.Coordinator(RichTextEditor(
                text: .constant(source), rtfData: .constant(rtf), theme: theme, onChange: save
            ))
            body.delegate = coordinator
            coordinator.load(text: source, rtf: rtf, into: body)
            box.configure(PageTextBox(text: source, rtfData: rtf), theme: theme, paper: .blank, editable: true, onChange: save)
            try check(edits.isEmpty && coordinator.lastRTF == rtf, "loading code does not save a projected font")
            for editor in [body, box.editor] {
                let context = (editor === body ? "body" : "box") + " on \(theme.rawValue)"
                edits.removeAll()
                let live = editor.attributedString()
                try check(live.string == source, "\(context) retains every Markdown delimiter")
                for (token, size) in samples {
                    let displayed = try font(token, in: live)
                    try check(displayed.isFixedPitch && displayed.familyName == "Menlo" && displayed.pointSize == size, "\(context) live \(token) at \(size) pt")
                }
                for token in ["Before", "after", "Prose"] {
                    try check(try font(token, in: live).familyName == base.familyName, "\(context) prose at \(token)")
                }

                // Persist a real change inside the still-open fence, then remove
                // that fence so the same run becomes ordinary prose again.
                editor.textStorage?.replaceCharacters(in: (source as NSString).range(of: "draft"), with: "drafted")
                editor.didChangeText()
                let changed = source.replacingOccurrences(of: "draft", with: "drafted")
                guard edits.count == 1, edits[0].0 == changed, let data = edits[0].1,
                      let saved = ThemeTextAttributes.readRTF(data, text: changed) else {
                    throw LibraryError.invalidData("Missing original Markdown source in \(context).")
                }
                for (token, size) in samples {
                    let stored = try font(token, in: saved)
                    try check(stored.fontName == base.fontName && stored.pointSize == size, "\(context) saves \(token) in Georgia")
                }
                let fence = (changed as NSString).range(of: "```swift\n", options: .backwards)
                editor.textStorage?.deleteCharacters(in: fence)
                editor.didChangeText()
                let restored = try font("drafted", in: editor.attributedString())
                try check(restored.fontName == base.fontName && restored.pointSize == 23, "\(context) restores prose after unfencing")
                try check(try font("closed", in: editor.attributedString()).isFixedPitch, "\(context) keeps the earlier code block")

                editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
                editor.typingAttributes[.font] = base
                for key in ["\n", "`", "`", "`", "\n", "f", "(", ")", "\n", "`", "`", "`", "\n", "Z"] {
                    editor.insertText(key, replacementRange: editor.selectedRange())
                }
                try check(editor.string.hasSuffix("\n```\nf()\n```\nZ"), "\(context) keyboard fence and paired typing")
                try check(try font("f()", in: editor.attributedString()).isFixedPitch, "\(context) keyboard fixed pitch")
                try check(try font("Z", in: editor.attributedString()).familyName == base.familyName,
                          "\(context) font after closing a typed fence")
            }
            withExtendedLifetime((coordinator, box)) {}
        }
    }

    private static func checkBoxReflow(check: (Bool, String) throws -> Void) throws {
        let source = "`A long line of monospace text wraps without adding line breaks.`\n```swift\nlet value = a + b\n```\n$$x^2+y^2=z^2$$"
        for paper in [InkPaper.dotted, .ruled] {
            let box = PageTextBox(width: 600, text: source)
            let view = MacPageTextBoxView(frame: .zero)
            var edits = 0
            view.configure(box, theme: .dark, paper: paper, editable: false, onChange: { _, _ in edits += 1 })
            let wide = view.frame
            let narrow = box.resized(fromLeft: false, by: -440, pageWidth: 800)
            view.previewResize(narrow, paper: paper)
            let editor = view.editor
            guard let block = MarkdownPresentation.blockRects(in: editor).first,
                  let formula = editor.mathLayout.placements(in: editor).first else {
                throw LibraryError.invalidData("Resizing lost the code block or equation.")
            }
            try check(view.frame.height > wide.height && block.width == narrow.width,
                      "a narrow box wraps inline code and adjusts the code background")
            try check(formula.frame.maxX <= editor.bounds.maxX && formula.frame.maxY <= editor.bounds.maxY,
                      "the formula fits the reflowed text box (\(paper) formula \(formula.frame), editor \(editor.bounds), box \(view.frame), origin \(editor.textContainerOrigin))")
            view.previewResize(box, paper: paper)
            try check(view.frame == wide && editor.string == source && edits == 0,
                      "widening restores Markdown layout with no edits to the source")
        }
    }

    private static func checkCodeBlockDrawing(check: (Bool, String) throws -> Void) throws {
        final class Swatch: NSView {
            var fill = NSColor.clear
            override func draw(_ dirtyRect: NSRect) {
                fill.setFill()
                bounds.fill()
            }
        }
        let source = "Before\n```swift\nlet x = 1\n\nx += 2\n```\nAfter"
        let text = source as NSString
        let fences = [text.range(of: "```"), text.range(of: "```", options: .backwards)]
        let code = text.range(of: "let x").location
        let blankLine = text.range(of: "\n\n").location + 1
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 520, height: 320),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        defer { window.close() }
        for theme in [PageTheme.light, .dark] {
            let body = RichTextEditor.makeNativeTextView()
            let box = MacPageTextBoxView(frame: .zero)
            var edits = 0
            let save: (String, Data?) -> Void = { _, _ in edits += 1 }
            let coordinator = RichTextEditor.Coordinator(RichTextEditor(
                text: .constant(source), rtfData: .constant(nil), theme: theme, onChange: save
            ))
            body.delegate = coordinator
            coordinator.load(text: source, rtf: nil, into: body)
            box.configure(PageTextBox(width: 440, text: source), theme: theme, paper: .blank, editable: true, onChange: save)
            for editor in [body, box.editor] {
                let context = (editor === body ? "body" : "box") + " on \(theme.rawValue)"
                let container = NSView(frame: NSRect(x: 0, y: 0, width: 520, height: 320))
                window.contentView = container
                body.frame = container.bounds
                container.addSubview(editor === body ? body : box)
                editor.drawsBackground = false
                editor.backgroundColor = .clear
                container.layoutSubtreeIfNeeded()
                try check(window.makeFirstResponder(editor), "\(context) accepts caret movement")
                guard let layout = editor.layoutManager, let textContainer = editor.textContainer else {
                    throw LibraryError.invalidData("Missing text layout in \(context).")
                }
                func caret(_ position: Int) {
                    editor.setSelectedRange(NSRange(location: position, length: 0))
                }
                func ticks(_ fence: NSRange, hidden: Bool) -> Bool {
                    (fence.location..<NSMaxRange(fence)).allSatisfy { index in
                        let temporary = layout.temporaryAttributes(atCharacterIndex: index, effectiveRange: nil)
                        let color = temporary[.foregroundColor] as? NSColor
                        let original = editor.attributedString().attribute(.foregroundColor, at: index, effectiveRange: nil) as? NSColor
                        guard let original, original.alphaComponent > 0.9 else { return false }
                        return hidden ? color?.alphaComponent == 0 : (color ?? original).alphaComponent > 0.9
                    }
                }
                for fence in fences {
                    caret(code + 1)
                    try check(ticks(fence, hidden: true), "\(context) hides backticks inside code")
                    caret(fence.location)
                    try check(ticks(fence, hidden: true), "\(context) hides backticks at leading boundary")
                    caret(fence.location + 1)
                    try check(ticks(fence, hidden: false), "\(context) reveals backticks while editing the fence")
                    caret(NSMaxRange(fence))
                    try check(ticks(fence, hidden: true), "\(context) hides backticks at trailing boundary")
                }
                caret(code + 1)
                try check(editor.string == source && edits == 0, "\(context) changing fence visibility leaves the source untouched")
                layout.ensureLayout(for: textContainer)
                let blocks = MarkdownPresentation.blockRects(in: editor)
                guard editor.codeBlockRanges.count == 1, blocks.count == 1, let block = blocks.first else {
                    throw LibraryError.invalidData("Expected one code block in \(context).")
                }
                let glyph = layout.glyphIndexForCharacter(at: blankLine)
                let blankY = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).midY + editor.textContainerOrigin.y
                try check(block.width > editor.bounds.width * 0.75 && block.minY < blankY && block.maxY > blankY,
                          "\(context) spans the text column and empty line")

                // Cache small regions of the real text view in its own coordinates.
                // Sampling their centers works at either 1x or Retina backing scale.
                func pixel(_ x: CGFloat, _ y: CGFloat, in view: NSView? = nil) throws -> NSColor {
                    let editor = view ?? editor
                    let sample = CGRect(x: floor(x), y: floor(y), width: 1, height: 1)
                    guard editor.bounds.contains(sample), let bitmap = editor.bitmapImageRepForCachingDisplay(in: sample) else {
                        throw LibraryError.invalidData("Cannot rasterize \(context) at \(sample).")
                    }
                    editor.cacheDisplay(in: sample, to: bitmap)
                    guard let color = bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB)
                    else { throw LibraryError.invalidData("Cannot read \(context) at \(sample).") }
                    return color
                }
                // Capture the reference through the same display color space.
                // HDR headroom can change the values returned by colorAt.
                let swatch = Swatch(frame: NSRect(x: 0, y: 0, width: 12, height: 12))
                swatch.fill = ThemeTextAttributes.color(theme.isDark ? "#202938" : "#EFF3F8")
                container.addSubview(swatch)
                let expected = try pixel(6, 6, in: swatch)
                swatch.removeFromSuperview()
                func matchesFill(_ color: NSColor) -> Bool {
                    color.alphaComponent > 0.95 && abs(color.redComponent - expected.redComponent) < 0.025
                        && abs(color.greenComponent - expected.greenComponent) < 0.025
                        && abs(color.blueComponent - expected.blueComponent) < 0.025
                }
                let corner = try pixel(block.minX + 1, block.minY + 1)
                try check(corner.alphaComponent < 0.1, "\(context) rounded top-left corner remains transparent")
                try check(try matchesFill(pixel(block.midX, block.minY + 1)), "\(context) fills the top edge beside the corner")
                try check(try matchesFill(pixel(block.midX, blankY)), "\(context) fills a completely empty line")
                try check(try matchesFill(pixel(block.maxX - 6, blankY)), "\(context) fills across the code block")
            }
            withExtendedLifetime(coordinator) {}
        }
    }

    private static func printedInk(_ data: Data) throws -> Int {
        guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider),
              let page = document.page(at: 1) else { throw CocoaError(.fileReadCorruptFile) }
        var pixels = [UInt8](repeating: 255, count: 1000 * 1200)
        try pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: 1000, height: 1200,
                                          bitsPerComponent: 8, bytesPerRow: 1000,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
            else { throw CocoaError(.fileReadCorruptFile) }
            context.concatenate(page.getDrawingTransform(.mediaBox, rect: CGRect(x: 0, y: 0, width: 1000, height: 1200),
                                                         rotate: 0, preserveAspectRatio: true))
            context.drawPDFPage(page)
        }
        return pixels.filter { $0 < 150 }.count
    }

    private static func hasVisibleGlyphs(_ image: NSImage?, on theme: PageTheme) -> Bool {
        guard let data = image?.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data) else { return false }
        var ink = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.5 else { continue }
                let brightness = (color.redComponent + color.greenComponent + color.blueComponent) / 3
                if theme.isDark ? brightness > 0.65 : brightness < 0.6 { ink += 1 }
                if ink > 20 { return true }
            }
        }
        return false
    }
}
#endif
