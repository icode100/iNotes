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

        // The editor's layout manager can color code while the backing text
        // and each saved RTF run retain the author's original style.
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
        try check((original[.font] as? NSFont)?.familyName == font.familyName, "source font")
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
            try check(try renderedFont("let").isFixedPitch, "monospaced code")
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
