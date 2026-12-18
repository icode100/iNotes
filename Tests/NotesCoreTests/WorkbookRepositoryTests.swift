#if !INOTES_STANDALONE_TESTS
import XCTest
#endif
import Foundation
@testable import NotesCore

final class WorkbookRepositoryTests: XCTestCase {
    private let files = FileManager.default
    private struct Interrupted: Error {}

    private func withLibrary(_ test: (URL, WorkbookRepository) throws -> Void) throws {
        let folder = files.temporaryDirectory.appendingPathComponent("iNotes-live-\(UUID())")
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Library.json")
        try test(url, WorkbookRepository(url: url))
    }

    private func objects(_ url: URL, _ id: UUID) -> URL {
        url.deletingLastPathComponent().appendingPathComponent("Library.workbooks/\(id.uuidString)")
    }

    private func inventory(_ directory: URL) throws -> [String: BackupFileState] {
        let root = try VersionStoreDirectory(destination: directory)
        let names = try root.names(limit: 1_000)
        return try Dictionary(uniqueKeysWithValues: names.map { ($0, try XCTUnwrap(root.info($0)?.state)) })
    }

    func testMigrationAndIndependentWrites() throws {
        try withLibrary { url, live in
            var original = NoteLibrary.sample()
            let source = LibraryRepository(url: url)
            try source.save(original)
            let first = try XCTUnwrap(original.roots.first?.id)
            let second = try original.create(kind: .workbook, title: "Other")
            let pageID = try XCTUnwrap(original.nodes.first { $0.kind == .sheet }?.id)
            let chapter = try XCTUnwrap(original.node(id: pageID)?.parentID)
            let trash = try original.create(kind: .sheet, title: "Removed", parentID: chapter)
            try original.trash(id: trash)
            var page = try XCTUnwrap(original.node(id: pageID))
            let png = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg=="))
            page.images = [PageImage(imageData: png, isLocked: true)]
            page.strokes = (0..<65).map { InkStroke(points: [InkPoint(x: Double($0), y: 20)]) }
            page.pencilKitData = Data([1, 2, 3])
            page.attachments = [NoteAttachment(filename: "a", data: Data([4, 5, 6]))]
            try original.update(page)
            let template = try original.savePageTemplate(from: pageID, name: "Referenced")
            _ = try original.savePageTemplate(from: pageID, name: "Unreferenced")
            try original.setDefaultPageTemplate(templateID: template, for: first)
            try source.save(original)
            let primary = try LibraryArchive.read(from: url)
            let previous = try LibraryArchive.read(from: source.backupURL)
            var migrated = try XCTUnwrap(live.load())
            XCTAssertEqual(migrated, try LibraryArchive.decode(primary))
            XCTAssertEqual(try WorkbookRepository(url: url).load(), migrated)
            let firstFiles = try inventory(objects(url, first))
            XCTAssertNotNil(firstFiles[VersionStoreHash.digest(png)])
            let templates = url.deletingLastPathComponent().appendingPathComponent("Library.workbooks/Templates")
            let templateFiles = try inventory(templates)
            let oldIndex = try Data(contentsOf: live.indexURL)
            let indexState = try inventory(url.deletingLastPathComponent())[live.indexURL.lastPathComponent]
            XCTAssertEqual(live.liveBytesByWorkbook[first], firstFiles.values.reduce(Int64(0)) { $0 + $1.size })
            XCTAssertEqual(live.liveBytes, live.liveBytesByWorkbook.values.reduce(0, +)
                           + templateFiles.values.reduce(Int64(oldIndex.count)) { $0 + $1.size })
            try live.save(migrated)
            XCTAssertEqual(try Data(contentsOf: live.indexURL), oldIndex)
            XCTAssertEqual(try inventory(url.deletingLastPathComponent())[live.indexURL.lastPathComponent], indexState)
            try migrated.rename(id: second, title: "Changed only here")
            try live.save(migrated)
            XCTAssertEqual(try inventory(objects(url, first)), firstFiles)
            XCTAssertEqual(try inventory(templates), templateFiles)
            XCTAssertEqual(try WorkbookRepository(url: url).load(), migrated)
            XCTAssertEqual(try live.recoverBackup(), try LibraryArchive.decode(primary))
            XCTAssertEqual(try LibraryArchive.read(from: url), primary)
            XCTAssertEqual(try LibraryArchive.read(from: source.backupURL), previous)
        }
    }

