#if !INOTES_STANDALONE_TESTS
import XCTest
#endif
import Foundation
@testable import NotesCore

final class MarkdownTypingTests: XCTestCase {
    private let fence = "```"

    private func caret(_ source: String) -> NSRange {
        NSRange(location: source.utf16.count, length: 0)
    }

    private func atEnd(_ input: String, in source: String) -> MarkdownTyping.Edit? {
        MarkdownTyping.edit(.insert(input), in: source, selection: caret(source))
    }

    func testCodeBracketPairs() throws {
        let prefix = "Heading 🪶\n" + fence + "swift\nrun"
        for (open, close) in [("(", ")"), ("[", "]"), ("{", "}")] {
            let change = try XCTUnwrap(atEnd(open, in: prefix))
            let edited = (prefix as NSString).replacingCharacters(in: change.range, with: change.replacement)
            XCTAssertEqual(edited, prefix + open + close)
            XCTAssertEqual(change.selection, caret(prefix + open))
            let skip = try XCTUnwrap(MarkdownTyping.edit(.insert(close), in: edited, selection: change.selection))
            XCTAssertTrue(skip.movesCaretOnly)
            XCTAssertEqual(skip.selection, caret(edited))
            let deletion = try XCTUnwrap(MarkdownTyping.edit(.backspace, in: edited, selection: change.selection))
            XCTAssertEqual((edited as NSString).replacingCharacters(in: deletion.range, with: deletion.replacement), prefix)
            XCTAssertEqual(deletion.selection, caret(prefix))
            XCTAssertNil(atEnd(close, in: prefix))
        }
        XCTAssertNil(MarkdownTyping.edit(.backspace, in: "[]", selection: NSRange(location: 1, length: 0)))
    }

    func testCodeSelectionWrappingAndQuotes() throws {
        let prefix = "~~~python\nname = "
        let selected = "ab🦩c"
        let content = prefix + selected + "\n~~~"
        let range = NSRange(location: prefix.utf16.count, length: selected.utf16.count)
        let change = try XCTUnwrap(MarkdownTyping.edit(.insert("["), in: content, selection: range))
        XCTAssertEqual(change.replacement, "[" + selected + "]")
        XCTAssertTrue(change.wrapsSelection)
        XCTAssertEqual(change.selection, NSRange(location: range.location + 1, length: range.length))
        XCTAssertNil(MarkdownTyping.edit(.insert("("), in: content,
            selection: NSRange(location: range.location, length: range.length + 4)))
        for quote in ["'", "\""] {
            let pair = try XCTUnwrap(atEnd(quote, in: prefix))
            XCTAssertEqual(pair.replacement, quote + quote)
            let skip = try XCTUnwrap(MarkdownTyping.edit(.insert(quote), in: prefix + pair.replacement, selection: pair.selection))
            XCTAssertTrue(skip.movesCaretOnly)
            XCTAssertNil(atEnd(quote, in: prefix + "\\"))
        }
        XCTAssertEqual(atEnd("“", in: prefix)?.replacement, "\"\"")
        XCTAssertNil(atEnd("'", in: prefix + "can"))
    }

    func testCodeIndentAndFences() throws {
        let start = fence + "c\n    if (n) {"
        let edit = try XCTUnwrap(MarkdownTyping.edit(.insert("\n"), in: start + "}\n" + fence, selection: caret(start)))
        XCTAssertEqual(edit.replacement, "\n        \n    ")
        XCTAssertEqual(edit.selection, caret(start + "\n        "))
        XCTAssertEqual(atEnd("\n", in: fence + "\n\t{")?.replacement, "\n\t\t")
        XCTAssertEqual(atEnd("\n", in: "~~~\n  code")?.replacement, "\n  ")
        XCTAssertNil(atEnd("\n", in: fence + "sh\n* not markdown"))
        XCTAssertNil(atEnd("(", in: "text " + fence + "js\nrun"))
        XCTAssertNil(atEnd("(", in: fence + "js"))
        XCTAssertNil(atEnd("(", in: start + "\n" + fence + "\nprose"))
        XCTAssertNil(atEnd("(", in: "inline `code`"))
        XCTAssertNotNil(atEnd("(", in: fence + "python\r\n"))
    }

    func testMarkdownListContinuation() throws {
        for (line, expected) in [("* hello", "* "), ("  + item", "  + "), ("8. item", "9. "),
                                 ("09) item", "10) "), ("- [x] done", "- [ ] "), ("> * nested", "> * "),
                                 ("* [ ] pending", "* [ ] "), ("☑ done", "☐ ")] {
            let source = "Intro\n" + line
            let next = try XCTUnwrap(atEnd("\n", in: source))
            XCTAssertEqual(next.replacement, "\n" + expected)
            XCTAssertEqual(next.selection, caret(source + next.replacement))
        }
        for marker in ["* ", "1. ", "  - [ ] "] {
            let source = "Intro\n" + marker
            let exit = try XCTUnwrap(atEnd("\n", in: source))
            XCTAssertEqual((source as NSString).replacingCharacters(in: exit.range, with: exit.replacement), "Intro\n")
            XCTAssertEqual(exit.selection, caret("Intro\n"))
        }
        for prose in ["*bold*", "1.4 release", "line", "- - -", "* * *", "1234567890. overflow"] {
            XCTAssertNil(atEnd("\n", in: prose))
        }
    }

    func testNonTypingAndUnicode() throws {
        let source = fence + "\n🦋"
        for input in ["[]", "a", "(a)", "\n    ", " ", "🙂", "", "\n\n"] {
            XCTAssertFalse(MarkdownTyping.handlesInsertion(input))
            XCTAssertNil(atEnd(input, in: source))
        }
        for range in [NSRange(location: NSNotFound, length: 0), NSRange(location: 1, length: .max),
                      NSRange(location: -1, length: 0), NSRange(location: source.utf16.count - 1, length: 0)] {
            XCTAssertNil(MarkdownTyping.edit(.insert("["), in: source, selection: range))
        }
        XCTAssertEqual(atEnd("(", in: source)?.selection, caret(source + "("))
        XCTAssertNil(atEnd("(", in: "ordinary typing"))
        XCTAssertNil(atEnd("[", in: "math \\(x+y\\)"))
    }
}
