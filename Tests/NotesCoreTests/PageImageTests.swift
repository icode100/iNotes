#if !INOTES_STANDALONE_TESTS
import XCTest
#endif
import Foundation
@testable import NotesCore

final class PageImageTests: XCTestCase {
    private var png: Data {
        Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==")!
    }

    private func fixture() throws -> (NoteLibrary, UUID) {
        var library = NoteLibrary.sample()
        var sheet = library.nodes.first { $0.kind == .sheet }!
        sheet.pageContent = PageContent(text: "An annotated image — 日本語",
            strokes: [InkStroke(points: [InkPoint(x: 50, y: 60), InkPoint(x: 90, y: 80)])],
            textBoxes: [PageTextBox(x: 60, y: 70, text: "Caption")],
            equations: [NoteEquation(latex: "x^2")],
            images: [PageImage(x: 40, y: 50, width: 200, height: 100, imageData: png)])
        try library.update(sheet)
        return (library, sheet.id)
    }

    func testImageArchiveSaveDuplicateAndImportPreserveAnnotatedPage() throws {
        var (library, id) = try fixture()
        let original = try XCTUnwrap(library.node(id: id))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-images-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = LibraryRepository(url: directory.appendingPathComponent("Library.json"))
        try repository.save(library)
        let saved = try XCTUnwrap(repository.load())
        XCTAssertEqual(saved.formatVersion, 3)
        XCTAssertEqual(saved.node(id: id)?.pageContent, original.pageContent)
        XCTAssertEqual(try XCTUnwrap(saved.node(id: id)).createdAt.timeIntervalSince1970,
                       original.createdAt.timeIntervalSince1970, accuracy: 0.000_001)
        let duplicateID = try library.duplicate(id: id)
        XCTAssertNotEqual(duplicateID, id)
        XCTAssertEqual(library.node(id: duplicateID)?.pageContent, original.pageContent)
        var destination = NoteLibrary.sample()
        let previous = destination.nodes
        let roots = try destination.merge(saved)
        XCTAssertEqual(destination.formatVersion, 3)
        XCTAssertTrue(roots.allSatisfy { !saved.nodes.map(\.id).contains($0) })
        XCTAssertEqual(Array(destination.nodes.prefix(previous.count)), previous)
        XCTAssertEqual(destination.nodes.last?.pageContent, original.pageContent)
    }

    func testImageLockPersistsInCopiesTemplatesAndClipboardWithoutChangingPixels() throws {
        var (library, id) = try fixture()
        let legacy = try LibraryArchive.encode(library)
        XCTAssertFalse(String(decoding: legacy, as: UTF8.self).contains("\"isLocked\""))
        library = try LibraryArchive.decode(legacy)
        var page = try XCTUnwrap(library.node(id: id))
        let chapter = try XCTUnwrap(page.parentID)
        XCTAssertFalse(page.images[0].isLocked)
        page.images[0].tintHex = "#AB12C0"
        page.images[0].isLocked.toggle()
        let locked = page.images[0]
        try library.update(page)
        XCTAssertEqual(library.formatVersion, 8)
        let loaded = try LibraryArchive.decode(LibraryArchive.encode(library))
        XCTAssertEqual(loaded.node(id: id)?.images.first, locked)
        let copied = try library.duplicate(id: id)
        XCTAssertEqual(library.node(id: copied)?.images.first, locked)
        try library.trash(id: copied)
        library.emptyTrash()
        let saved = try library.savePageTemplate(from: id, name: "Background")
        page.images[0].isLocked.toggle()
        try library.update(page)
        XCTAssertEqual(page.images[0].imageData, png)
        XCTAssertEqual(page.images[0].tintHex, "#AB12C0")
        var downgraded = library
        downgraded.formatVersion = 7
        XCTAssertThrowsError(try LibraryArchive.encode(downgraded))
        let newPage = try library.create(kind: .sheet, parentID: chapter, usingTemplate: .saved(saved))
        XCTAssertEqual(library.node(id: newPage)?.images.first, locked)
        var imported = NoteLibrary()
        _ = try imported.merge(library)
        XCTAssertEqual(imported.formatVersion, 8)
        XCTAssertEqual(imported.savedPageTemplates.first?.content.images.first, locked)
        let payload = PageClipboardPayload(images: [locked])
        XCTAssertEqual(payload.writablePasteboardTypes, ["io.inotes.page-selection.v8"])
        XCTAssertEqual(try PageClipboardPayload.decodeValidated(JSONEncoder().encode(payload)).images.first, locked)
        XCTAssertEqual(PageClipboardPayload(images: page.images).writablePasteboardTypes, ["io.inotes.page-selection.v6"])
    }

