import Foundation

/// Native editors apply each change through their own text and undo systems.
/// Coordinates are UTF-16 offsets in the original, editable Markdown source.
public enum MarkdownTyping {
    public enum Input {
        case insert(String), backspace
    }

    public struct Edit: Equatable {
        public let range: NSRange
        public let replacement: String
        public let selection: NSRange

        public var movesCaretOnly: Bool { range.length == 0 && replacement.isEmpty }
        public var wrapsSelection: Bool { selection.length > 0 }
    }

    private static let pairs: [String: String] = ["(": ")", "[": "]", "{": "}", "\"": "\"", "'": "'"]

    /// Ignore normal keystrokes, multi-character input and attributed pastes.
    /// This check can run before asking the native text system for a string.
    public static func handlesInsertion(_ text: String) -> Bool {
        switch text {
        case "(", ")", "[", "]", "{", "}", "\"", "'", "“", "”", "‘", "’", "\n", "\r": true
        default: false
        }
    }

    public static func edit(_ input: Input, in source: String, selection: NSRange) -> Edit? {
        let text = source as NSString
        let start = selection.location
        guard start >= 0, start <= text.length, selection.length >= 0,
              selection.length <= text.length - start else { return nil }
        for position in [start, NSMaxRange(selection)] where position < text.length {
            guard text.rangeOfComposedCharacterSequence(at: position).location == position else { return nil }
        }
        let before = start > 0 ? text.substring(with: NSRange(location: start - 1, length: 1)) : ""
        let after = start < text.length ? text.substring(with: NSRange(location: start, length: 1)) : ""
        switch input {
        case .backspace:
            guard selection.length == 0, pairs[before] == after,
                  !escaped(text, at: start - 1), MarkdownDocument.isInCodeBlock(source, at: start) else { return nil }
            return Edit(range: NSRange(location: start - 1, length: 2), replacement: "",
                        selection: NSRange(location: start - 1, length: 0))
        case .insert("\n"), .insert("\r"):
            guard selection.length == 0 else { return nil }
            return newline(text, at: start, code: MarkdownDocument.isInCodeBlock(source, at: start),
                           before: before, after: after)
        case let .insert(key):
            guard handlesInsertion(key), MarkdownDocument.isInCodeBlock(source, at: start) else { return nil }
            let open: String
            switch key {
            case "“", "”": open = "\""
            case "‘", "’": open = "'"
            default: open = key
            }
            if selection.length == 0, escaped(text, at: start) {
                return key == open ? nil : insertion(open, at: start)
            }
            if selection.length == 0, open == after, pairs.values.contains(open) {
                return Edit(range: selection, replacement: "", selection: NSRange(location: start + 1, length: 0))
            }
            guard let close = pairs[open] else { return nil }
            if selection.length > 0 {
                // A selection crossing a fence may include ordinary prose.
                let selected = text.substring(with: selection)
                guard !selected.contains("```"), !selected.contains("~~~"),
                      MarkdownDocument.isInCodeBlock(source, at: NSMaxRange(selection)) else { return nil }
                return Edit(range: selection, replacement: open + selected + close,
                            selection: NSRange(location: start + 1, length: selection.length))
            }
            if open == close, before.last?.isLetter == true || before.last?.isNumber == true || before == "_" {
                // Don't insert a second apostrophe in a word or a lifetime.
                return key == open ? nil : insertion(open, at: start)
            }
            return insertion(open + close, at: start, moveBy: 1)
        }
    }

    private static func escaped(_ text: NSString, at index: Int) -> Bool {
        var cursor = index
        while cursor > 0, text.character(at: cursor - 1) == 92 { cursor -= 1 }
        return (index - cursor) % 2 == 1
    }

    private static func insertion(_ value: String, at start: Int, moveBy: Int? = nil) -> Edit {
        Edit(range: NSRange(location: start, length: 0), replacement: value,
             selection: NSRange(location: start + (moveBy ?? value.utf16.count), length: 0))
    }

    // Prefixes are matched only at the beginning of this line. Preserve
    // indentation and blockquote prefixes but reset completed task checkmarks.
    private static let marker = try! NSRegularExpression(
        pattern: #"^([ \t]*(?:>[ \t]*)*)(?:([-*+•☐☑])|([0-9]{1,9})([.)]))([ \t]+)(?:\[[ xX]\]([ \t]+))?"#
    )

    private static func newline(_ text: NSString, at cursor: Int, code: Bool, before: String, after: String) -> Edit? {
        var start = 0, end = 0
        text.getLineStart(&start, end: nil, contentsEnd: &end, for: NSRange(location: cursor, length: 0))
        guard start < cursor, cursor <= end else { return nil }
        // Bound the amount of whitespace a single key can duplicate.
        let leading = text.substring(with: NSRange(location: start, length: min(1_024, cursor - start)))
        if code {
            let indent = String(leading.prefix { $0 == " " || $0 == "\t" })
            let opener = before == "{" || before == "[" || before == "("
            guard opener || !indent.isEmpty else { return nil }
            let next = "\n" + indent + (opener ? (indent.hasPrefix("\t") ? "\t" : "    ") : "")
            let closingLine = opener && pairs[before] == after ? "\n" + indent : ""
            return insertion(next + closingLine, at: cursor, moveBy: next.utf16.count)
        }
        let prefix = leading as NSString
        guard let item = marker.firstMatch(in: leading, range: NSRange(location: 0, length: prefix.length)) else {
            return nil
        }
        func field(_ number: Int) -> String {
            let range = item.range(at: number)
            return range.location == NSNotFound ? "" : prefix.substring(with: range)
        }
        let indent = field(1)
        let body = NSRange(location: start + item.range.length, length: end - start - item.range.length)
        if text.rangeOfCharacter(from: CharacterSet.whitespaces.inverted, range: body).location == NSNotFound {
            let retained = indent.contains(">") ? indent : ""
            return Edit(range: NSRange(location: start, length: end - start), replacement: retained,
                        selection: NSRange(location: start + retained.utf16.count, length: 0))
        }
        var bullet = field(2)
        if bullet == "*" || bullet == "-" {
            var ruleCharacters = CharacterSet.whitespaces
            ruleCharacters.insert(charactersIn: bullet)
            if text.rangeOfCharacter(from: ruleCharacters.inverted, range: body).location == NSNotFound { return nil }
        }
        if let number = Int(field(3)) {
            guard number < 999_999_999 else { return nil }
            let next = String(number + 1)
            bullet = String(repeating: "0", count: max(0, field(3).count - next.count)) + next + field(4)
        }
        if bullet == "☑" { bullet = "☐" }
        let task = field(6).isEmpty ? "" : "[ ]" + field(6)
        return insertion("\n" + indent + bullet + field(5) + task, at: cursor)
    }
}
