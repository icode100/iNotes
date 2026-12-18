#if !INOTES_STANDALONE_TESTS
import XCTest
#endif
import Foundation
@testable import NotesCore

final class VersionStoreTests: XCTestCase {
    private struct Interrupted: Error {}
    private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==")!

    private func withDestination(_ run: (URL, UUID) throws -> Void) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-versions-\(UUID())")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: url) }
        try run(url, UUID())
    }

    private func fixture(lockedImage: Bool = true) throws -> (NoteLibrary, UUID) {
        var library = NoteLibrary()
        let book = try library.create(kind: .workbook, title: "Studio")
        let chapter = try library.create(kind: .chapter, title: "Patterns", parentID: book)
        let topic = try library.create(kind: .topic, title: "Drawings", parentID: chapter)
        let id = try library.create(kind: .sheet, title: "Draft", parentID: topic)
        let trash = try library.create(kind: .sheet, title: "Discarded", parentID: topic)
        try library.trash(id: trash)
        var page = try XCTUnwrap(library.node(id: id))
        page.body = "Notes — café"
        page.richTextRTF = Data(#"{\rtf1 Notes}"#.utf8)
        page.pencilKitData = Data([1, 5, 9])
        page.strokes = (0..<65).map { InkStroke(points: [InkPoint(x: 20 + Double($0), y: 40, pressure: 0.5)]) }
        page.attachments = [NoteAttachment(filename: "reference.bin", data: Data(repeating: 42, count: 65_536))]
        page.images = [PageImage(imageData: png, tintHex: "#2468AC", isLocked: lockedImage)]
        page.diagrams = [PageDiagram(kind: .rectangle, text: "Caption")]
        page.equations = [NoteEquation(latex: "x^2")]
        page.textBoxes = [PageTextBox(text: "Box")]
        page.paperStyle = .ruled
        try library.update(page)
        let template = try library.savePageTemplate(from: id, name: "Studio paper")
        try library.setDefaultPageTemplate(templateID: template, for: book)
        return (library, id)
    }

    func testSnapshotRoundTripAndObjectReuse() throws {
        try withDestination { destination, owner in
            let writer = VersionStore(destination: destination, ownerID: owner)
            var (library, pageID) = try fixture()
            var expected: [String: Data] = [:]
            for step in 0...3 {
                if step == 1 { try library.rename(id: pageID, title: "Renamed") }
                if step == 2 {
                    var page = try XCTUnwrap(library.node(id: pageID))
                    page.strokes.append(InkStroke(points: [InkPoint(x: 42, y: 42)]))
                    try library.update(page)
                }
                if step == 3 {
                    var page = try XCTUnwrap(library.node(id: pageID))
                    page.images[0].imageData = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a/9sAAAAASUVORK5CYII=")!
                    try library.update(page)
                }
                let bytes = try LibraryArchive.encode(library)
                let saved = try writer.save(archive: bytes)
                XCTAssertTrue(saved.didPublish)
                if step > 0 { XCTAssertEqual(saved.objectsWritten, step == 1 ? 1 : 2) }
                expected[saved.revisionID] = bytes
                let duplicate = try writer.save(archive: bytes)
                XCTAssertFalse(duplicate.didPublish)
                XCTAssertEqual(duplicate.revisionID, saved.revisionID)
                XCTAssertEqual(duplicate.objectsWritten, 0)
                XCTAssertEqual(duplicate.usage, saved.usage)
            }
            let reader = VersionStore(destination: destination, ownerID: owner)
            XCTAssertEqual(try reader.revisions().count, 4)
            for revision in try reader.revisions() {
                XCTAssertTrue(revision.isAvailable)
                let library = try reader.restore(revision.id)
                let archive = try XCTUnwrap(expected[revision.id])
                XCTAssertEqual(library, try LibraryArchive.decode(archive))
                XCTAssertEqual(try LibraryArchive.encode(library), archive)
            }
        }
    }

    func testRevertedEditDoesNotPublishTimestampOnlyRevision() throws {
        try withDestination { destination, owner in
            let writer = VersionStore(destination: destination, ownerID: owner)
            var (library, pageID) = try fixture()
            let original = try LibraryArchive.encode(library)
            let first = try writer.save(archive: original)

            var page = try XCTUnwrap(library.node(id: pageID))
            let originalBody = page.body
            page.body = "Temporary edit"
            try library.update(page)
            page.body = originalBody
            try library.update(page)
            let later = library.modifiedAt.addingTimeInterval(60)
            var nodes = library.nodes
            let workbook = try XCTUnwrap(nodes.firstIndex { $0.kind == .workbook })
            let editedPage = try XCTUnwrap(nodes.firstIndex { $0.id == pageID })
            nodes[workbook].updatedAt = later
            nodes[editedPage].updatedAt = later
            func archive(_ nodes: [NoteNode]) throws -> Data {
                try LibraryArchive.encode(NoteLibrary(versionStoreNodes: nodes, templates: library.savedPageTemplates,
                                                       modifiedAt: later, formatVersion: library.formatVersion))
            }
            let reverted = try archive(nodes)
            XCTAssertNotEqual(reverted, original)
            let duplicate = try writer.save(archive: reverted)
            XCTAssertFalse(duplicate.didPublish)
            XCTAssertEqual(duplicate.revisionID, first.revisionID)
            XCTAssertEqual(duplicate.objectsWritten, 0)
            XCTAssertEqual(duplicate.usage, first.usage)

            // The Unicode scalars differ even though Swift considers the two strings equal.
            nodes[editedPage].body = "Notes — cafe\u{0301}"
            XCTAssertEqual(nodes[editedPage].body, originalBody)
            XCTAssertNotEqual(Data(nodes[editedPage].body.utf8), Data(originalBody.utf8))
            let changed = try archive(nodes)
            let second = try writer.save(archive: changed)
            XCTAssertTrue(second.didPublish)
            XCTAssertEqual(try writer.revisions().map(\.id), [second.revisionID, first.revisionID])
            XCTAssertEqual(try LibraryArchive.encode(writer.restore(first.revisionID)), original)
            XCTAssertEqual(try LibraryArchive.encode(writer.restore(second.revisionID)), changed)
        }
    }

    func testInterruptedPublishAndMissingOrCorruptNewObject() throws {
        try withDestination { destination, owner in
            let writer = VersionStore(destination: destination, ownerID: owner)
            var (library, pageID) = try fixture()
            let original = try LibraryArchive.encode(library)
            let first = try writer.save(archive: original)
            var page = try XCTUnwrap(library.node(id: pageID))
            let separate = Data(repeating: 92, count: 32_768)
            page.attachments.append(NoteAttachment(filename: "new.bin", data: separate))
            try library.update(page)
            let changed = try LibraryArchive.encode(library)
            XCTAssertThrowsError(try writer.save(archive: changed, at: Date(), beforePublication: { throw Interrupted() })) {
                XCTAssertTrue($0 is Interrupted)
            }
            let reopened = VersionStore(destination: destination, ownerID: owner)
            XCTAssertEqual(try reopened.revisions().map(\.id), [first.revisionID])
            let second = try reopened.save(archive: changed)
            XCTAssertEqual(second.objectsWritten, 0)
            let object = reopened.directoryURL.appendingPathComponent("Objects/\(VersionStoreHash.digest(separate))")
            XCTAssertEqual(try Data(contentsOf: object), separate)
            try FileManager.default.removeItem(at: object)
            XCTAssertEqual(try reopened.revisions().map(\.isAvailable), [false, true])
            XCTAssertThrowsError(try reopened.restore(second.revisionID))
            XCTAssertEqual(try reopened.restore(first.revisionID), try LibraryArchive.decode(original))
            let repaired = try reopened.save(archive: changed)
            XCTAssertFalse(repaired.didPublish)
            XCTAssertEqual(repaired.objectsWritten, 1)
            XCTAssertTrue(try reopened.revisions().allSatisfy(\.isAvailable))
            try Data(repeating: 93, count: separate.count).write(to: object)
            XCTAssertEqual(try reopened.revisions().map(\.isAvailable), [false, true])
            XCTAssertThrowsError(try reopened.restore(second.revisionID))
            XCTAssertEqual(try reopened.restore(first.revisionID), try LibraryArchive.decode(original))
        }
    }

    func testRetentionCountsSharedObjectsAndKeepsTwoOverTarget() throws {
        try withDestination { destination, owner in
            let policy = BackupRetentionPolicy(recentCount: 2, dailyDays: 0, monthlyMonths: 0, maximumBytes: 100)
            let writer = VersionStore(destination: destination, ownerID: owner, policy: policy)
            var (library, pageID) = try fixture()
            var ids: [String] = []
            let objects = writer.directoryURL.appendingPathComponent("Objects")
            var common = Set<String>()
            for step in 0..<6 {
                try library.rename(id: pageID, title: "Edit \(step)")
                let save = try writer.save(archive: LibraryArchive.encode(library))
                ids.append(save.revisionID)
                let usage = try XCTUnwrap(save.usage)
                XCTAssertTrue(usage.bytes > policy.maximumBytes)
                XCTAssertNotNil(save.cleanupWarning)
                let names = Set(try FileManager.default.contentsOfDirectory(atPath: objects.path))
                if step == 0 { common = names }
                if step >= 2 {
                    XCTAssertEqual(common.subtracting(names).count, 1)
                    XCTAssertEqual(usage.fileCount, common.count + 3)
                    XCTAssertEqual(save.beforeCleanup?.fileCount, usage.fileCount + 2)
                }
            }
            XCTAssertEqual(try writer.revisions().map(\.id), Array(ids.suffix(2).reversed()))
            XCTAssertThrowsError(try writer.restore(ids[0]))
        }
    }

    func testCalendarRepresentativesUnderSharedQuota() throws {
        try withDestination { destination, owner in
            let policy = BackupRetentionPolicy(recentCount: 2, dailyDays: 10, monthlyMonths: 12)
            let writer = VersionStore(destination: destination, ownerID: owner, policy: policy)
            let dates = ISO8601DateFormatter()
            var (library, pageID) = try fixture()
            var ids: [String] = []
            let times = ["2026-11-30T12:00:00Z", "2026-11-30T23:59:59Z",
                         "2026-12-01T08:00:00Z", "2026-12-01T23:59:59Z", "2026-12-02T00:00:00Z",
                         "2026-12-02T01:00:00Z", "2026-12-02T02:00:00Z"]
            for (step, time) in times.enumerated() {
                try library.rename(id: pageID, title: "Edit \(step)")
                let save = try writer.save(archive: LibraryArchive.encode(library), at: XCTUnwrap(dates.date(from: time)))
                ids.append(save.revisionID)
            }
            XCTAssertEqual(try writer.revisions().map(\.id), [ids[6], ids[5], ids[3], ids[1]])
            let secondOwner = VersionStore(destination: destination, ownerID: UUID())
            let other = try secondOwner.save(archive: LibraryArchive.encode(library))
            XCTAssertNotEqual(other.revisionID, ids[6])
            XCTAssertEqual(try writer.revisions().count, 4)
        }
    }

    func testWorkbookHistoryKeepsIndependentRevisionsAndRecoveryCopies() throws {
        try withDestination { destination, owner in
            var (library, pageID) = try fixture(lockedImage: false)
            let first = try XCTUnwrap(library.roots.first?.id)
            let second = try library.create(kind: .workbook, title: "Independent")
            let chapter = try library.create(kind: .chapter, title: "Other chapter", parentID: second)
            let otherPage = try library.create(kind: .sheet, title: "Other page", parentID: chapter)
            let history = WorkbookHistory(destination: destination, ownerID: owner)
            XCTAssertTrue(try history.revisions(for: first).isEmpty)
            let initial = try history.record(LibraryArchive.encode(library))
            XCTAssertEqual(initial.publishedCount, 2)
            let otherRevision = try XCTUnwrap(history.revisions(for: second).first)
            let firstRevision = try XCTUnwrap(history.revisions(for: first).first)
            XCTAssertEqual(library.formatVersion, 7)
            var page = try XCTUnwrap(library.node(id: pageID))
            page.title = "Changed page"
            page.images[0].isLocked = true
            try library.update(page)
            let updated = try history.record(LibraryArchive.encode(library))
            XCTAssertEqual(updated.publishedCount, 1)
            XCTAssertEqual(try history.revisions(for: second), [otherRevision])
            let current = try XCTUnwrap(history.revisions(for: first).first)
            XCTAssertEqual(try history.restore(current.id, of: first).formatVersion, 8)
            let old = try history.restore(firstRevision.id, of: first)
            XCTAssertEqual(old.roots.map(\.id), [first])
            XCTAssertNil(old.node(id: otherPage))
            XCTAssertEqual(old.savedPageTemplates.count, 1)
            XCTAssertThrowsError(try history.restore(firstRevision.id, of: second))
            let before = library
            let priorPage = try XCTUnwrap(old.node(id: pageID))
            let parent = try XCTUnwrap(priorPage.parentID)
            let fork = try library.copyHistoricalPage(priorPage, into: parent, minimumFormat: old.formatVersion)
            XCTAssertNotEqual(fork, pageID)
            XCTAssertEqual(library.node(id: fork)?.pageContent, priorPage.pageContent)
            XCTAssertEqual(library.node(id: fork)?.attachments, priorPage.attachments)
            XCTAssertEqual(library.node(id: pageID), before.node(id: pageID))
            let copies = try library.merge(old)
            XCTAssertEqual(copies.count, 1)
            XCTAssertNotEqual(copies[0], first)
            XCTAssertEqual(library.node(id: otherPage), before.node(id: otherPage))
        }
    }

    func testOutOfOrderObjectsSurviveCollection() throws {
        try withDestination { destination, owner in
            let writer = VersionStore(destination: destination, ownerID: owner,
                                      policy: .init(recentCount: 2, dailyDays: 0, monthlyMonths: 0))
            var (library, pageID) = try fixture()
            _ = try writer.save(archive: LibraryArchive.encode(library))
            let incoming = Data(repeating: 17, count: 4_096)
            let object = writer.directoryURL.appendingPathComponent("Objects/\(VersionStoreHash.digest(incoming))")
            try incoming.write(to: object)
            for name in ["Second revision", "Third revision"] {
                try library.rename(id: pageID, title: name)
                _ = try writer.save(archive: LibraryArchive.encode(library))
            }
            XCTAssertEqual(try Data(contentsOf: object), incoming)
            var page = try XCTUnwrap(library.node(id: pageID))
            page.attachments.append(NoteAttachment(filename: "arrived-early.bin", data: incoming))
            try library.update(page)
            let ready = try writer.save(archive: LibraryArchive.encode(library))
            XCTAssertEqual(ready.objectsWritten, 1)
            XCTAssertEqual(try writer.restore(ready.revisionID).node(id: pageID)?.attachments.last?.data, incoming)
        }
    }

    func testWorkbookCatalogRetainsDeletedWorkbookAndSharesDestinationQuota() throws {
        try withDestination { destination, owner in
            var library = NoteLibrary()
            let first = try library.create(kind: .workbook, title: "First workbook")
            let second = try library.create(kind: .workbook, title: "Second workbook")
            let policy = BackupRetentionPolicy(recentCount: 20, dailyDays: 0, monthlyMonths: 0, maximumBytes: 32_768)
            let history = WorkbookHistory(destination: destination, ownerID: owner, policy: policy)
            var batch: WorkbookHistory.Batch?
            for revision in 1...4 {
                for (index, workbook) in [first, second].enumerated() {
                    var root = try XCTUnwrap(library.node(id: workbook))
                    root.attachments = [NoteAttachment(filename: "fixture.bin",
                        data: Data(repeating: UInt8(revision + 10 * index), count: 10_000))]
                    try library.update(root)
                }
                batch = try history.record(LibraryArchive.encode(library))
            }
            XCTAssertEqual(try history.revisions(for: first).count, 2)
            XCTAssertEqual(try history.revisions(for: second).count, 2)
            XCTAssertNotNil(batch?.cleanupWarning)
            let expected = try history.usage(for: first).bytes + history.usage(for: second).bytes
            XCTAssertEqual(batch?.managedBytes, expected)
            XCTAssertTrue(expected > policy.maximumBytes)

            try library.trash(id: first)
            try library.permanentlyDelete(id: first)
            XCTAssertNil(library.node(id: first))
            let archived = try XCTUnwrap(history.savedWorkbooks().first { $0.id == first })
            XCTAssertEqual(archived.title, "First workbook")
            let revision = try XCTUnwrap(history.revisions(for: archived.id).first)
            XCTAssertEqual(try history.restore(revision.id, of: archived.id).roots.first?.id, first)
        }
    }

    func testInvalidRecordBlocksCollectionButOlderRestoreWorks() throws {
        try withDestination { destination, owner in
            let writer = VersionStore(destination: destination, ownerID: owner)
            var (library, pageID) = try fixture()
            let original = try LibraryArchive.encode(library)
            let first = try writer.save(archive: original)
            try library.rename(id: pageID, title: "Changed")
            let changed = try LibraryArchive.encode(library)
            let second = try writer.save(archive: changed)
            let revision = writer.directoryURL.appendingPathComponent("Revisions/\(second.revisionID)")
            try Data("broken".utf8).write(to: revision)
            XCTAssertEqual(try writer.revisions().map(\.isAvailable), [true, false])
            XCTAssertThrowsError(try writer.save(archive: changed))
            XCTAssertEqual(try writer.restore(first.revisionID), try LibraryArchive.decode(original))
        }
    }

    func testLargeWorkbookHistoryRestoresBeyondLegacyArchiveLimit() throws {
        try withDestination { destination, owner in
            var (library, pageID) = try fixture()
            let book = try XCTUnwrap(library.roots.first?.id)
            let history = WorkbookHistory(destination: destination, ownerID: owner)
            let original = try LibraryArchive.encode(library)
            XCTAssertEqual(try history.record(original).publishedCount, 1)
            let baseline = try XCTUnwrap(history.revisions(for: book).first)
            var page = try XCTUnwrap(library.node(id: pageID))
            // The same large attachment can occur repeatedly in a workbook.
            // Its 136 MiB expanded payload also crosses the old restore guard.
            let data = Data(repeating: 37, count: 8 * 1024 * 1024)
            page.attachments = (0..<17).map { NoteAttachment(filename: "copy-\($0).bin", data: data) }
            try library.update(page)
            let batch = try history.record(library: library)
            XCTAssertEqual(batch.publishedCount, 1)
            XCTAssertTrue(batch.managedBytes < 9 * 1024 * 1024)
            XCTAssertEqual(try history.record(library: library, workbooks: [book]).publishedCount, 0)
            let reader = WorkbookHistory(destination: destination, ownerID: owner)
            let versions = try reader.revisions(for: book)
            XCTAssertEqual(versions.count, 2)
            let latest = try XCTUnwrap(versions.first)
            XCTAssertTrue(latest.isAvailable)
            let restored = try reader.restore(latest.id, of: book)
            XCTAssertEqual(restored, library.workbookSnapshots().first?.library)
            XCTAssertEqual(try reader.restore(baseline.id, of: book).node(id: pageID)?.attachments.count, 1)
        }
    }

    func testHistoryRejectsOversizedObjectBeforePublication() throws {
        try withDestination { destination, owner in
            let writer = VersionStore(destination: destination, ownerID: owner)
            var (library, pageID) = try fixture()
            let original = try LibraryArchive.encode(library)
            let saved = try writer.save(archive: original)
            let baseline = try writer.usage()
            var page = try XCTUnwrap(library.node(id: pageID))
            let large = Data(repeating: 8, count: 65_537)
            page.attachments.append(NoteAttachment(filename: "first.bin", data: Data(repeating: 3, count: 65_000)))
            page.attachments.append(NoteAttachment(filename: "oversized.bin", data: large))
            try library.update(page)
            XCTAssertThrowsError(try writer.save(validated: library, at: Date(), maximumObjectBytes: 65_536))
            let path = writer.directoryURL.appendingPathComponent("Objects/\(VersionStoreHash.digest(large))")
            XCTAssertFalse(FileManager.default.fileExists(atPath: path.path))
            XCTAssertEqual(try writer.usage().bytes, baseline.bytes)
            XCTAssertEqual(try writer.usage().fileCount, baseline.fileCount)
            XCTAssertEqual(try writer.revisions().map(\.id), [saved.revisionID])
            XCTAssertEqual(try writer.restore(saved.revisionID), try LibraryArchive.decode(original))
        }
    }

    func testPreUpgradeRevisionsSurviveAutomaticHistoryPruning() throws {
        try withDestination { destination, owner in
            let policy = BackupRetentionPolicy(recentCount: 2, dailyDays: 0, monthlyMonths: 0, maximumBytes: 1)
            let history = WorkbookHistory(destination: destination, ownerID: owner, policy: policy)
            var (library, pageID) = try fixture()
            let book = try XCTUnwrap(library.roots.first?.id)
            let saved = try LibraryArchive.encode(library)
            _ = try history.record(saved)
            // Migration reads the same durable JSON bytes as the old writer,
            // including dates expressed in milliseconds since 1970.
            library = try LibraryArchive.decode(saved)
            // Simulate an original v2 revision with its original schema.
            let directory = history.directory.appendingPathComponent("VersionStore-\(book)/Revisions")
            let initial = try XCTUnwrap(history.revisions(for: book).first)
            let file = directory.appendingPathComponent(initial.id)
            var record = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            XCTAssertEqual(record["schema"] as? Int, 2)
            record["schema"] = 1
            let oldBytes = try JSONSerialization.data(withJSONObject: record, options: [.sortedKeys])
            let legacyID = VersionStoreHash.digest(oldBytes)
            let legacyURL = directory.appendingPathComponent(legacyID)
            try oldBytes.write(to: legacyURL)
            try FileManager.default.removeItem(at: file)
            XCTAssertEqual(try history.record(library: library).publishedCount, 0)
            for step in 1...4 {
                try library.rename(id: pageID, title: "Edit \(step)")
                let batch = try history.record(library: library)
                XCTAssertNotNil(batch.cleanupWarning)
            }
            let reader = WorkbookHistory(destination: destination, ownerID: owner, policy: policy)
            let revisions = try reader.revisions(for: book)
            XCTAssertEqual(revisions.count, 3)
            XCTAssertEqual(try revisions.map { try reader.restore($0.id, of: book).node(id: pageID)?.title },
                           ["Edit 4", "Edit 3", "Draft"])
            XCTAssertEqual(try Data(contentsOf: legacyURL), oldBytes)
        }
    }

    func testHistoryMetadataPressureReservesSpaceForLaterCheckpoints() throws {
        try withDestination { destination, owner in
            let store = VersionStore(destination: destination, ownerID: owner)
            var (library, pageID) = try fixture()
            for step in 1...6 {
                try library.rename(id: pageID, title: "Edit \(step)")
                _ = try store.save(validated: library, at: Date(), metadataBudget: 1)
            }
            let revisions = try store.revisions()
            XCTAssertEqual(try revisions.map { try store.restore($0.id).node(id: pageID)?.title }, ["Edit 6", "Edit 5"])
        }
    }
}
