import Foundation

/// A display-only projection. Ranges address the unmodified source in NSTextView /
/// UITextView coordinates. Content spans can overlap (e.g. bold within a heading).
/// Only .marker ranges contain syntax that can be omitted from a rendered copy.
public struct MarkdownDocument: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case heading(Int), bold, italic, strike, link(String), marker
        case quote, bullet, ordered, task(Bool), rule, table
        case inlineCode, codeBlock(String), keyword, string, number, comment, function, type, operatorToken
        case math(String, display: Bool)
    }

    public struct Span: Equatable, Sendable {
        public let kind: Kind
        public let range: NSRange
    }

    public let spans: [Span]
    /// Only committed runs of backticks or tildes, in source order. The editor
    /// can hide them independently of indentation, list prefixes and language.
    public let fenceMarkers: [NSRange]
    private let fences: [NSRange]

    public init(_ source: String) {
        guard let text = MarkdownSource(source) else {
            spans = []
            fenceMarkers = []
            fences = []
            return
        }
        let parser = MarkdownParser(text)
        parser.parse()
        spans = parser.overflow ? [] : parser.spans
        fenceMarkers = parser.overflow ? [] : parser.fenceMarkers
        fences = parser.fences
    }

    public func isInCodeBlock(at utf16Offset: Int) -> Bool {
        fences.contains { $0.location <= utf16Offset && utf16Offset <= NSMaxRange($0) }
    }

    /// On typing, only scan fence lines through the caret. No syntax coloring,
    /// math parsing or attributed-string work is needed to decide about pairing.
    public static func isInCodeBlock(_ source: String, at utf16Offset: Int) -> Bool {
        guard utf16Offset >= 0, let text = MarkdownSource(source), utf16Offset <= text.count else { return false }
        var open: MarkdownSource.Fence?
        var start = 0
        while start < utf16Offset {
            let line = text.line(at: start)
            if let fence = text.fence(line, closing: open) {
                if open != nil { open = nil }
                else if line.next > line.end && line.next <= utf16Offset { open = fence }
            }
            start = line.next
        }
        return open != nil
    }
}

/// All delimiters are ASCII. Index individual UTF-16 units for scanning, but
/// slice the original NSString so emoji and combining characters survive intact.
private struct MarkdownSource {
    let value: NSString
    private let units: [UInt16]
    var count: Int { units.count }

    init?(_ source: String) {
        // Presentation limits must never reject an edit or truncate a saved note.
        guard source.utf16.count <= 2 * 1024 * 1024 else { return nil }
        value = source as NSString
        units = Array(source.utf16)
    }

    subscript(_ index: Int) -> Unicode.Scalar {
        guard units.indices.contains(index) else { return "\0" }
        return Unicode.Scalar(units[index]) ?? "\u{FFFD}"
    }

    func slice(_ start: Int, _ end: Int) -> String {
        value.substring(with: NSRange(location: start, length: end - start))
    }

    func skipSpaces(_ start: Int, _ end: Int) -> Int {
        var i = start
        while i < end && self[i].horizontal { i += 1 }
        return i
    }

    func runEnd(_ start: Int, _ end: Int) -> Int {
        let first = self[start]
        var i = start + 1
        while i < end && self[i] == first { i += 1 }
        return i
    }

    struct Line {
        let start: Int
        let end: Int
        let next: Int
    }

    func line(at start: Int) -> Line {
        var end = start
        while end < count && !self[end].newline { end += 1 }
        let split = self[end] == "\r" && self[end + 1] == "\n" ? 2 : 1
        return Line(start: start, end: end, next: min(end + split, count))
    }

