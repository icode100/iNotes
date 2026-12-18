#if !INOTES_STANDALONE_TESTS
import XCTest
#endif
import Foundation
@testable import NotesCore

final class SavedPageTemplateTests: XCTestCase {
    func testMixedPageSnapshotSurvivesSourceDeletionAndCreatesIndependentCopies() throws {
        var library = NoteLibrary.sample()
        var source = try XCTUnwrap(library.nodes.first { $0.kind == .sheet })
        let chapter = try XCTUnwrap(source.parentID)
        let workbook = try XCTUnwrap(library.roots.first?.id)
        let topic = try library.create(kind: .topic, title: "Nested", parentID: chapter)
        let box = PageTextBox(text: "Caption", rtfData: Data("caption".utf8))
        let table = PageDiagram(kind: .table, rows: 1, columns: 2, cells: ["Action", "Owner"])
        let arrow = PageDiagram(kind: .connector,
            startAttachment: PageDiagramAttachment(targetDiagramID: table.id, side: .right),
            endAttachment: PageDiagramAttachment(targetDiagramID: box.id, side: .left, targetKind: .textBox))
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==")!
        source.pageContent = PageContent(text: "Agenda", rtfData: Data("rich text".utf8),
            strokes: [InkStroke(points: [InkPoint(x: 8, y: 12)])], pencilKitData: Data([0, 1, 2]),
            textBoxes: [box], equations: [NoteEquation(latex: "x^2")], images: [PageImage(imageData: png)],
            diagrams: [table, arrow])
        source.attachments = [NoteAttachment(filename: "notes.txt", data: Data("notes".utf8))]
        source.isFavorite = true
        source.paperStyle = .ruled
        source.pageTemplate = .leftMargin
        source.templateLinePattern = .dashed
        try library.update(source)

        let templateID = try library.savePageTemplate(from: source.id, name: "  Weekly meeting  ")
        XCTAssertEqual(library.savedPageTemplates.first?.name, "Weekly meeting")
        try library.setDefaultPageTemplate(templateID: templateID, for: workbook)
        try library.trash(id: source.id)
        try library.permanentlyDelete(id: source.id)
        library = try LibraryArchive.decode(LibraryArchive.encode(library))
        XCTAssertEqual(library.formatVersion, 7)
        XCTAssertEqual(library.defaultPageTemplateID(for: topic), templateID)

        let first = try library.create(kind: .sheet, parentID: topic, blankPaper: (.grid, .none, .solid))
        let second = try library.create(kind: .sheet, parentID: topic, usingTemplate: .saved(templateID))
        var page = try XCTUnwrap(library.node(id: first))
        XCTAssertNotEqual(page.id, source.id)
        XCTAssertNotEqual(page.id, second)
        XCTAssertEqual(page.sheetNumber, 1)
        XCTAssertEqual(library.node(id: second)?.sheetNumber, 2)
        XCTAssertTrue(page.title.isEmpty && page.tags.isEmpty && !page.isFavorite)
        XCTAssertEqual(page.pageContent, source.pageContent)
        XCTAssertEqual(page.attachments, source.attachments)
        XCTAssertEqual(page.paperStyle, .ruled)
        XCTAssertEqual(page.pageTemplate, .leftMargin)
        XCTAssertEqual(page.templateLinePattern, .dashed)
        page.diagrams[0].cells[0] = "Changed"
        page.attachments.removeAll()
        try library.update(page)
        XCTAssertEqual(library.savedPageTemplates.first?.content, source.pageContent)
        XCTAssertEqual(library.node(id: second)?.pageContent, source.pageContent)
        XCTAssertEqual(library.node(id: second)?.attachments, source.attachments)
        let blank = try library.create(kind: .sheet, parentID: topic, usingTemplate: .blank,
                                       blankPaper: (.grid, .centerDivider, .dotted))
        XCTAssertEqual(library.node(id: blank)?.pageContent, PageContent())
        XCTAssertEqual(library.node(id: blank)?.paperStyle, .grid)
        XCTAssertEqual(library.node(id: blank)?.pageTemplate, .centerDivider)
        XCTAssertEqual(library.node(id: blank)?.templateLinePattern, .dotted)
    }

