import NotesCore
import SwiftMath
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The saved string is always the editable source. Rendering creates a separate
/// attributed copy so that attachments and token colors never enter the archive.
@MainActor
enum MarkdownPresentation {
    private typealias Attributes = [NSAttributedString.Key: Any]

    private static func tint(_ kind: MarkdownDocument.Kind, theme: PageTheme) -> NoteTextColor? {
        func color(_ light: String, _ dark: String) -> NoteTextColor {
            ThemeTextAttributes.color(theme.isDark ? dark : light)
        }
        switch kind {
        case .marker, .rule: return color("#616974", "#9BA6B5")
        case .link, .bullet, .ordered, .task, .quote, .keyword: return color("#064ABA", "#70BBFF")
        case .number: return color("#126548", "#B5CEA8")
        case .string: return color("#A31515", "#F4AD8C")
        case .comment: return color("#277327", "#86C27B")
        case .function: return color("#785011", "#DCDCAA")
        case .type, .math: return color("#006A69", "#51D6C3")
        case .operatorToken: return color("#81259F", "#DA91E5")
        case .codeBlock, .inlineCode: return ThemeTextAttributes.color(theme.textHex)
        default: return nil
        }
    }

    private static func style(_ kind: MarkdownDocument.Kind, theme: PageTheme) -> Attributes {
        var attributes: Attributes = [:]
        if let color = tint(kind, theme: theme) { attributes[.foregroundColor] = color }
        switch kind {
        case .strike: attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        case .link: attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
        case .inlineCode:
            attributes[.backgroundColor] = ThemeTextAttributes.color(theme.isDark ? "#202938" : "#EFF3F8")
        default: break
        }
        return attributes
    }

    private static let blockKey = NSAttributedString.Key("io.inotes.renderedCodeBlock")

    static func blockColor(_ theme: PageTheme) -> NoteTextColor {
        ThemeTextAttributes.color(theme.isDark ? "#202938" : "#EFF3F8")
    }

    // Track the rendered ranges after replacing markers and formulae. These
    // offsets may be very different from those in the editable source.
    static func renderedBlocks(_ content: NSAttributedString) -> [NSRange] {
        var ranges: [NSRange] = []
        content.enumerateAttribute(blockKey, in: NSRange(location: 0, length: content.length)) { key, range, _ in
            if key != nil { ranges.append(range) }
        }
        return ranges
    }