    func testObjectColorsAndLabelSizesUseLosslessArchiveAndClipboardVersions() throws {
        let (base, id) = try fixture()
        let original = try XCTUnwrap(base.node(id: id))
        var plain = original
        plain.diagrams = [PageDiagram(kind: .rectangle, text: "Title")]
        let whiteRTF = PageContent.explicitWhiteRTFPrefix + Data(#"{\colortbl;\red255\green255\blue255;}\cf1 White}"#.utf8)
        for variant in 0..<6 {
            var node = plain
            switch variant {
            case 0: node.equations[0].colorHex = "#FFCC10"
            case 1: node.images[0].tintHex = "#993344"
            case 2: node.diagrams[0].labelFontSize = 36
            case 3: node.diagrams[0].labelColorHex = "#5588FF"
            case 4: node.body = "White"; node.richTextRTF = whiteRTF
            default: node.textBoxes[0].text = "White"; node.textBoxes[0].rtfData = whiteRTF
            }
            var library = base
            try library.update(node)
            XCTAssertEqual(library.formatVersion, 6)
            let data = try LibraryArchive.encode(library)
            let reopened = try LibraryArchive.decode(data)
            XCTAssertEqual(reopened.node(id: id)?.pageContent, node.pageContent)
            XCTAssertThrowsError(try LibraryArchive.encode(NoteLibrary(nodes: library.nodes, formatVersion: 5)))
            var incoming = NoteLibrary()
            _ = try incoming.merge(reopened)
            XCTAssertEqual(incoming.formatVersion, 6)
            XCTAssertEqual(incoming.nodes.last?.pageContent, node.pageContent)
            let selection = PageClipboardPayload(text: node.body, rtfData: node.richTextRTF, textBoxes: node.textBoxes,
                                                equations: node.equations, images: node.images, diagrams: node.diagrams)
            XCTAssertEqual(selection.writablePasteboardTypes, ["io.inotes.page-selection.v6"])
            XCTAssertEqual(try PageClipboardPayload.decodeValidated(JSONEncoder().encode(selection)), selection)
            try library.update(plain)
            XCTAssertEqual(library.formatVersion, 6)
            XCTAssertEqual(library.node(id: id)?.images.first?.imageData, png)
        }
    }

    func testInvalidObjectColorsAndLabelSizesRejectAtomically() throws {
        let (base, id) = try fixture()
        let original = try XCTUnwrap(base.node(id: id))
        var invalid: [NoteNode] = []
        for color in ["BAD", "#ABCDE", "#12345G", "#00FF00FF", "#1234６"] {
            var node = original
            node.images[0].tintHex = color
            invalid.append(node)
            node = original
            node.equations[0].colorHex = color
            invalid.append(node)
            node = original
            node.diagrams = [PageDiagram(kind: .ellipse)]
            node.diagrams[0].labelColorHex = color
            invalid.append(node)
        }
        for size in [0.0, 9.99, 72.01, .infinity, .nan] {
            var node = original
            node.diagrams = [PageDiagram(kind: .rectangle)]
            node.diagrams[0].labelFontSize = size
            invalid.append(node)
        }
        for node in invalid {
            var library = base
            XCTAssertThrowsError(try library.update(node))
            XCTAssertEqual(library, base)
            let clipboard = PageClipboardPayload(equations: node.equations, images: node.images, diagrams: node.diagrams)
            XCTAssertThrowsError(try clipboard.validatePageContent())
        }
    }

    func testLegacyArchivesSnapshotsAndClipboardDefaultImagesAndPromoteOnlyWhenNeeded() throws {
        for version in [1, 2] {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: LibraryArchive.encode(NoteLibrary.sample())) as? [String: Any])
            object["formatVersion"] = version
            var nodes = try XCTUnwrap(object["nodes"] as? [[String: Any]])
            for index in nodes.indices { nodes[index].removeValue(forKey: "images") }
            object["nodes"] = nodes
            var legacy = try LibraryArchive.decode(JSONSerialization.data(withJSONObject: object))
            XCTAssertEqual(legacy.formatVersion, version)
            XCTAssertTrue(legacy.nodes.allSatisfy { $0.images.isEmpty })
            var sheet = try XCTUnwrap(legacy.nodes.first { $0.kind == .sheet })
            let created = sheet.createdAt, number = sheet.sheetNumber
            sheet.textBoxes = [PageTextBox(text: "Positioned")]
            try legacy.update(sheet)
            XCTAssertEqual(legacy.formatVersion, 2)
            sheet = try XCTUnwrap(legacy.node(id: sheet.id))
            sheet.images = [PageImage(imageData: png)]
            try legacy.update(sheet)
            XCTAssertEqual(legacy.formatVersion, 3)
            XCTAssertEqual(legacy.node(id: sheet.id)?.createdAt, created)
            XCTAssertEqual(legacy.node(id: sheet.id)?.sheetNumber, number)
            sheet.images = []
            try legacy.update(sheet)
            XCTAssertEqual(legacy.formatVersion, 3)
        }
        let oldSnapshot = Data("{\"text\":\"Legacy\",\"strokes\":[],\"textBoxes\":[],\"equations\":[]}".utf8)
        XCTAssertEqual(try JSONDecoder().decode(PageContent.self, from: oldSnapshot).images, [])
        XCTAssertEqual(try PageClipboardPayload.decodeValidated(oldSnapshot).images, [])
    }

    func testImageGeometryAndIDsRejectAtomicallyAcrossArchiveAndClipboard() throws {
        let base = NoteLibrary.sample()
        let original = try XCTUnwrap(base.nodes.first { $0.kind == .sheet })
        let valid = PageImage(imageData: png)
        var invalidImages: [[PageImage]] = [[valid, valid]]
        for value in [-1.0, 100_001, .infinity, .nan] {
            var image = valid; image.x = value; invalidImages.append([image])
            image = valid; image.y = value; invalidImages.append([image])
        }
        for value in [0.0, -1, 10_001, .infinity, .nan] {
            var image = valid; image.width = value; invalidImages.append([image])
            image = valid; image.height = value; invalidImages.append([image])
        }
        invalidImages.append((0...PageImageLimits.maximumImagesPerPage).map { _ in PageImage(imageData: png) })
        for images in invalidImages {
            var library = base, invalid = original
            invalid.images = images
            XCTAssertThrowsError(try library.update(invalid))
            XCTAssertEqual(library, base)
            // Encoder rejects nonfinite geometry before archive decode; both paths
            // must refuse the candidate and never replace the valid library.
            let nodes = base.nodes.map { $0.id == invalid.id ? invalid : $0 }
            XCTAssertThrowsError(try LibraryArchive.encode(NoteLibrary(nodes: nodes, formatVersion: 3)))
            XCTAssertThrowsError(try PageClipboardPayload.decodeValidated(JSONEncoder().encode(PageClipboardPayload(images: images))))
        }
    }

    func testImageBytePixelAndContainerLimitsRejectBeforeRendering() throws {
        var invalidData = [Data(), Data("not a PNG".utf8), Data(png.dropLast()),
                           Data(repeating: 0, count: PageImageLimits.maximumBytes + 1)]
        for (width, height) in [(0, 1), (8_193, 1), (1, 8_193), (4_001, 4_000), (Int(UInt32.max), 1)] {
            invalidData.append(declaredPNG(width: width, height: height))
        }
        var extra = png; extra.append(0); invalidData.append(extra)
        var invalidChunk = png; invalidChunk.replaceSubrange(33..<37, with: [255, 255, 255, 255]); invalidData.append(invalidChunk)
        var animation = png; animation.replaceSubrange(37..<41, with: Array("acTL".utf8)); invalidData.append(animation)
        for data in invalidData {
            XCTAssertThrowsError(try PageImageLimits.pngDimensions(data))
            XCTAssertThrowsError(try PageClipboardPayload.decodeValidated(JSONEncoder().encode(PageClipboardPayload(images: [PageImage(imageData: data)]))))
        }
        let size = try PageImageLimits.pngDimensions(png)
        XCTAssertEqual(size.width, 1)
        XCTAssertEqual(size.height, 1)
        let large = declaredPNG(width: 4_000, height: 4_000)
        try PageImageLimits.validate((0..<4).map { _ in PageImage(imageData: large) })
        XCTAssertThrowsError(try PageImageLimits.validate((0..<5).map { _ in PageImage(imageData: large) }))
        try PageImageLimits.validate([PageImage(x: 100_000, y: 100_000, width: 1, height: 10_000, imageData: png)])
    }

    func testImagesRequireVersionThreeAndMixedClipboardRetainsBytes() throws {
        let (library, id) = try fixture()
        let content = try XCTUnwrap(library.node(id: id)).pageContent
        for version in [1, 2] {
            XCTAssertThrowsError(try LibraryArchive.encode(NoteLibrary(nodes: library.nodes, formatVersion: version)))
        }
        XCTAssertThrowsError(try LibraryArchive.encode(NoteLibrary(nodes: library.nodes, formatVersion: NoteLibrary.currentFormatVersion + 1)))
        XCTAssertEqual(try JSONDecoder().decode(PageContent.self, from: JSONEncoder().encode(content)), content)
        let payload = PageClipboardPayload(text: content.text, rtfData: content.rtfData, strokes: content.strokes,
            pencilKitData: content.pencilKitData, textBoxes: content.textBoxes, equations: content.equations, images: content.images)
        XCTAssertEqual(try PageClipboardPayload.decodeValidated(JSONEncoder().encode(payload)), payload)
        XCTAssertNotEqual(PageClipboardPayload.pasteboardType, PageClipboardPayload.legacyPasteboardType)
        var note = NoteNode(kind: .sheet, title: "Snapshot restore")
        note.pageContent = content
        XCTAssertEqual(note.images, content.images)
        XCTAssertEqual(note.pageContent, content)
    }

    func testLargeImagePageDuplicateAndImportBeyondLegacyLimit() throws {
        // Bounded ancillary bytes keep this fixture's decoded image at one pixel,
        // while exercising the real JSON/base64 archive budget rather than an estimate.
        var padded = png
        let length = 7 * 1_024 * 1_024
        var chunk = Data([UInt8((length >> 24) & 255), UInt8((length >> 16) & 255),
                          UInt8((length >> 8) & 255), UInt8(length & 255)])
        chunk.append(contentsOf: Array("tEXt".utf8))
        chunk.append(Data(repeating: 0, count: length + 4))
        padded.insert(contentsOf: chunk, at: padded.count - 12)
        var library = NoteLibrary.sample()
        var sheet = try XCTUnwrap(library.nodes.first { $0.kind == .sheet })
        sheet.images = (0..<4).map { _ in PageImage(imageData: padded) }
        try library.update(sheet)
        XCTAssertLessThan(try LibraryArchive.encode(library).count, LibraryArchive.maximumBytes)
        let page = PageClipboardPayload(images: sheet.images)
        try page.validatePageContent()
        XCTAssertThrowsError(try PageClipboardPayload.decodeValidated(JSONEncoder().encode(page)))
        let oversizedPage = PageClipboardPayload(images: (0..<8).map { _ in PageImage(imageData: padded) })
        try oversizedPage.validatePageContent()
        let source = library
        let copy = try library.duplicate(id: sheet.id)
        XCTAssertEqual(library.node(id: copy)?.images, sheet.images)
        let exported = try LibraryArchive.encode(library)
        XCTAssertTrue(exported.count > 64 * 1024 * 1024)
        XCTAssertEqual(try LibraryArchive.decode(exported).node(id: copy)?.images, sheet.images)
        XCTAssertEqual(try library.merge(source).count, 1)
        let previous = library
        var invalid = sheet
        invalid.images[0].imageData = Data("bad PNG".utf8)
        let invalidNodes = previous.nodes.map { $0.id == sheet.id ? invalid : $0 }
        XCTAssertThrowsError(try library.merge(NoteLibrary(nodes: invalidNodes, formatVersion: 3)))
        XCTAssertEqual(library, previous)
    }

    // A PNG container with synthetic IHDR dimensions. This tests portable bounds;
    // native decoder tests separately verify the compressed pixels themselves.
    private func declaredPNG(width: Int, height: Int) -> Data {
        var data = png
        for (offset, number) in [(16, width), (20, height)] {
            data.replaceSubrange(offset..<(offset + 4), with: [
                UInt8((number >> 24) & 255), UInt8((number >> 16) & 255),
                UInt8((number >> 8) & 255), UInt8(number & 255)
            ])
        }
        return data
    }
}