    func testInterruptedSaveAndRecovery() throws {
        try withLibrary { url, live in
            let initial = NoteLibrary.sample()
            XCTAssertThrowsError(try live.save(initial, beforePublication: { throw Interrupted() }))
            let retry = WorkbookRepository(url: url)
            XCTAssertNil(try retry.load())
            try retry.save(initial)
            XCTAssertEqual(try WorkbookRepository(url: url).load(), initial)
        }
        try withLibrary { url, live in
            let initial = NoteLibrary.sample()
            try live.save(initial)
            let before = try Data(contentsOf: live.indexURL)
            var changed = initial
            let pageID = try XCTUnwrap(changed.nodes.last?.id)
            try changed.rename(id: pageID, title: "New version")
            XCTAssertThrowsError(try live.save(changed, beforePublication: { throw Interrupted() })) {
                XCTAssertTrue($0 is Interrupted)
            }
            XCTAssertEqual(try Data(contentsOf: live.indexURL), before)
            XCTAssertEqual(try WorkbookRepository(url: url).load(), initial)
            try live.save(changed)
            let bad = Data("broken index".utf8)
            try bad.write(to: live.indexURL)
            let reader = WorkbookRepository(url: url)
            XCTAssertThrowsError(try reader.load())
            XCTAssertThrowsError(try reader.save(initial))
            XCTAssertEqual(try reader.recoverBackup(), initial)
            XCTAssertEqual(try Data(contentsOf: live.indexURL), bad)
            XCTAssertEqual(try reader.restoreFromBackup(), initial)
            let folder = url.deletingLastPathComponent()
            let preserved = try XCTUnwrap(files.contentsOfDirectory(atPath: folder.path).first { $0.hasPrefix("Library-damaged-") })
            XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(preserved)), bad)
            XCTAssertEqual(try WorkbookRepository(url: url).load(), initial)
            try reader.save(changed)
            try files.removeItem(at: live.indexURL)
            XCTAssertThrowsError(try WorkbookRepository(url: url).load())
        }
        try withLibrary { url, live in
            let original = try LibraryArchive.encode(.sample())
            try original.write(to: url)
            let migrated = try XCTUnwrap(live.load())
            try files.removeItem(at: live.indexURL)
            let reader = WorkbookRepository(url: url)
            XCTAssertThrowsError(try reader.load())
            XCTAssertEqual(try reader.restoreFromBackup(), migrated)
            XCTAssertEqual(try LibraryArchive.read(from: url), original)
        }
        try withLibrary { url, live in
            // A damaged asset shared by both generations cannot be silently
            // discarded to manufacture an apparently healthy recovery.
            var library = NoteLibrary.sample()
            var page = try XCTUnwrap(library.nodes.last)
            let bytes = Data([41, 42, 43])
            page.attachments = [NoteAttachment(filename: "shared", data: bytes)]
            try library.update(page)
            try live.save(library)
            try library.rename(id: page.id, title: "New title")
            try live.save(library)
            let asset = objects(url, try XCTUnwrap(library.roots.first?.id))
                .appendingPathComponent(VersionStoreHash.digest(bytes))
            let index = try Data(contentsOf: live.indexURL)
            let damaged = Data([43, 42, 41])
            try damaged.write(to: asset)
            let reader = WorkbookRepository(url: url)
            XCTAssertThrowsError(try reader.load())
            XCTAssertThrowsError(try reader.recoverBackup())
            XCTAssertThrowsError(try reader.restoreFromBackup())
            XCTAssertThrowsError(try reader.save(library))
            XCTAssertEqual(try Data(contentsOf: asset), damaged)
            XCTAssertEqual(try Data(contentsOf: live.indexURL), index)
        }
    }

    func testExternalChanges() throws {
        try withLibrary { url, live in
            let saved = url.deletingLastPathComponent().appendingPathComponent("Aside")
            var first = NoteLibrary.sample()
            try live.save(first)
            try first.rename(id: try XCTUnwrap(first.roots.first?.id), title: "Retry")
            try files.moveItem(at: live.indexURL, to: saved)
            try files.createDirectory(at: live.indexURL, withIntermediateDirectories: false)
            XCTAssertThrowsError(try live.save(first))
            try files.removeItem(at: live.indexURL)
            try files.moveItem(at: saved, to: live.indexURL)
            try live.save(first)
            XCTAssertEqual(try WorkbookRepository(url: url).load(), first)
        }
        try withLibrary { url, live in
            let legacy = LibraryRepository(url: url)
            try legacy.save(.sample())
            var first = try XCTUnwrap(live.load())
            let stale = WorkbookRepository(url: url)
            _ = try stale.load()
            try first.rename(id: try XCTUnwrap(first.roots.first?.id), title: "Saved")
            try live.save(first)
            XCTAssertThrowsError(try stale.save(.sample()))
            XCTAssertEqual(try WorkbookRepository(url: url).load(), first)
            let before = try Data(contentsOf: live.indexURL)
            try legacy.save(.sample())
            XCTAssertThrowsError(try live.save(first))
            let newReader = WorkbookRepository(url: url)
            XCTAssertThrowsError(try newReader.load())
            XCTAssertThrowsError(try newReader.restoreFromBackup())
            XCTAssertEqual(try Data(contentsOf: live.indexURL), before)
        }
        try withLibrary { url, live in
            let first = NoteLibrary.sample()
            try live.save(first)
            var next = first
            var page = try XCTUnwrap(next.nodes.last)
            let data = Data([1, 2, 3])
            page.attachments = [NoteAttachment(filename: "file", data: data)]
            try next.update(page)
            try live.save(next)
            let directory = objects(url, try XCTUnwrap(next.roots.first?.id))
            let object = directory.appendingPathComponent(VersionStoreHash.digest(data))
            let index = try Data(contentsOf: live.indexURL)
            XCTAssertThrowsError(try live.save(first, beforePublication: { try Data([4, 5, 6]).write(to: object) }))
            XCTAssertEqual(try Data(contentsOf: live.indexURL), index)
            let reader = WorkbookRepository(url: url)
            XCTAssertThrowsError(try reader.load())
            XCTAssertEqual(try reader.restoreFromBackup(), first)
            XCTAssertEqual(try WorkbookRepository(url: url).load(), first)
        }
    }

    func testObjectRetention() throws {
        try withLibrary { url, live in
            var library = NoteLibrary.sample()
            let directory = objects(url, try XCTUnwrap(library.roots.first?.id))
            var page = try XCTUnwrap(library.nodes.last)
            let shared = NoteAttachment(filename: "keep", data: Data([3, 4, 5]))
            let old = NoteAttachment(filename: "retire", data: Data([1, 2]))
            page.attachments = [shared, old]
            try library.update(page)
            try live.save(library)
            let foreign = directory.appendingPathComponent(String(repeating: "0", count: 64))
            try Data([7]).write(to: foreign)
            let oldURL = directory.appendingPathComponent(VersionStoreHash.digest(old.data))
            page.attachments = [shared]
            try library.update(page)
            try live.save(library)
            XCTAssertEqual(try Data(contentsOf: oldURL), old.data)
            let previous = library
            try library.rename(id: page.id, title: "Later")
            try live.save(library)
            XCTAssertFalse(files.fileExists(atPath: oldURL.path))
            XCTAssertEqual(try Data(contentsOf: foreign), Data([7]))
            XCTAssertEqual(try live.recoverBackup(), previous)
            XCTAssertEqual(try WorkbookRepository(url: url).load(), library)
        }
    }

    func testLargeMultiWorkbook() throws {
        try withLibrary { url, live in
            var library = NoteLibrary()
            // Each workbook alone exceeds the previous 64 MiB JSON limit.
            // Repeated pages share media storage only within their own workbook.
            let blob = Data(repeating: 42, count: 9 * 1024 * 1024)
            for _ in 0..<2 {
                let book = try library.create(kind: .workbook, title: "Large")
                let chapter = try library.create(kind: .chapter, title: "Chapter", parentID: book)
                for _ in 0..<6 {
                    let id = try library.create(kind: .sheet, title: "", parentID: chapter)
                    var page = try XCTUnwrap(library.node(id: id))
                    page.attachments = [NoteAttachment(filename: "large", data: blob)]
                    try library.update(page)
                }
            }
            try live.save(library)
            XCTAssertEqual(try WorkbookRepository(url: url).load(), library)
            XCTAssertLessThan(try Data(contentsOf: live.indexURL).count, 16 * 1024)
            for book in library.roots {
                let sizes = try inventory(objects(url, book.id))
                XCTAssertEqual(sizes[VersionStoreHash.digest(blob)]?.size, Int64(blob.count))
                XCTAssertLessThan(sizes.values.reduce(Int64(0)) { $0 + $1.size }, Int64(blob.count + 32_768))
            }
        }
    }

    func testRepeatedSavesReuseAssetsAcrossLiveAndHistoryGenerations() throws {
        try withLibrary { url, live in
            let history = WorkbookHistory(destination: url.deletingLastPathComponent(), ownerID: UUID())
            var library = NoteLibrary.sample()
            let book = try XCTUnwrap(library.roots.first?.id)
            var page = try XCTUnwrap(library.nodes.first { $0.kind == .sheet })
            let media = Data(repeating: 73, count: 8 * 1024 * 1024)
            // This expanded export exceeds 512 MiB. Live and historical
            // representations must remain independently readable.
            page.attachments = (0..<50).map { NoteAttachment(filename: "copy-\($0)", data: media) }
            try library.update(page)
            XCTAssertThrowsError(try LibraryArchive.encode(library))
            let root = objects(url, book)
            let historyObjects = history.directory.appendingPathComponent("VersionStore-\(book)/Objects")
            let asset = VersionStoreHash.digest(media)
            func measured() throws -> (live: Int64, history: Int64) {
                let current = try inventory(root).values.reduce(Int64(0)) { $0 + $1.size }
                let index = try inventory(url.deletingLastPathComponent()).filter { $0.key.hasPrefix("Library.index") }
                return (current + index.values.reduce(Int64(0)) { $0 + $1.size }, try history.managedBytes())
            }
            let now = Date(timeIntervalSince1970: 1_800_000_000)
            try live.save(library)
            _ = try history.record(library: library, at: now)
            let baseline = try measured()
            let savedAsset = try XCTUnwrap(inventory(root)[asset])
            let historyAsset = try XCTUnwrap(inventory(historyObjects)[asset])
            for _ in 0..<6 {
                try live.save(library)
                XCTAssertEqual(try history.record(library: library, at: now).publishedCount, 0)
            }
            let repeated = try measured()
            XCTAssertEqual(baseline.live, repeated.live)
            XCTAssertEqual(baseline.history, repeated.history)
            for i in 1...40 {
                page.strokes.append(InkStroke(points: [InkPoint(x: Double(i), y: 22)]))
                try library.update(page)
                try live.save(library)
                _ = try history.record(library: library, at: now.addingTimeInterval(Double(i)))
            }
            let final = try measured()
            XCTAssertEqual(try inventory(root)[asset], savedAsset)
            XCTAssertEqual(try inventory(historyObjects)[asset], historyAsset)
            XCTAssertLessThan(final.live - baseline.live, 128 * 1024)
            XCTAssertLessThan(final.history - baseline.history, 1024 * 1024)
            XCTAssertEqual(try WorkbookRepository(url: url).load(), library)
            XCTAssertEqual(try live.recoverBackup().node(id: page.id)?.strokes.count, 39)
            let revisions = try history.revisions(for: book)
            XCTAssertEqual(revisions.count, 20)
            let newest = try XCTUnwrap(revisions.first)
            XCTAssertEqual(try history.restore(newest.id, of: book).node(id: page.id), library.node(id: page.id))
            print("Storage growth in logical bytes after six unchanged saves: live \(repeated.live - baseline.live), history \(repeated.history - baseline.history). After 40 strokes: live \(final.live - baseline.live), history \(final.history - baseline.history), retained \(revisions.count) versions.")
        }
    }
}