    func testWorkbookDefaultsAreScopedAndImportsRemapCatalogReferences() throws {
        var library = NoteLibrary.sample()
        let workbook = try XCTUnwrap(library.roots.first?.id)
        let page = try XCTUnwrap(library.nodes.first { $0.kind == .sheet })
        let templateID = try library.savePageTemplate(from: page.id, name: "Notes")
        try library.setDefaultPageTemplate(templateID: templateID, for: workbook)
        let duplicate = try library.duplicate(id: workbook)
        XCTAssertEqual(library.defaultPageTemplateID(for: duplicate), templateID)
        let other = try library.create(kind: .workbook, title: "Another")
        let otherChapter = try library.create(kind: .chapter, title: "Chapter", parentID: other)
        let blank = try library.create(kind: .sheet, parentID: otherChapter)
        XCTAssertEqual(library.node(id: blank)?.body, "")

        var destination = library
        let roots = try destination.merge(library)
        let importedID = try XCTUnwrap(destination.defaultPageTemplateID(for: roots[0]))
        XCTAssertNotEqual(templateID, importedID)
        XCTAssertEqual(destination.savedPageTemplates.count, 2)
        XCTAssertEqual(destination.defaultPageTemplateID(for: roots[1]), importedID)
        XCTAssertNil(destination.defaultPageTemplateID(for: roots[2]))
        try destination.trash(id: roots[0])
        try destination.removePageTemplate(id: importedID)
        try destination.restore(id: roots[0])
        XCTAssertNil(destination.defaultPageTemplateID(for: roots[0]))
        XCTAssertNil(destination.defaultPageTemplateID(for: roots[1]))
        XCTAssertEqual(destination.defaultPageTemplateID(for: workbook), templateID)
        XCTAssertEqual(destination.node(id: page.id)?.body, page.body)
        try destination.removePageTemplate(id: templateID)
        XCTAssertTrue(destination.savedPageTemplates.isEmpty)
        XCTAssertEqual(try LibraryArchive.decode(LibraryArchive.encode(destination)).formatVersion, 7)
    }

    func testVersionValidationAndRejectedTemplateOperationsAreAtomic() throws {
        var library = NoteLibrary.sample()
        let original = library
        let page = try XCTUnwrap(library.nodes.first { $0.kind == .sheet })
        let parent = try XCTUnwrap(page.parentID)
        let workbook = try XCTUnwrap(library.roots.first?.id)
        let legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: LibraryArchive.encode(library)) as? [String: Any])
        XCTAssertNil(legacy["savedPageTemplates"])
        XCTAssertEqual(library.formatVersion, 2)
        for name in ["  ", String(repeating: "a", count: 257)] {
            XCTAssertThrowsError(try library.savePageTemplate(from: page.id, name: name))
        }
        XCTAssertThrowsError(try library.savePageTemplate(from: parent, name: "Folder"))
        XCTAssertThrowsError(try library.setDefaultPageTemplate(templateID: UUID(), for: workbook))
        XCTAssertThrowsError(try library.create(kind: .sheet, parentID: parent, usingTemplate: .saved(UUID())))
        XCTAssertEqual(library, original)
        let id = try library.savePageTemplate(from: page.id, name: "Page")
        let valid = library
        XCTAssertThrowsError(try library.setDefaultPageTemplate(templateID: id, for: parent))
        XCTAssertThrowsError(try library.create(kind: .topic, title: "Topic", parentID: parent, usingTemplate: .saved(id)))
        XCTAssertEqual(library, valid)

        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: LibraryArchive.encode(library)) as? [String: Any])
        var oldVersion = json
        oldVersion["formatVersion"] = 6
        XCTAssertThrowsError(try LibraryArchive.decode(JSONSerialization.data(withJSONObject: oldVersion)))
        var duplicateIDs = json
        let entries = try XCTUnwrap(json["savedPageTemplates"] as? [[String: Any]])
        duplicateIDs["savedPageTemplates"] = entries + entries
        XCTAssertThrowsError(try LibraryArchive.decode(JSONSerialization.data(withJSONObject: duplicateIDs)))
        var malformed = json
        var entry = entries[0]
        var content = try XCTUnwrap(entry["content"] as? [String: Any])
        content["strokes"] = [["id": UUID().uuidString, "points": [], "width": 2, "colorHex": "#111111"]]
        entry["content"] = content
        malformed["savedPageTemplates"] = [entry]
        XCTAssertThrowsError(try LibraryArchive.decode(JSONSerialization.data(withJSONObject: malformed)))
        var badReference = json
        var nodes = try XCTUnwrap(json["nodes"] as? [[String: Any]])
        nodes[0]["defaultPageTemplateID"] = UUID().uuidString
        badReference["nodes"] = nodes
        XCTAssertThrowsError(try LibraryArchive.decode(JSONSerialization.data(withJSONObject: badReference)))
    }

    func testTemplateCaptureAndInstantiationBeyondLegacyLimit() throws {
        var library = NoteLibrary.sample()
        var page = try XCTUnwrap(library.nodes.first { $0.kind == .sheet })
        let parent = try XCTUnwrap(page.parentID)
        page.attachments = [NoteAttachment(filename: "large.dat", data: Data(repeating: 48, count: 17 * 1024 * 1024))]
        try library.update(page)
        let id = try library.savePageTemplate(from: page.id, name: "Large")
        let second = try library.savePageTemplate(from: page.id, name: "Second copy")
        XCTAssertNotEqual(id, second)
        let copy = try library.create(kind: .sheet, parentID: parent, usingTemplate: .saved(id))
        XCTAssertEqual(library.node(id: copy)?.attachments, page.attachments)
        let original = library
        XCTAssertThrowsError(try library.create(kind: .sheet, parentID: parent, usingTemplate: .saved(UUID())))
        XCTAssertEqual(library, original)
    }
}