    static func blockRects(in editor: PageNativeTextView) -> [CGRect] {
        guard !editor.codeBlockRanges.isEmpty else { return [] }
        #if os(macOS)
        guard let layout = editor.layoutManager, let container = editor.textContainer else { return [] }
        let origin = editor.textContainerOrigin
        let width = editor.bounds.width - 2 * editor.textContainerInset.width
        #else
        let layout = editor.layoutManager, container = editor.textContainer
        let origin = CGPoint(x: editor.textContainerInset.left, y: editor.textContainerInset.top)
        let width = editor.bounds.width - editor.textContainerInset.left - editor.textContainerInset.right
        #endif
        guard width > 0, let length = layout.textStorage?.length else { return [] }
        // Use the complete first and last line fragments, including blank
        // lines, wraps and the extra space reserved by ruled paper.
        return editor.codeBlockRanges.compactMap { range in
            guard range.length > 0, NSMaxRange(range) <= length else { return nil }
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphs.length > 0, NSMaxRange(glyphs) <= layout.numberOfGlyphs else { return nil }
            let first = layout.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
            let last = layout.lineFragmentRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil)
            guard last.maxY > first.minY else { return nil }
            let padding: CGFloat = editor.markdown.fenceMarkers.isEmpty ? 0 : 3
            return CGRect(x: origin.x, y: origin.y + first.minY - padding, width: min(width, container.size.width),
                          height: last.maxY - first.minY + 2 * padding)
        }
    }

    static func editingFence(in editor: PageNativeTextView) -> NSRange? {
        #if os(macOS)
        let selection = editor.selectedRange()
        #else
        let selection = editor.selectedRange
        #endif
        guard editor.isEditable, selection.length == 0 else { return nil }
        return editor.markdown.fenceMarkers.first {
            $0.location < selection.location && selection.location < NSMaxRange($0)
        }
    }

    #if os(macOS)
    static func updateFenceVisibility(in editor: NotesTextView, reset: Bool = false) {
        guard !editor.hasMarkedText(), let layout = editor.layoutManager else { return }
        let active = editingFence(in: editor)
        guard reset || active != editor.revealedFence else { return }
        let markers = reset ? editor.markdown.fenceMarkers : [editor.revealedFence, active].compactMap { $0 }
        editor.revealedFence = active
        for marker in markers where NSMaxRange(marker) <= (editor.textStorage?.length ?? 0) {
            let color = marker == active ? ThemeTextAttributes.color(editor.formattingTheme.textHex) : NSColor.clear
            layout.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: marker)
        }
    }

    static func clearHighlighting(_ editor: NSTextView) {
        let range = NSRange(location: 0, length: editor.textStorage?.length ?? 0)
        for key: NSAttributedString.Key in [.foregroundColor, .backgroundColor, .strikethroughStyle,
                                          .underlineStyle, .strokeWidth, .obliqueness] {
            editor.layoutManager?.removeTemporaryAttribute(key, forCharacterRange: range)
        }
    }

    // Called only on the disposable render page. Size the content before
    // measuring text boxes and routing attached diagram connectors.
    static func renderForExport(_ editor: NotesTextView, theme: PageTheme, budget: MathBudget) {
        guard !editor.markdown.spans.isEmpty else { return }
        clearHighlighting(editor)
        let inset = editor.textContainerInset.width + (editor.textContainer?.lineFragmentPadding ?? 0)
        let copy = rendered(editor.attributedString(), theme: theme, width: editor.bounds.width - inset * 2, budget: budget)
        editor.markdown = MarkdownDocument("")
        editor.mathLayout.clear()
        editor.codeBlockRanges = renderedBlocks(copy)
        editor.textStorage?.setAttributedString(copy)
        RuledTextLayout.refresh(editor)
    }

    static func highlight(_ editor: NSTextView, theme: PageTheme) {
        guard let editor = editor as? NotesTextView, !editor.hasMarkedText(),
              let layout = editor.layoutManager else { return }
        for span in editor.markdown.spans {
            var attributes = style(span.kind, theme: theme)
            switch span.kind {
            case .heading, .bold: attributes[.strokeWidth] = -3.0
            case .italic: attributes[.obliqueness] = 0.22
            default: break
            }
            if !attributes.isEmpty {
                layout.addTemporaryAttributes(attributes, forCharacterRange: span.range)
            }
        }
        updateFenceVisibility(in: editor, reset: true)
        if !editor.codeBlockRanges.isEmpty { editor.needsDisplay = true }
    }
    #else
    // UIKit's TextKit 1 lacks temporary colors. Retain its projected tint
    // alongside the canonical ink and remove it before every RTF conversion.
    static let tintKey = NSAttributedString.Key("io.inotes.markdownTint")
    #endif

    // Fonts affect line layout and caret metrics, so temporary drawing colors
    // alone cannot give code fixed-width glyphs. Retain the author's font
    // for persistence and for restoring prose when delimiters are removed.
    static let sourceParagraphKey = NSAttributedString.Key("io.inotes.codeSourceParagraph")

    private static func insetCode(_ text: NSMutableAttributedString, range: NSRange) {
        text.enumerateAttribute(.paragraphStyle, in: range) { value, run, _ in
            let style = (value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
            style.headIndent = max(style.headIndent, 8)
            style.firstLineHeadIndent = max(style.firstLineHeadIndent, 8)
            if style.tailIndent <= 0 { style.tailIndent = min(style.tailIndent, -8) }
            text.addAttributes([.paragraphStyle: style, sourceParagraphKey: value ?? NSNull()], range: run)
        }
    }

    static let sourceFontKey = NSAttributedString.Key("io.inotes.markdownSourceFont")

    static func highlighted(_ display: NSAttributedString, in editor: PageNativeTextView,
                            theme: PageTheme) -> NSAttributedString {
        #if os(macOS)
        if !editor.markdown.spans.isEmpty { clearHighlighting(editor) }
        #endif
        editor.markdown = MarkdownDocument(display.string)
        editor.codeBlockRanges = editor.markdown.spans.compactMap {
            if case .codeBlock = $0.kind { return $0.range }
            return nil
        }
        editor.pageTextFormatting?.scheduleRefresh()
        guard !editor.markdown.spans.isEmpty else {
            editor.revealedFence = nil
            return display
        }
        let result = NSMutableAttributedString(attributedString: display)
        for span in editor.markdown.spans {
            switch span.kind {
            case .inlineCode, .codeBlock:
                if case .codeBlock = span.kind { insetCode(result, range: span.range) }
                display.enumerateAttribute(.font, in: span.range) { value, range, _ in
                    let original = value as? NoteTextFont ?? .systemFont(ofSize: 16)
                    result.addAttributes([sourceFontKey: original, .font: font(original, kind: span.kind)], range: range)
                }
            default: break
            }
            #if os(iOS)
            if let color = tint(span.kind, theme: theme) {
                result.addAttributes([tintKey: color, .foregroundColor: color], range: span.range)
            }
            #endif
        }
        #if os(iOS)
        editor.revealedFence = editingFence(in: editor)
        for marker in editor.markdown.fenceMarkers where marker != editor.revealedFence {
            result.addAttributes([tintKey: UIColor.clear, .foregroundColor: UIColor.clear], range: marker)
        }
        #endif
        return result
    }

    static func sourceFont(in run: [NSAttributedString.Key: Any]) -> NoteTextFont? {
        guard let base = run[sourceFontKey] as? NoteTextFont,
              let shown = run[.font] as? NoteTextFont else { return nil }
        // Honor a deliberate font change applied by the native format panel.
        return shown == font(base, kind: .inlineCode) ? base : nil
    }

    // SwiftMath silently skips unsupported characters. Translate common
    // handwritten math notation, or leave the complete source visible.
    static func mathSource(_ source: String) -> String? {
        let symbols: [Character: String] = [
            "π": "pi", "θ": "theta", "α": "alpha", "β": "beta", "γ": "gamma", "δ": "delta",
            "μ": "mu", "σ": "sigma", "λ": "lambda", "ω": "omega", "Δ": "Delta", "Σ": "Sigma",
            "∞": "infty", "∑": "sum", "∫": "int", "∂": "partial", "×": "times",
            "÷": "div", "±": "pm", "≤": "leq", "≥": "geq", "≠": "neq", "→": "to"
        ]
        var result = "", escaped = false
        for character in source {
            if let command = symbols[character], !escaped {
                result += "\\\(command) "
            } else if !escaped && (character == "'" || character == "′" || character == "’") {
                result += #"^{\prime}"#
            } else if character == "−" {
                result += "-"
            } else if character.isWhitespace {
                result += " "
            } else {
                guard character.isASCII, escaped || !"$%#~".contains(character) else { return nil }
                result.append(character)
            }
            escaped = character == "\\" && !escaped
        }
        return result
    }

    static func equation(_ source: String, display: Bool, size: CGFloat, color: NoteTextColor) -> MTImage? {
        guard let latex = mathSource(source) else { return nil }
        let points = max(10, min(72, size))
        guard let bounds = EquationDisplayView.validatedSize(latex: latex, fontSize: Double(points)),
              bounds.width < 3600, bounds.height < 1400, bounds.width * bounds.height <= 1_000_000 else { return nil }
        let renderer = MTMathImage(latex: EquationDisplayView.normalizedSource(latex),
                                   fontSize: points, textColor: color,
                                   labelMode: display ? .display : .text, textAlignment: .left)
        // Insets ensure even an empty group has a nonzero drawing surface.
        renderer.contentInsets = .init(top: 2, left: 2, bottom: 2, right: 2)
        let (error, image) = renderer.asImage()
        guard error == nil, let image, image.size.width > 0, image.size.height > 0 else { return nil }
        return image
    }

    private static func font(_ base: NoteTextFont, kind: MarkdownDocument.Kind) -> NoteTextFont {
        var font = base
        switch kind {
        case .inlineCode, .codeBlock, .table:
            #if os(macOS)
            let bold = NSFontManager.shared.traits(of: base).contains(.boldFontMask)
            #else
            let bold = base.fontDescriptor.symbolicTraits.contains(.traitBold)
            #endif
            let name = bold ? "Menlo-Bold" : "Menlo-Regular"
            return NoteTextFont(name: name, size: base.pointSize)
                ?? .monospacedSystemFont(ofSize: base.pointSize, weight: bold ? .bold : .regular)
        case let .heading(level):
            let multiplier = [1.8, 1.55, 1.35, 1.2, 1.1, 1.0][level - 1]
            font = ThemeTextAttributes.resizedFont(base, to: base.pointSize * multiplier)
        default: break
        }
        #if os(macOS)
        return NSFontManager.shared.convert(font, toHaveTrait: kind == .italic ? .italicFontMask : .boldFontMask)
        #else
        let traits = font.fontDescriptor.symbolicTraits.union(kind == .italic ? .traitItalic : .traitBold)
        guard let descriptor = font.fontDescriptor.withSymbolicTraits(traits) else { return font }
        return UIFont(descriptor: descriptor, size: font.pointSize)
        #endif
    }

    // Scope expensive work to a single page, including all of its boxes.
    final class MathBudget {
        var attempts = 256
        var area: CGFloat = 4_000_000
    }

    static func rendered(_ displayed: NSAttributedString, theme: PageTheme, width: CGFloat,
                         budget: MathBudget = MathBudget()) -> NSAttributedString {
        let parsed = MarkdownDocument(displayed.string)
        guard !parsed.spans.isEmpty else { return displayed }
        let result = NSMutableAttributedString(attributedString: displayed)
        var replacements: [(NSRange, NSAttributedString)] = []
        let source = displayed.string as NSString
        // Lay down the table font first, then apply rich emphasis inside cells.
        let rows = parsed.spans.filter { $0.kind == .table }
        if !rows.isEmpty {
            var literal = IndexSet()
            for span in parsed.spans {
                switch span.kind {
                case .math, .inlineCode, .marker:
                    literal.insert(integersIn: span.range.location..<NSMaxRange(span.range))
                default: break
                }
            }
            for row in rows {
                let range = row.range
                result.enumerateAttribute(.font, in: range) { value, run, _ in
                    let original = value as? NoteTextFont ?? .systemFont(ofSize: 16)
                    result.addAttribute(.font, value: font(original, kind: .table), range: run)
                }
                let end = NSMaxRange(range)
                var separators: [Int] = []
                for i in range.location..<end where source.character(at: i) == 124 && !literal.contains(i) {
                    if i == range.location || source.character(at: i - 1) != 92 { separators.append(i) }
                }
                let inner = separators.filter { $0 != range.location && $0 + 1 != end }
                guard !inner.isEmpty, inner.count <= 20 else { continue }
                let paragraph = NSMutableParagraphStyle()
                let columnWidth = max(24, (width - 12) / CGFloat(inner.count + 1))
                paragraph.tabStops = (1...inner.count).map {
                    NSTextTab(textAlignment: .left, location: CGFloat($0) * columnWidth)
                }
                paragraph.paragraphSpacing = 4
                result.addAttribute(.paragraphStyle, value: paragraph, range: range)
                for i in separators {
                    let separator = i == range.location || i + 1 == end ? "" : "\t"
                    replacements.append((NSRange(location: i, length: 1), NSAttributedString(string: separator)))
                }
            }
        }
        for span in parsed.spans {
            let range = span.range
            let attributes = style(span.kind, theme: theme)
            if !attributes.isEmpty { result.addAttributes(attributes, range: range) }
            func replace(_ text: String) {
                let attributes = result.attributes(at: range.location, effectiveRange: nil)
                replacements.append((range, NSAttributedString(string: text, attributes: attributes)))
            }
            switch span.kind {
            case .marker:
                // Remove the newline with a fence or table separator on its own line.
                var end = NSMaxRange(range)
                if (range.location == 0 || source.character(at: range.location - 1) == 10), end < source.length {
                    if source.character(at: end) == 13 { end += 1 }
                    if end < source.length, source.character(at: end) == 10 { end += 1 }
                }
                replacements.append((NSRange(location: range.location, length: end - range.location), NSAttributedString(string: "")))
            case .quote: replace("▎")
            case .bullet: replace("•")
            case let .task(checked): replace(checked ? "☑" : "☐")
            case .rule: replace("────────────")
            case let .link(destination):
                if let url = URL(string: destination), ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                    result.addAttribute(.link, value: url, range: range)
                }
            case .heading, .bold, .italic, .inlineCode, .codeBlock:
                if case .codeBlock = span.kind {
                    result.addAttribute(blockKey, value: range.location, range: range)
                    if result.attribute(sourceParagraphKey, at: range.location, effectiveRange: nil) == nil {
                        insetCode(result, range: range)
                    }
                }
                result.enumerateAttribute(.font, in: range) { value, run, _ in
                    let original = value as? NoteTextFont ?? .systemFont(ofSize: 16)
                    result.addAttribute(.font, value: font(original, kind: span.kind), range: run)
                }
            case let .math(latex, display):
                let run = result.attributes(at: range.location, effectiveRange: nil)
                let size = (run[.font] as? NoteTextFont)?.pointSize ?? 16
                let ink = displayed.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? NoteTextColor
                guard budget.area > 0, budget.attempts > 0 else { continue }
                budget.attempts -= 1
                guard let image = equation(latex, display: display, size: display ? size * 1.35 : size,
                        color: ink ?? ThemeTextAttributes.color(theme.textHex)) else { continue }
                budget.area -= image.size.width * image.size.height
                let scale = min(1, max(20, width - 12) / image.size.width)
                let height = image.size.height * scale
                let attachment = NSTextAttachment()
                attachment.image = image
                attachment.bounds = CGRect(x: 0, y: min(0, (size * 0.55 - height) / 2),
                                           width: image.size.width * scale, height: height)
                #if os(macOS)
                image.accessibilityDescription = latex
                #else
                image.accessibilityLabel = latex
                #endif
                let formula = NSMutableAttributedString(attachment: attachment)
                if display {
                    let paragraph = NSMutableParagraphStyle()
                    paragraph.alignment = .center
                    paragraph.paragraphSpacing = 6
                    formula.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: formula.length))
                }
                replacements.append((range, formula))
            default: break
            }
        }
        var next = result.length
        for (range, replacement) in replacements.sorted(by: { $0.0.location > $1.0.location }) {
            guard NSMaxRange(range) <= next else { continue }
            result.replaceCharacters(in: range, with: replacement)
            next = range.location
        }
        return result
    }
}