    func listPrefix(_ start: Int, _ end: Int) -> (kind: MarkdownDocument.Kind, end: Int)? {
        let first = self[start]
        var i = start
        if first.decimal {
            while i < end && self[i].decimal { i += 1 }
            guard i - start <= 9 && (self[i] == "." || self[i] == ")") else { return nil }
        } else if first != "*" && first != "-" && first != "+" { return nil }
        i += 1
        guard i == end || self[i].horizontal else { return nil }
        let task = skipSpaces(i, end)
        if task + 3 <= end && self[task] == "[" && self[task + 2] == "]"
            && (task + 3 == end || self[task + 3].horizontal) {
            let flag = self[task + 1]
            if flag == " " || flag == "X" || flag == "x" { return (.task(flag != " "), task + 3) }
        }
        return (first.decimal ? .ordered : .bullet, i)
    }

    struct Fence {
        let start: Int
        let list: (kind: MarkdownDocument.Kind, end: Int)?
        let mark: Unicode.Scalar
        let width: Int
        let info: Int
        var marker: NSRange { NSRange(location: start, length: width) }
    }

    func fence(_ line: Line, closing: Fence? = nil) -> Fence? {
        let first = skipSpaces(line.start, line.end)
        // The opening delimiter may be the first content of a list item.
        // In a fence, list markers are ordinary source code.
        let list = closing == nil && first < line.end ? listPrefix(first, line.end) : nil
        let start = list.map { skipSpaces($0.end, line.end) } ?? first
        let mark = self[start]
        guard mark == "`" || mark == "~" else { return nil }
        let end = runEnd(start, line.end)
        let width = end - start
        guard width >= 3 else { return nil }
        let info = skipSpaces(end, line.end)
        if let closing {
            guard mark == closing.mark, width >= closing.width, info == line.end else { return nil }
        } else if mark == "`" && units[info..<line.end].contains(96) {
            return nil
        }
        return Fence(start: start, list: list, mark: mark, width: width, info: info)
    }
}

private extension Unicode.Scalar {
    var horizontal: Bool { self == " " || self == "\t" }
    var newline: Bool { self == "\n" || self == "\r" || self == "\u{2028}" || self == "\u{2029}" }
    var decimal: Bool { self >= "0" && self <= "9" }
    var letter: Bool { ("A"..."Z").contains(self) || ("a"..."z").contains(self) || value >= 128 }
    var identifier: Bool { letter || decimal || self == "_" }
    var punctuation: Bool {
        (33...47).contains(value) || (58...64).contains(value) ||
        (91...96).contains(value) || (123...126).contains(value)
    }
}

private final class MarkdownParser {
    typealias Kind = MarkdownDocument.Kind
    typealias Line = MarkdownSource.Line
    let text: MarkdownSource
    var spans: [MarkdownDocument.Span] = []
    var fenceMarkers: [NSRange] = []
    var fences: [NSRange] = []
    var overflow = false

    // Bound speculative matching on malformed inline input, including runs
    // of unpaired brackets and backticks. Ordinary scanning still continues.
    private var lookahead: Int

    init(_ text: MarkdownSource) {
        self.text = text
        lookahead = text.count * 8
    }

    private func add(_ kind: Kind, _ start: Int, _ end: Int) {
        guard start < end else { return }
        guard spans.count < 50_000 else { overflow = true; return }
        spans.append(.init(kind: kind, range: NSRange(location: start, length: end - start)))
    }

    // Fences take precedence over all inline syntax, including display math.
    func parse() {
        var prose = 0, start = 0
        while start < text.count && !overflow {
            let opening = text.line(at: start)
            start = opening.next
            guard let fence = text.fence(opening) else { continue }
            parseProse(prose, opening.start)
            if let list = fence.list {
                add(list.kind, text.skipSpaces(opening.start, fence.start), list.end)
            }
            if opening.next > opening.end {
                add(.marker, fence.list == nil ? opening.start : fence.start, opening.end)
                fenceMarkers.append(fence.marker)
            }
            var closing: Line?
            while start < text.count {
                let line = text.line(at: start)
                start = line.next
                if let closer = text.fence(line, closing: fence) {
                    fenceMarkers.append(closer.marker)
                    closing = line
                    break
                }
            }
            let end = closing?.start ?? text.count
            if opening.next > opening.end {
                fences.append(NSRange(location: opening.next, length: end - opening.next))
            }
            var tagEnd = fence.info
            while tagEnd < opening.end && !text[tagEnd].horizontal && tagEnd - fence.info < 64 { tagEnd += 1 }
            let tag = text.slice(fence.info, tagEnd).trimmingCharacters(in: CharacterSet(charactersIn: "{}.")).lowercased()
            add(.codeBlock(tag), opening.next, end)
            highlight(opening.next, end, language: tag)
            if let closing { add(.marker, closing.start, closing.end) }
            prose = start
        }
        parseProse(prose, text.count)
    }

