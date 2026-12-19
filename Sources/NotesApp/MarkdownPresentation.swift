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
        case .inlineCode, .codeBlock:
            attributes[.backgroundColor] = ThemeTextAttributes.color(theme.isDark ? "#202938" : "#EFF3F8")
        default: break
        }
        return attributes
    }

    #if os(macOS)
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
        editor.textStorage?.setAttributedString(copy)
        RuledTextLayout.refresh(editor)
    }

    static func highlight(_ editor: NSTextView, theme: PageTheme) {
        guard let editor = editor as? NotesTextView, !editor.hasMarkedText(),
              let layout = editor.layoutManager else { return }
        let parsed = MarkdownDocument(editor.string)
        if !editor.markdown.spans.isEmpty { clearHighlighting(editor) }
        editor.markdown = parsed
        for span in parsed.spans {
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
        editor.pageTextFormatting?.scheduleRefresh()
    }
    #else
    // UIKit's TextKit 1 lacks temporary colors. Keep the projected tint
    // alongside the canonical ink and remove it before every RTF conversion.
    static let tintKey = NSAttributedString.Key("io.inotes.markdownTint")

    static func highlighted(_ display: NSAttributedString, in editor: UITextView, theme: PageTheme) -> NSAttributedString {
        guard let editor = editor as? IOSPageTextView, editor.markedTextRange == nil else { return display }
        editor.markdown = MarkdownDocument(display.string)
        editor.pageTextFormatting?.scheduleRefresh()
        guard !editor.markdown.spans.isEmpty else { return display }
        let result = NSMutableAttributedString(attributedString: display)
        for span in editor.markdown.spans {
            if let color = tint(span.kind, theme: theme) {
                result.addAttributes([tintKey: color, .foregroundColor: color], range: span.range)
            }
        }
        return result
    }
    #endif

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
            return .monospacedSystemFont(ofSize: base.pointSize, weight: bold ? .bold : .regular)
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

extension MarkdownPresentation {
    static func formula(atCaretIn editor: PageNativeTextView) -> String? {
        #if os(macOS)
        guard editor.window?.firstResponder === editor, !editor.hasMarkedText() else { return nil }
        let caret = editor.selectedRange().location
        #else
        guard editor.isFirstResponder, editor.markedTextRange == nil else { return nil }
        let caret = editor.selectedRange.location
        #endif
        for span in editor.markdown.spans where span.range.location <= caret && caret <= NSMaxRange(span.range) {
            if case let .math(latex, _) = span.kind { return latex }
        }
        return nil
    }
}

/// Typeset the expression under the caret without replacing editable characters.
struct MarkdownFormulaHint: View {
    let source: String
    let theme: PageTheme
    @ViewState private var image: MTImage?

    var body: some View {
        ZStack {
            if let image {
                #if os(macOS)
                let graphic = Image(nsImage: image)
                #else
                let graphic = Image(uiImage: image)
                #endif
                graphic.resizable().scaledToFit()
                    .frame(maxWidth: min(350, image.size.width), maxHeight: min(130, image.size.height))
                    .padding(12)
                    .background(Color(platformPaper: theme), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.secondary.opacity(0.35)))
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                    .accessibilityLabel("Equation \(source)")
            }
        }
        .task(id: source + theme.textHex) {
            image = nil
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            image = MarkdownPresentation.equation(source, display: true, size: 23,
                                                  color: ThemeTextAttributes.color(theme.textHex))
        }
        .allowsHitTesting(false)
    }
}

private extension Color {
    @MainActor init(platformPaper theme: PageTheme) {
        #if os(macOS)
        self.init(nsColor: ThemeTextAttributes.color(theme.paperHex))
        #else
        self.init(uiColor: ThemeTextAttributes.color(theme.paperHex))
        #endif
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
        let scroll = NSTextView.scrollableTextView()
        if let view = scroll.documentView as? NSTextView {
            view.isEditable = false
            view.isSelectable = true
            view.usesAdaptiveColorMappingForDarkAppearance = false
            view.textContainerInset = NSSize(width: 24, height: 20)
            view.backgroundColor = ThemeTextAttributes.color(theme.paperHex)
            view.textStorage?.setAttributedString(content())
            view.setAccessibilityLabel("Markdown preview")
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {}
}
#else
extension MarkdownReaderText: UIViewRepresentable {
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.textContainerInset = UIEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        view.backgroundColor = ThemeTextAttributes.color(theme.paperHex)
        view.attributedText = content()
        view.accessibilityLabel = "Markdown preview"
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {}
}
#endif
