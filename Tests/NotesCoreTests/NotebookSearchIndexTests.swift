#if !INOTES_STANDALONE_TESTS
import XCTest
#endif
import Foundation
@testable import NotesCore

final class NotebookSearchIndexTests: XCTestCase {
    func testHierarchySearchUsesNamesAndExplicitPageTags() {
        let workbook = NoteNode(kind: .workbook, title: "Atlantic atlas", body: "Ignored body", tags: ["Ignored folder tag"])
        let chapter = NoteNode(parentID: workbook.id, kind: .chapter, title: "Pacific chapter")
        let topic = NoteNode(parentID: chapter.id, kind: .topic, title: "Mountain topic")
        let untagged = NoteNode(parentID: topic.id, kind: .sheet, title: "Ignored page title", body: "Ignored page text")
        let tagged = NoteNode(parentID: topic.id, kind: .sheet, title: "Another page", tags: ["Atlantic wildlife", "Pacific"])
        let index = NotebookSearchIndex(nodes: [workbook, chapter, topic, untagged, tagged])

        XCTAssertEqual(index.matchingIDs("atlan"), [workbook.id, tagged.id])
        XCTAssertEqual(index.matchingIDs("PACIFIC CHAP"), [chapter.id])
        XCTAssertEqual(index.matchingIDs("pacific atlan"), [tagged.id])
        XCTAssertEqual(index.matchingIDs("moun"), [topic.id])
        XCTAssertTrue(index.matchingIDs("ignored").isEmpty)
        XCTAssertTrue(index.matchingIDs("another").isEmpty)
        XCTAssertTrue(index.matchingIDs("  \n  ").isEmpty)
    }

    func testBloomCandidatesStillRequireEachCompleteSubstring() {
        // Each query trigram is present on this page, so the Bloom filter admits
        // it. The full substring crosses two independent tags and must fail.
        let falseHit = NoteNode(kind: .sheet, title: "", tags: ["abc", "bcd"])
        let hit = NoteNode(kind: .sheet, title: "", tags: ["zabcd", "ending"])
        let index = NotebookSearchIndex(nodes: [falseHit, hit])

        XCTAssertEqual(index.matchingIDs("abcd"), [hit.id])
        XCTAssertEqual(index.matchingIDs("abcd end"), [hit.id])
        XCTAssertTrue(index.matchingIDs("abcd missing").isEmpty)
        XCTAssertTrue(index.matchingIDs("abcd", within: [falseHit.id]).isEmpty)
        XCTAssertTrue(index.matchingIDs("abcd", within: []).isEmpty)
        XCTAssertEqual(index.matchingIDs("abcd", within: [falseHit.id, hit.id, UUID()]), [hit.id])
    }

    func testShortUnicodeAndLargeTagsKeepExactMatches() {
        let french = NoteNode(kind: .chapter, title: "Résumé Café")
        let unaccented = NoteNode(kind: .chapter, title: "Resume Cafe")
        let mixed = NoteNode(kind: .sheet, title: "", tags: ["日本語", "👩‍🔬 lab", "xy"])
        let long = NoteNode(kind: .sheet, title: "", tags: [String(repeating: "0123", count: 1100) + "sentinel"])
        let index = NotebookSearchIndex(nodes: [french, unaccented, mixed, long])

        XCTAssertEqual(index.matchingIDs("ReSuMe cafÉ"), [french.id, unaccented.id])
        XCTAssertEqual(index.matchingIDs("re\u{0301}s"), [french.id, unaccented.id])
        XCTAssertEqual(index.matchingIDs("日 語"), [mixed.id])
        XCTAssertEqual(index.matchingIDs("👩‍🔬 xy"), [mixed.id])
        XCTAssertEqual(index.matchingIDs("XY"), [mixed.id])
        XCTAssertEqual(index.matchingIDs("sentinel"), [long.id])
    }

    func testUpdatesReplaceSearchKeysAndDropUntaggedPages() {
        var workbook = NoteNode(kind: .workbook, title: "Before")
        var page = NoteNode(parentID: workbook.id, kind: .sheet, title: "Search-less title", tags: ["original"])
        var index = NotebookSearchIndex(nodes: [workbook, page])
        workbook.title = "After"
        page.tags = ["replacement"]
        index.update(workbook)
        index.update(page)
        XCTAssertTrue(index.matchingIDs("before").isEmpty)
        XCTAssertTrue(index.matchingIDs("original").isEmpty)
        XCTAssertEqual(index.matchingIDs("after"), [workbook.id])
        XCTAssertEqual(index.matchingIDs("replace"), [page.id])
        page.tags = []
        index.update(page)
        index.remove(workbook.id)
        XCTAssertTrue(index.matchingIDs("replace").isEmpty)
        XCTAssertTrue(index.matchingIDs("after").isEmpty)
    }
}