    private func parseProse(_ start: Int, _ end: Int) {
        var offset = start, covered = start
        var table = false
        while offset < end && !overflow {
            let line = text.line(at: offset)
            offset = line.next
            if line.end <= covered { continue }
            if line.start < covered {
                covered = inline(covered, line.end, until: end)
                continue
            }
            var i = text.skipSpaces(line.start, line.end)
            while i < line.end && text[i] == ">" {
                add(.quote, i, i + 1)
                i = text.skipSpaces(i + 1, line.end)
            }
            guard i < line.end else { table = false; continue }
            var last = line.end
            while last > i && text[last - 1].horizontal { last -= 1 }
            let char = text[i]
            var heading = false, listItem = false
            if char == "#" {
                let hashes = text.runEnd(i, last)
                if hashes - i <= 6 && hashes < last && text[hashes].horizontal {
                    let content = text.skipSpaces(hashes, last)
                    var tail = last
                    while tail > content && text[tail - 1] == "#" { tail -= 1 }
                    if tail < last && tail > content && text[tail - 1].horizontal {
                        add(.marker, tail - 1, last)
                        last = tail - 1
                    }
                    add(.marker, i, content)
                    add(.heading(hashes - i), content, last)
                    heading = true
                    i = content
                }
            } else if (char == "-" || char == "*" || char == "_") && isRule(i, last) {
                add(.rule, i, last)
                table = false
                continue
            } else if let list = text.listPrefix(i, last) {
                add(list.kind, i, list.end)
                i = text.skipSpaces(list.end, last)
                listItem = true
            }
            // A display equation can own the following line, including a
            // minus sign or table delimiter. Never emit overlapping edits.
            covered = inline(i, last, until: heading ? last : end)
            if !heading && !listItem && covered <= line.end && offset < end {
                let next = text.line(at: offset)
                let first = text.skipSpaces(next.start, next.end)
                if first < next.end && (text[first] == "=" || text[first] == "-")
                    && text.skipSpaces(text.runEnd(first, next.end), next.end) == next.end {
                    add(.heading(text[first] == "=" ? 1 : 2), i, last)
                    add(.marker, first, next.end)
                    offset = next.next
                } else if isTableSeparator(first, next.end) && hasPipe(i, last) {
                    add(.bold, i, last)
                    add(.marker, first, next.end)
                    table = true
                    offset = next.next
                }
            }
            table = table && hasPipe(i, last)
            if table { add(.table, i, last) }
        }
    }

    private func isRule(_ start: Int, _ end: Int) -> Bool {
        var marks = 0
        for i in start..<end {
            if text[i] == text[start] { marks += 1 }
            else if !text[i].horizontal { return false }
        }
        return marks >= 3
    }

    private func hasPipe(_ start: Int, _ end: Int) -> Bool {
        (start..<end).contains { text[$0] == "|" && text[$0 - 1] != "\\" }
    }

    private func isTableSeparator(_ start: Int, _ end: Int) -> Bool {
        var i = start
        guard i < end && (text[i] == "|" || text[i] == ":" || text[i] == "-") else { return false }
        var pipe = text[i] == "|"
        if pipe { i = text.skipSpaces(i + 1, end) }
        var cells = 0
        while i < end {
            if text[i] == ":" { i += 1 }
            guard i < end && text[i] == "-" else { return false }
            i = text.runEnd(i, end)
            cells += 1
            if text[i] == ":" { i += 1 }
            i = text.skipSpaces(i, end)
            if i == end { break }
            guard text[i] == "|" else { return false }
            pipe = true
            i = text.skipSpaces(i + 1, end)
        }
        return pipe && cells > 0
    }