/// Keeps the original UTF-16 indices intact, including through native undo.
/// TextKit reserves one space for the formula and suppresses only its glyphs.
/// A caret inside the delimiters restores the editable run in place.
@MainActor
final class MarkdownMathLayout {
    struct Formula {
        let range: NSRange
        let image: MTImage
        func size(in container: NSTextContainer) -> CGSize {
            let available = max(12, container.size.width - 2 * container.lineFragmentPadding - 8)
            let scale = min(1, available / image.size.width)
            return CGSize(width: image.size.width * scale, height: image.size.height * scale)
        }
    }

    private struct Key: Hashable {
        let latex: String
        let display: Bool
        let size: CGFloat
        let color: String
    }
    private var cache: [Key: MTImage] = [:]
    private var expressions: [MarkdownDocument.Span] = []
    private var editing: NSRange?
    private(set) var starts: [Int: Formula] = [:]
    private(set) var hidden = IndexSet()

    func clear() {
        starts.removeAll()
        expressions.removeAll()
        cache.removeAll()
        hidden.removeAll()
        editing = nil
    }

    @discardableResult
    func update(in editor: PageNativeTextView, reload: Bool = false, endEditing: Bool = false) -> Bool {
        #if os(macOS)
        guard !editor.hasMarkedText(), let storage = editor.textStorage else { return false }
        let selection = editor.selectedRange()
        #else
        guard editor.markedTextRange == nil else { return false }
        let storage = editor.textStorage
        let selection = editor.selectedRange
        #endif
        if reload {
            expressions = editor.markdown.spans.filter {
                if case .math = $0.kind { return true }
                return false
            }
        }
        guard !expressions.isEmpty || !starts.isEmpty || editing != nil else { return false }
        let active = endEditing || !editor.isEditable ? nil : expressions.first {
            $0.range.location < selection.location && selection.location < NSMaxRange($0.range)
        }?.range
        guard reload || editing != active else { return false }
        editing = active
        var recent: [Key: MTImage] = [:]
        var remaining: CGFloat = 4_000_000
        starts.removeAll(keepingCapacity: true)
        hidden.removeAll()
        for span in expressions.prefix(256) where span.range != active && remaining > 0 {
            guard case let .math(latex, display) = span.kind, NSMaxRange(span.range) <= storage.length else { continue }
            let run = storage.attributes(at: span.range.location, effectiveRange: nil)
            let size = ((run[.font] as? NoteTextFont)?.pointSize ?? 16) * (display ? 1.35 : 1)
            let color = run[.foregroundColor] as? NoteTextColor ?? ThemeTextAttributes.color(editor.formattingTheme.textHex)
            let key = Key(latex: latex, display: display, size: size, color: ThemeTextAttributes.hex(color))
            guard let image = recent[key] ?? cache[key] ?? MarkdownPresentation.equation(latex, display: display, size: size, color: color) else { continue }
            recent[key] = image
            remaining -= image.size.width * image.size.height
            starts[span.range.location] = Formula(range: span.range, image: image)
            hidden.insert(integersIn: span.range.location..<NSMaxRange(span.range))
        }
        cache = recent
        RuledTextLayout.refreshMath(in: editor)
        #if os(macOS)
        editor.equationControls.refresh()
        #endif
        return true
    }

