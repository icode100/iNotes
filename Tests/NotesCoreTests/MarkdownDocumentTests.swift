#if !INOTES_STANDALONE_TESTS
import XCTest
#endif
import Foundation
@testable import NotesCore

final class MarkdownDocumentTests: XCTestCase {
    private func slices(_ kind: MarkdownDocument.Kind, in source: String) -> [String] {
        let text = source as NSString
        return MarkdownDocument(source).spans.filter { $0.kind == kind }.map { text.substring(with: $0.range) }
    }

    func testMarkdownUnicodeAndNestedEmphasis() {
        let source = """
        # 🥭 **bold *and italic*** ##
        __café__ _δ_ *--* ~~removed~~ ™
        snake_case_name \\*ordinary\\* x * y ***both***
        """
        XCTAssertEqual(slices(.heading(1), in: source), ["🥭 **bold *and italic***"])
        XCTAssertEqual(slices(.bold, in: source), ["bold *and italic*", "café", "*both*"])
        XCTAssertEqual(slices(.italic, in: source), ["and italic", "δ", "--", "both"])
        XCTAssertEqual(slices(.strike, in: source), ["removed"])
        XCTAssertEqual(slices(.heading(2), in: "second\r\n-----\r\n"), ["second"])
        XCTAssertEqual(slices(.heading(1), in: "first\n===="), ["first"])
    }

    func testMarkdownListQuoteRuleAndTables() {
        let source = """
        * first
          + nested
        > > - [X] completed
        3. [ ] pending
        4) later
        10. last
        * * *
        | A | **B** |
        |:--|---:|
        | 1 | 2 |
        """
        XCTAssertEqual(slices(.bullet, in: source), ["*", "+"])
        XCTAssertEqual(slices(.ordered, in: source), ["4)", "10."])
        XCTAssertEqual(slices(.task(true), in: source), ["- [X]"])
        XCTAssertEqual(slices(.task(false), in: source), ["3. [ ]"])
        XCTAssertEqual(slices(.quote, in: source), [">", ">"])
        XCTAssertEqual(slices(.rule, in: source), ["* * *"])
        XCTAssertEqual(slices(.table, in: source), ["| A | **B** |", "| 1 | 2 |"])
        XCTAssertTrue(slices(.marker, in: source).contains("|:--|---:|"))
    }