    private struct Delimiter {
        let mark: Unicode.Scalar
        let offset: Int
        let width: Int
    }

    /// Return the first unconsumed offset when display math crosses a line break.
    private func inline(_ start: Int, _ end: Int, until blockEnd: Int) -> Int {
        var i = start
        var emphasis: [Delimiter] = []
        var brackets: [(start: Int, label: Int)] = []
        while i < end && !overflow {
            let c = text[i]
            switch c {
            case "`":
                let first = text.runEnd(i, end)
                if let close = codeEnd(first, end, width: first - i) {
                    add(.marker, i, first)
                    add(.inlineCode, first, close)
                    add(.marker, close, close + first - i)
                    i = close + first - i
                } else { i = first }
            case "\\", "$":
                if let next = equation(at: i, end: end, blockEnd: blockEnd) {
                    i = next
                } else if c == "\\" && i + 1 < end && text[i + 1].punctuation {
                    // Leave both sides of unfinished LaTeX delimiters intact.
                    if !"()[]".unicodeScalars.contains(text[i + 1]) { add(.marker, i, i + 1) }
                    i += 2
                } else { i += 1 }
            case "*", "_", "~":
                let next = text.runEnd(i, end)
                let before = text[i - 1], after = text[next]
                let leftSpace = i == start || before.horizontal
                let rightSpace = next == end || after.horizontal
                let opens = !rightSpace && (!after.punctuation || leftSpace || before.punctuation)
                let closes = !leftSpace && (!before.punctuation || rightSpace || after.punctuation)
                if closes && (c != "_" || !opens || after.punctuation) {
                    while let prior = emphasis.last, prior.mark == c && i + prior.width <= next {
                        emphasis.removeLast()
                        let style: Kind = c == "~" ? .strike : prior.width == 2 ? .bold : .italic
                        add(.marker, prior.offset, prior.offset + prior.width)
                        add(style, prior.offset + prior.width, i)
                        add(.marker, i, i + prior.width)
                        i += prior.width
                    }
                }
                if opens && (c != "_" || !closes || before.punctuation) {
                    while i < next && emphasis.count < 32 {
                        let width = min(2, next - i)
                        if c == "~" && width != 2 { break }
                        emphasis.append(Delimiter(mark: c, offset: i, width: width))
                        i += width
                    }
                }
                i = next
            case "[":
                let image = i > start && text[i - 1] == "!" && (i - 1 == start || text[i - 2] != "\\")
                if brackets.count < 32 { brackets.append((image ? i - 1 : i, i + 1)) }
                i += 1
            case "]":
                if let prior = brackets.popLast(), prior.label < i, i + 1 < end, text[i + 1] == "(",
                   let (destination, close) = linkDestination(i + 2, end) {
                    add(.marker, prior.start, prior.label)
                    add(.link(destination), prior.label, i)
                    add(.marker, i, close + 1)
                    brackets.removeAll(keepingCapacity: true)
                    i = close + 1
                } else { i += 1 }
            case "<":
                var close = i + 1
                while close < end && text[close] != ">" && text[close] != "<" && !text[close].horizontal { close += 1 }
                if close < end && text[close] == ">" && close - i <= 4096 {
                    let target = text.slice(i + 1, close)
                    if target.hasPrefix("https://") || target.hasPrefix("http://") || target.hasPrefix("mailto:") {
                        add(.marker, i, i + 1)
                        add(.link(target), i + 1, close)
                        add(.marker, close, close + 1)
                        i = close + 1
                        continue
                    }
                }
                i += 1
            default:
                i += 1
            }
        }
        return i
    }