    func placements(in editor: PageNativeTextView) -> [(formula: Formula, frame: CGRect)] {
        guard !starts.isEmpty else { return [] }
        #if os(macOS)
        guard let layout = editor.layoutManager, let container = editor.textContainer else { return [] }
        let origin = editor.textContainerOrigin
        #else
        let layout = editor.layoutManager, container = editor.textContainer
        let origin = CGPoint(x: editor.textContainerInset.left, y: editor.textContainerInset.top)
        #endif
        guard let length = layout.textStorage?.length else { return [] }
        return starts.values.compactMap { formula in
            guard NSMaxRange(formula.range) <= length else { return nil }
            let glyph = layout.glyphIndexForCharacter(at: formula.range.location)
            guard glyph < layout.numberOfGlyphs else { return nil }
            let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let offset = layout.location(forGlyphAt: glyph)
            let size = formula.size(in: container)
            return (formula, CGRect(x: origin.x + fragment.minX + offset.x,
                                    y: origin.y + fragment.midY - size.height / 2,
                                    width: size.width, height: size.height))
        }
    }
}

struct MarkdownReader: View {
    let sheet: NoteNode
    let theme: PageTheme
    @Environment(\.dismiss) private var dismiss
    @ViewState private var guide = false

    private static let examples = #"""
    # Heading
    **Bold**   *Italic*   ~~Strikethrough~~   `inline code`
    [Link](https://example.com)

    * Bullet
    1. Numbered item
    - [ ] Task
    - [x] Completed task
    > Quotation

    | Column | Column |
    | ------ | ------ |
    | Value  | Value  |

    Inline math \(e^{i\pi} + 1 = 0\) or $x^2$

    $$
    \int_0^1 x^2 \,dx = \frac{1}{3}
    $$

    ```swift
    func square(_ n: Int) -> Int {
        return n * n
    }
    ```
    """#

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Markdown").font(.headline)
                Spacer()
                Picker("View", selection: $guide) {
                    Text("Preview").tag(false)
                    Text("Syntax").tag(true)
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize()
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding()
            Divider()
            if guide {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Write Markdown in page text or a text box. Press Return to continue a list, or Return on an empty item to end it. Inside fenced code, matching brackets close automatically.")
                        Text(verbatim: Self.examples).font(.system(.body, design: .monospaced))
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            .padding().background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
                    }.padding(24)
                }
            } else if sheet.body.isEmpty && sheet.textBoxes.allSatisfy({ $0.text.isEmpty }) {
                ContentUnavailableView("No text yet", systemImage: "text.alignleft",
                                       description: Text("Choose Syntax to see examples for page text and text boxes."))
            } else {
                GeometryReader { proxy in
                    MarkdownReaderText(sheet: sheet, theme: theme, width: max(100, proxy.size.width - 60))
                        .id(proxy.size.width)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, idealWidth: 720, minHeight: 380, idealHeight: 580)
        #endif
    }
}

private struct MarkdownReaderText {
    let sheet: NoteNode
    let theme: PageTheme
    let width: CGFloat

    @MainActor
    func content() -> NSAttributedString {
        let result = NSMutableAttributedString(string: "")
        let color = ThemeTextAttributes.color(theme.textHex)
        let budget = MarkdownPresentation.MathBudget()
        func append(_ text: String, rtf: Data?) {
            let canonical = rtf.flatMap { ThemeTextAttributes.readRTF($0, text: text) }
                ?? NSAttributedString(string: text, attributes: [.font: NoteTextFont.systemFont(ofSize: 16)])
            let display = ThemeTextAttributes.display(canonical, theme: theme)
            result.append(MarkdownPresentation.rendered(display, theme: theme, width: width, budget: budget))
        }
        append(sheet.body, rtf: sheet.richTextRTF)
        for (index, box) in sheet.textBoxes.enumerated() where !box.text.isEmpty {
            let separator = result.length > 0 ? "\n\n" : ""
            result.append(NSAttributedString(string: "\(separator)Text box \(index + 1)\n", attributes: [
                .font: NoteTextFont.systemFont(ofSize: 12, weight: .semibold),
                .foregroundColor: color.withAlphaComponent(0.7)
            ]))
            append(box.text, rtf: box.rtfData)
        }
        return result
    }
}

#if os(macOS)
extension MarkdownReaderText: NSViewRepresentable {
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.backgroundColor = ThemeTextAttributes.color(theme.paperHex)
        let view = RichTextEditor.makeNativeTextView()
        view.isEditable = false
        view.isSelectable = true
        view.isContinuousSpellCheckingEnabled = false
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 24, height: 20)
        view.formattingTheme = theme
        let value = content()
        view.codeBlockRanges = MarkdownPresentation.renderedBlocks(value)
        view.textStorage?.setAttributedString(value)
        view.setAccessibilityLabel("Markdown preview")
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {}
}
#else
extension MarkdownReaderText: UIViewRepresentable {
    func makeUIView(context: Context) -> UITextView {
        let view = IOSPageTextView()
        view.isEditable = false
        view.isSelectable = true
        view.textContainerInset = UIEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        view.backgroundColor = ThemeTextAttributes.color(theme.paperHex)
        view.formattingTheme = theme
        let value = content()
        view.codeBlockRanges = MarkdownPresentation.renderedBlocks(value)
        view.attributedText = value
        view.accessibilityLabel = "Markdown preview"
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {}
}
#endif

/// An explicitly confirmed equation edit replaces the source once, preserving
/// delimiters, whitespace around the formula and the normal native undo path.
@MainActor
final class MarkdownEquationDraft {
    private weak var editor: PageNativeTextView?
    private let range: NSRange
    private let source: String
    private let inner: NSRange
    let latex: String
    let display: Bool
    let theme: PageTheme

    init?(editor: PageNativeTextView, range: NSRange) {
        #if os(macOS)
        guard let storage = editor.textStorage, !editor.hasMarkedText() else { return nil }
        #else
        guard editor.markedTextRange == nil else { return nil }
        let storage = editor.textStorage
        #endif
        guard editor.isEditable, NSMaxRange(range) <= storage.length,
              let span = editor.markdown.spans.first(where: { $0.range == range }),
              case let .math(latex, display) = span.kind else { return nil }
        let source = (storage.string as NSString).substring(with: range)
        let inner = (source as NSString).range(of: latex, options: .literal)
        guard inner.location != NSNotFound else { return nil }
        self.editor = editor
        self.range = range
        self.source = source
        self.inner = inner
        self.latex = latex
        self.display = display
        theme = editor.formattingTheme
    }

    func preview(_ value: String) -> MTImage? {
        guard value.utf16.count <= NoteEquation.maximumSourceLength else { return nil }
        let replacement = (source as NSString).replacingCharacters(in: inner, with: value)
        guard MarkdownDocument(replacement).spans.contains(where: {
            if case let .math(_, block) = $0.kind {
                return $0.range.length == replacement.utf16.count && block == display
            }
            return false
        }) else { return nil }
        return MarkdownPresentation.equation(value, display: display, size: 23, color: ThemeTextAttributes.color(theme.textHex))
    }

    func commit(_ value: String) -> Bool {
        guard let editor, editor.isEditable, preview(value) != nil else { return false }
        #if os(macOS)
        guard let storage = editor.textStorage, !editor.hasMarkedText() else { return false }
        #else
        guard editor.markedTextRange == nil else { return false }
        let storage = editor.textStorage
        #endif
        guard range.location >= 0, NSMaxRange(range) <= storage.length,
              (storage.string as NSString).substring(with: range) == source,
              editor.markdown.spans.contains(where: { $0.range == range && $0.kind == .math(latex, display: display) })
        else { return false }
        if latex == value { return true }
        let part = NSRange(location: range.location + inner.location, length: inner.length)
        let candidate = NSMutableAttributedString(attributedString: ThemeTextAttributes.canonical(storage, theme: theme))
        candidate.replaceCharacters(in: part, with: value)
        if let validate = editor.pageTextFormatting?.validate {
            guard let rtf = ThemeTextAttributes.rtf(candidate), validate(editor, candidate.string, rtf) else { return false }
        }
        let caret = NSMaxRange(range) - inner.length + value.utf16.count
        #if os(macOS)
        editor.breakUndoCoalescing()
        let replacement = candidate.attributedSubstring(from: NSRange(location: part.location, length: value.utf16.count))
        editor.insertText(ThemeTextAttributes.display(replacement, theme: theme), replacementRange: part)
        editor.breakUndoCoalescing()
        guard editor.string == candidate.string else { return false }
        editor.setSelectedRange(NSRange(location: caret, length: 0))
        #else
        guard let start = editor.position(from: editor.beginningOfDocument, offset: part.location),
              let end = editor.position(from: start, offset: part.length),
              let textRange = editor.textRange(from: start, to: end) else { return false }
        editor.replace(textRange, withText: value)
        guard editor.text == candidate.string else { return false }
        editor.selectedRange = NSRange(location: caret, length: 0)
        editor.delegate?.textViewDidChange?(editor)
        #endif
        editor.undoManager?.setActionName("Edit Equation")
        return true
    }
}

struct MarkdownEquationPanel: View {
    let draft: MarkdownEquationDraft
    let close: () -> Void
    @ViewState private var text: String
    @ViewState private var rejected = false
    @FocusState private var focused: Bool

    init(draft: MarkdownEquationDraft, close: @escaping () -> Void) {
        self.draft = draft
        self.close = close
        _text = SwiftUI.State(initialValue: draft.latex)
    }

    var body: some View {
        let image = draft.preview(text)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Edit equation").font(.headline)
                Spacer()
                Button("Cancel", role: .cancel, action: close).keyboardShortcut(.cancelAction)
                Button {
                    if draft.commit(text) { close() } else { rejected = true }
                } label: {
                    Image(systemName: "checkmark").frame(width: 22, height: 18)
                }
                .buttonStyle(.borderedProminent)
                .disabled(image == nil)
                .accessibilityLabel("Save equation")
                .help("Save equation")
                .keyboardShortcut(.return, modifiers: .command)
            }
            TextEditor(text: $text)
                .font(.custom("Menlo", size: 15)).focused($focused)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .frame(height: 80)
                .padding(5)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.secondary.opacity(0.35)))
                .accessibilityLabel("LaTeX source")
            ZStack {
                if let image {
                    #if os(macOS)
                    let graphic = Image(nsImage: image)
                    #else
                    let graphic = Image(uiImage: image)
                    #endif
                    graphic.resizable().scaledToFit().frame(maxWidth: image.size.width, maxHeight: image.size.height)
                } else {
                    Text("Check the LaTeX expression.").foregroundStyle(.secondary)
                }
            }
            .padding(8).frame(maxWidth: .infinity).frame(height: 92)
            .background(Color(hex: draft.theme.paperHex), in: RoundedRectangle(cornerRadius: 9))
            if rejected {
                Text("The page changed or the edit couldn’t be saved. Reopen the equation to try again.")
                    .font(.callout).foregroundStyle(.red)
            }
        }
        .frame(width: 340).padding(16)
        .onAppear { focused = true }
    }
}