    func testMarkdownInlineLinksAndCode() {
        let source = #"""
        [**Read**](https://example.org/a_(b) "book") ![plot](photo.png) <mailto:me@example.org>
        `` `x` **plain** $2$ `` and `\(plain\)`
        """#
        XCTAssertEqual(slices(.link("https://example.org/a_(b)"), in: source), ["**Read**"])
        XCTAssertEqual(slices(.link("photo.png"), in: source), ["plot"])
        XCTAssertEqual(slices(.link("mailto:me@example.org"), in: source), ["mailto:me@example.org"])
        XCTAssertEqual(slices(.bold, in: source), ["Read"])
        XCTAssertEqual(slices(.inlineCode, in: source), [" `x` **plain** $2$ ", #"\(plain\)"#])
        XCTAssertFalse(MarkdownDocument(source).spans.contains { if case .math = $0.kind { return true }; return false })
    }

    func testMarkdownInlineAndMultilineEquations() {
        let source = #"""
        λ \( \frac{a}{b} \) and $y^2$.
        $$
        \sum_{i=1}^n i
        $$ then *italic*
        \[x_i = 2 * t\] and $a\$b$
        $5 and $10, \$100, \\(raw\\) and \[unfinished
        """#
        let math = MarkdownDocument(source).spans.compactMap { span -> String? in
            guard case .math(let latex, let display) = span.kind else { return nil }
            return (display ? "D " : "I ") + latex
        }
        XCTAssertEqual(math, [#"I \frac{a}{b}"#, "I y^2", #"D \sum_{i=1}^n i"#, "D x_i = 2 * t", #"I a\$b"#])
        XCTAssertEqual(slices(.math(#"\frac{a}{b}"#, display: false), in: source), [#"\( \frac{a}{b} \)"#])
        XCTAssertEqual(slices(.math(#"\sum_{i=1}^n i"#, display: true), in: source), ["$$\n\\sum_{i=1}^n i\n$$"])
        XCTAssertEqual(slices(.italic, in: source), ["italic"])
        let multiline = "$$x\n-\ny$$"
        XCTAssertEqual(slices(.math("x\n-\ny", display: true), in: multiline), [multiline])
        XCTAssertTrue(slices(.marker, in: multiline).isEmpty)
        for unfinished in [#"\(x+y"#, #"\[x+y"#, #"x+y\)"#, #"x+y\]"#, "$$x", "```py"] {
            XCTAssertTrue(MarkdownDocument(unfinished).spans.isEmpty)
        }
    }

    func testMarkdownFencePrecedenceAndCaret() {
        let source = "🥭\r\n````Swift title\r\n```\n# hi $x$ **not prose**\n````\n*yes*\n~~~python\n"
        let parsed = MarkdownDocument(source)
        let ns = source as NSString
        let first = ns.range(of: "```\n#").location
        let last = ns.range(of: "````\n*yes*").location
        XCTAssertEqual(parsed.fenceMarkers, [
            ns.range(of: "````"), NSRange(location: last, length: 4), ns.range(of: "~~~")
        ])
        XCTAssertTrue(MarkdownDocument("```python").fenceMarkers.isEmpty)
        XCTAssertTrue(MarkdownDocument("```bad`tag\ninline `x`").fenceMarkers.isEmpty)
        let indented = "  1. ~~~  cpp  \n  #include<iostream>\n  ~~~~~ \t"
        XCTAssertEqual(MarkdownDocument(indented).fenceMarkers, [
            (indented as NSString).range(of: "~~~"), (indented as NSString).range(of: "~~~~~")
        ])
        XCTAssertEqual(slices(.marker, in: indented), ["~~~  cpp  ", "  ~~~~~ \t"])
        XCTAssertEqual(slices(.codeBlock("swift"), in: source), ["```\n# hi $x$ **not prose**\n"])
        XCTAssertEqual(slices(.italic, in: source), ["yes"])
        XCTAssertTrue(slices(.bold, in: source).isEmpty)
        XCTAssertTrue(slices(.math("x", display: false), in: source).isEmpty)
        for offset in -1...(ns.length + 1) {
            let expected = (first...last).contains(offset) || offset == ns.length
            XCTAssertEqual(parsed.isInCodeBlock(at: offset), expected)
            XCTAssertEqual(MarkdownDocument.isInCodeBlock(source, at: offset), expected)
        }
        XCTAssertFalse(MarkdownDocument.isInCodeBlock("```python", at: 9))
        XCTAssertTrue(MarkdownDocument.isInCodeBlock("```python\n", at: 10))
        XCTAssertFalse(MarkdownDocument.isInCodeBlock(source, at: NSNotFound))
        let nested = "* ```python\n  # comment\n  x = '**literal**'\n  ```\n* next"
        XCTAssertEqual(slices(.bullet, in: nested), ["*", "*"])
        XCTAssertEqual(slices(.comment, in: nested), ["# comment"])
        XCTAssertEqual(slices(.string, in: nested), ["'**literal**'"])
        XCTAssertTrue(slices(.bold, in: nested).isEmpty)
        XCTAssertTrue(MarkdownDocument.isInCodeBlock(nested, at: (nested as NSString).range(of: "x =").location))
    }

    func testMarkdownSyntaxTokensPreserveStringsAndComments() {
        let source = #"""
        ```swift
        func double(_ n: Int) -> Int {
          let s = "look // 7 \"ok\"" // return 8
          /* let x =
             2 */ return n * 0x0F
        }
        ```
        ~~~python
        def f(x):
            return x // 2 + 1.2e-3 # def fake():
        ~~~
        """#
        XCTAssertEqual(slices(.keyword, in: source), ["func", "let", "return", "def", "return"])
        XCTAssertEqual(slices(.function, in: source), ["double", "f"])
        XCTAssertEqual(slices(.type, in: source), ["Int", "Int"])
        XCTAssertEqual(slices(.number, in: source), ["0x0F", "2", "1.2e-3"])
        XCTAssertEqual(slices(.string, in: source), [#""look // 7 \"ok\"""#])
        XCTAssertEqual(slices(.comment, in: source), ["// return 8", "/* let x =\n     2 */", "# def fake():"])
    }

    func testMarkdownCodeLanguages() {
        for (name, code, keyword) in [
            ("js", "const n = 0", "const"), ("ts", "interface Point {}", "interface"),
            ("c++", "namespace foo {}", "namespace"), ("go", "package main", "package"),
            ("rust", "fn main() {}", "fn"), ("java", "class MyClass {}", "class"),
            ("sql", "SELECT * FROM notes", "SELECT"), ("sh", "if true", "if"),
            ("ruby", "def test", "def"), ("json", "{\"flag\": true}", "true"),
            ("html", "<a href=\"url\">link</a>", "href"), ("css", ".x { color: blue }", "color")
        ] {
            let source = "```" + name + "\n" + code + "\n```"
            XCTAssertTrue(slices(.keyword, in: source).contains(keyword))
        }
        XCTAssertTrue(slices(.keyword, in: "```text\nlet example").isEmpty)
        XCTAssertEqual(slices(.keyword, in: "```\nlet example"), ["let"])
        let untagged = "```\n#include<iostream>\n# include \"math.h\"\n# ordinary comment\n```"
        XCTAssertEqual(slices(.keyword, in: untagged), ["include", "include"])
        XCTAssertEqual(slices(.comment, in: untagged), ["# ordinary comment"])
        XCTAssertEqual(slices(.comment, in: "```python\n#include<iostream>"), ["#include<iostream>"])
    }

    func testMarkdownLiteralFallbackAndBounds() {
        let equation = "$$" + String(repeating: "a", count: NoteEquation.maximumSourceLength + 1) + "$$"
        XCTAssertTrue(MarkdownDocument(equation).spans.isEmpty)
        let huge = "# " + String(repeating: "z", count: 2 * 1024 * 1024)
        XCTAssertTrue(MarkdownDocument(huge).spans.isEmpty)
        let malformed = String(repeating: #"[(\(x [test]( ` 🪶 "#, count: 1_000)
        let parsed = MarkdownDocument(malformed)
        for span in parsed.spans {
            XCTAssertTrue(span.range.length > 0 && NSMaxRange(span.range) <= malformed.utf16.count)
        }
        let pathological = "```\n" + String(repeating: "1 + ", count: 30_000)
        let overflow = MarkdownDocument(pathological)
        XCTAssertTrue(overflow.spans.isEmpty)
        XCTAssertTrue(overflow.fenceMarkers.isEmpty)
    }
}