    private func codeEnd(_ start: Int, _ end: Int, width: Int) -> Int? {
        var i = start
        while i < end && lookahead > 0 {
            let next = text[i] == "`" ? text.runEnd(i, end) : i + 1
            lookahead -= next - i
            if text[i] == "`" && next - i == width { return i }
            i = next
        }
        return nil
    }

    private func equation(at start: Int, end: Int, blockEnd: Int) -> Int? {
        let mark = text[start], next = text[start + 1]
        let display = mark == "$" ? next == "$" : next == "["
        let width = mark == "$" && !display ? 1 : 2
        if mark == "\\" && next != "(" && next != "[" { return nil }
        let close: Unicode.Scalar = mark == "$" ? "$" : display ? "]" : ")"
        let content = start + width
        if width == 1 {
            guard content < end && !next.horizontal && text[start - 1] != "$" else { return nil }
        }
        let limit = min(display ? blockEnd : end, content + NoteEquation.maximumSourceLength + width)
        var i = content
        while i < limit && lookahead > 0 {
            lookahead -= 1
            let c = text[i]
            if c == mark && (width == 1 || (i + 1 < limit && text[i + 1] == close)) {
                // Do not join two prices such as "$5 and $10" or consume half
                // of the delimiter of a following display equation.
                if width == 1 && (text[i - 1].horizontal || text[i + 1].decimal || text[i + 1] == "$") { return nil }
                let latex = text.slice(content, i).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !latex.isEmpty else { return nil }
                add(.math(latex, display: display), start, i + width)
                return i + width
            }
            if c == "\\" && mark == "\\" && text[i + 1] == next { return nil }
            i += c == "\\" ? 2 : 1
        }
        return nil
    }

    // No target is fetched. A link label is the only visible part in preview.
    private func linkDestination(_ start: Int, _ end: Int) -> (String, Int)? {
        let first = text.skipSpaces(start, end)
        var i = first, depth = 0
        while i < end && i - first <= 4096 && lookahead > 0 {
            lookahead -= 1
            let c = text[i]
            if c == "\\" { i += 2; continue }
            if c == "(" { depth += 1 }
            if c == ")" {
                if depth == 0 { break }
                depth -= 1
            }
            if c.horizontal { break }
            i += 1
        }
        guard i > first && i < end && i - first <= 4096 && depth == 0 else { return nil }
        var target = text.slice(first, i)
        if target.hasPrefix("<") && target.hasSuffix(">") { target = String(target.dropFirst().dropLast()) }
        guard !target.isEmpty else { return nil }
        i = text.skipSpaces(i, end)
        if text[i] == "\"" || text[i] == "'" {
            let quote = text[i]
            i += 1
            while i < end && text[i] != quote && lookahead > 0 {
                lookahead -= 1
                i += text[i] == "\\" ? 2 : 1
            }
            guard i < end && text[i] == quote else { return nil }
            i = text.skipSpaces(i + 1, end)
        }
        return i < end && text[i] == ")" ? (target, i) : nil
    }
}

/// A small offline lexer. A fence selects its vocabulary, quote rules and
/// comment delimiters. Unknown or unlabelled fences get the common vocabulary.
private extension MarkdownParser {
    enum Language: CaseIterable {
        case generic, swift, python, javascript, c, java, kotlin, go, rust, ruby, sql, shell, json, html, css, yaml, lua

        init(_ name: String) {
            switch name {
            case "swift": self = .swift
            case "py", "python", "python3": self = .python
            case "js", "javascript", "jsx", "ts", "typescript", "tsx", "node", "mjs": self = .javascript
            case "c", "h", "c++", "cpp", "cxx", "c#", "cs", "csharp", "objc", "objective-c": self = .c
            case "java", "scala": self = .java
            case "kt", "kotlin": self = .kotlin
            case "go", "golang": self = .go
            case "rust", "rs": self = .rust
            case "ruby", "rb": self = .ruby
            case "sql", "mysql", "sqlite", "postgresql", "pgsql": self = .sql
            case "bash", "sh", "shell", "zsh", "fish", "powershell", "ps1": self = .shell
            case "json", "jsonc": self = .json
            case "html", "xml", "svg": self = .html
            case "css", "scss": self = .css
            case "yaml", "yml", "toml": self = .yaml
            case "lua": self = .lua
            default: self = .generic
            }
        }

        var hashComments: Bool {
            self == .python || self == .ruby || self == .shell || self == .yaml || self == .generic
        }
        var slashComments: Bool {
            !hashComments && self != .sql && self != .lua && self != .html || self == .generic
        }

        static let keywords: [Self: Set<String>] = {
            let lists: [Self: String] = [
                .swift: "actor any as associatedtype async await break case catch class continue default defer do else enum extension fallthrough fileprivate final for func guard if import in init inout internal is let nonisolated open operator override private protocol public repeat return self Self some static struct super switch throw throws try typealias var where while weak",
                .python: "and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield match case",
                .javascript: "abstract as async await break case catch class const continue debugger declare default delete do else enum export extends finally for from function get if implements import in instanceof interface let new of private protected public readonly return set static super switch this throw try type typeof var void while yield",
                .c: "alignas auto break case catch class const constexpr continue default delete do else enum explicit extern for foreach goto if include inline namespace new noexcept operator override private protected public register restrict return sizeof static struct switch template this throw try typedef typename union using virtual volatile while async await out ref internal sealed",
                .java: "abstract assert break case catch class const continue default do else enum extends final finally for if implements import instanceof interface native new package private protected public record return static super switch synchronized this throw throws try volatile while",
                .kotlin: "as break by catch class continue data do else enum for fun if import in interface is object package private protected public return sealed suspend this throw try val var when while",
                .go: "break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var",
                .rust: "as async await break const continue crate dyn else enum extern fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait type unsafe use where while",
                .ruby: "and begin break case class def do else elsif end ensure for if in module next not or raise rescue retry return self super then unless until when while yield",
                .sql: "add all alter and as asc avg begin between by case cast commit constraint count create cross database default delete desc distinct drop else end except exists foreign from full group having in index inner insert into is join key left like limit max min not offset on or order outer primary references returning right rollback select set sum table then transaction union unique update values view when where with",
                .shell: "alias case do done elif else esac export fi for function if in local readonly return set then unset until while",
                .lua: "and break do else elseif end for function goto if in local not or repeat return then until while"
            ]
            var result = lists.mapValues { Set($0.split(separator: " ").map(String.init)) }
            result[.generic] = result.values.reduce(into: Set<String>()) { $0.formUnion($1) }
            return result
        }()

        static let types: Set<String> = [
            "int", "integer", "bool", "boolean", "char", "float", "double", "long", "short", "unsigned",
            "signed", "void", "str", "string", "number", "byte", "uint", "uint32", "int32", "int64", "varchar",
            "u8", "i32", "i64", "f32", "f64", "usize", "any", "unknown", "never"
        ]
        static let literals: Set<String> = ["true", "false", "nil", "null", "True", "False", "None", "NULL", "undefined", "NaN"]
        static let declarations: Set<String> = ["def", "fn", "fun", "func", "function"]
    }

    // In unlabelled fences keep hash comments, but let a C/C++ include
    // directive go through the regular keyword and operator tokenizer.
    func isIncludeDirective(_ hash: Int, _ end: Int) -> Bool {
        let start = text.skipSpaces(hash + 1, end)
        guard start + 7 <= end, text.slice(start, start + 7) == "include" else { return false }
        let header = text.skipSpaces(start + 7, end)
        return header < end && (text[header] == "<" || text[header] == "\"")
    }

    func highlight(_ start: Int, _ end: Int, language name: String) {
        if name == "text" || name == "plaintext" || name == "txt" { return }
        let language = Language(name)
        var i = start, nextFunction = false, inTag = false, tagName = false
        while i < end && !overflow {
            let c = text[i], next = text[i + 1]
            let first = i
            if language == .html && c == "<" && next == "!" && text[i + 2] == "-" && text[i + 3] == "-" {
                i += 4
                while i < end && !(text[i] == "-" && text[i + 1] == "-" && text[i + 2] == ">") { i += 1 }
                i = min(end, i + 3)
                add(.comment, first, i)
            } else if language == .html && (c == "<" || c == ">") {
                inTag = c == "<"
                tagName = inTag
                add(.operatorToken, i, i + 1)
                i += 1
            } else if language == .html && !inTag {
                i += 1
            } else if (language.slashComments && c == "/" && next == "/") ||
                        (language.hashComments && c == "#" && !(language == .generic && isIncludeDirective(i, end))) ||
                        ((language == .sql || language == .lua) && c == "-" && next == "-") {
                while i < end && !text[i].newline { i += 1 }
                add(.comment, first, i)
            } else if c == "/" && next == "*" && (language.slashComments || language == .sql) {
                i += 2
                while i < end && !(text[i] == "*" && text[i + 1] == "/") { i += 1 }
                i = min(i + 2, end)
                add(.comment, first, i)
            } else if c == "\"" || c == "'" || c == "`" {
                let triple = (language == .python || language == .swift || language == .kotlin)
                    && c == next && text[i + 2] == c
                let width = triple ? 3 : 1
                i += width
                while i < end {
                    if text[i] == "\\" { i = min(i + 2, end); continue }
                    if text[i] == c && (!triple || (text[i + 1] == c && text[i + 2] == c)) {
                        i += width
                        break
                    }
                    if text[i].newline && !triple && c != "`" { break }
                    i += 1
                }
                let key = language == .json && text[text.skipSpaces(i, end)] == ":"
                add(key ? .type : .string, first, i)
            } else if c.decimal || (c == "." && next.decimal) {
                i = numericEnd(first, end)
                add(.number, first, i)
            } else if c.identifier || (c == "$" && next.identifier) {
                i += 1
                while i < end && text[i].identifier { i += 1 }
                if language == .html {
                    add(tagName ? .type : .keyword, first, i)
                    tagName = false
                    continue
                }
                let word = i - first <= 80 ? text.slice(first, i) : ""
                let token = language == .sql ? word.lowercased() : word
                if Language.keywords[language]?.contains(token) == true || Language.literals.contains(token) {
                    add(.keyword, first, i)
                } else if nextFunction || text[text.skipSpaces(i, end)] == "(" ||
                            (language == .rust && text[i] == "!") || (language == .shell && (c == "$" || first == start || text[first - 1].newline)) {
                    add(.function, first, i)
                } else if ("A"..."Z").contains(c) || Language.types.contains(token) {
                    add(.type, first, i)
                } else if (language == .yaml || language == .css) && text[text.skipSpaces(i, end)] == ":" {
                    add(.keyword, first, i)
                }
                nextFunction = Language.declarations.contains(word)
            } else {
                switch c {
                case "+", "-", "*", "/", "%", "=", "!", "<", ">", "|", "&", "~", "^", "?", ":", "@", "#":
                    add(.operatorToken, i, i + 1)
                default: break
                }
                i += 1
            }
        }
    }

    func numericEnd(_ start: Int, _ end: Int) -> Int {
        var i = start
        if text[start] == "0" && ("xXbBoO".unicodeScalars.contains(text[start + 1])) {
            i += 2
            while i < end && (text[i].decimal || ("a"..."f").contains(text[i]) || ("A"..."F").contains(text[i]) || text[i] == "_") { i += 1 }
            return i
        }
        while i < end && (text[i].decimal || text[i] == "_") { i += 1 }
        if text[i] == "." && text[i + 1].decimal {
            i += 1
            while i < end && (text[i].decimal || text[i] == "_") { i += 1 }
        }
        if text[i] == "e" || text[i] == "E" {
            var exponent = i + 1
            if text[exponent] == "+" || text[exponent] == "-" { exponent += 1 }
            if text[exponent].decimal {
                i = exponent + 1
                while i < end && text[i].decimal { i += 1 }
            }
        }
        return i
    }
}
