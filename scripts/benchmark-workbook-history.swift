import CoreGraphics
import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Compile with the NotesCore sources to exercise the same writer and crash hook.
@main
struct WorkbookHistoryBenchmark {
    static func main() throws {
        let arguments = CommandLine.arguments
        if arguments.count == 6, arguments[1] == "--reopen" {
            let store = VersionStore(destination: URL(fileURLWithPath: arguments[2]), ownerID: UUID(uuidString: arguments[3])!)
            let expected = try LibraryArchive.decode(LibraryArchive.read(from: URL(fileURLWithPath: arguments[5])))
            try require(try store.restore(arguments[4]) == expected, "Reopened revision differs from its expected archive")
            return
        }
        if arguments.count == 5, arguments[1] == "--interrupt" {
            let store = VersionStore(destination: URL(fileURLWithPath: arguments[2]), ownerID: UUID(uuidString: arguments[3])!)
            let archive = try LibraryArchive.read(from: URL(fileURLWithPath: arguments[4]))
            _ = try store.save(archive: archive, at: Date(), beforePublication: { Darwin._exit(77) })
            throw Failure("Interrupted writer published")
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-history-bench-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        try recovery(in: root)
        try compare(in: root, longRun: false)
        if !arguments.contains("--short") { try compare(in: root, longRun: true) }
    }

    private struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    private static func require(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw Failure(message) }
    }

    private static func randomBytes(_ count: Int, seed: UInt64) -> Data {
        var state = seed
        var data = Data(count: count)
        data.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
            // Fixture lengths are multiples of eight. The generator is for
            // reproducible payloads with no dependency on private files.
            for offset in stride(from: 0, to: count, by: 8) {
                state ^= state << 13
                state ^= state >> 7
                state ^= state << 17
                buffer.storeBytes(of: state, toByteOffset: offset, as: UInt64.self)
            }
        }
        return data
    }

    private static func image(seed: UInt64) throws -> Data {
        let side = 768
        let pixels = randomBytes(side * side * 4, seed: seed)
        guard let provider = CGDataProvider(data: pixels as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            throw Failure("Could not make fixture image")
        }
        let output = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure("Could not open PNG writer")
        }
        CGImageDestinationAddImage(writer, image, nil)
        try require(CGImageDestinationFinalize(writer), "Fixture PNG write failed")
        return output as Data
    }

    private static func fixture() throws -> (NoteLibrary, UUID, UUID) {
        var library = NoteLibrary()
        let workbook = try library.create(kind: .workbook, title: "Synthetic workbook")
        let chapter = try library.create(kind: .chapter, title: "Chapter", parentID: workbook)
        let topic = try library.create(kind: .topic, title: "Nested notes", parentID: chapter)
        let pageID = try library.create(kind: .sheet, title: "Mixed notebook page", parentID: topic)
        _ = try library.create(kind: .sheet, title: "Unchanged sibling", parentID: chapter)
        guard var page = library.node(id: pageID) else { throw Failure("Fixture page missing") }
        page.body = "Synthetic text and mixed media"
        for stroke in 0..<450 {
            let points: [InkPoint] = (0..<64).map { point in
                let x = Double(20 + point * 9)
                let y = Double(100 + stroke * 4 + point % 5)
                let pressure = Double(point % 8 + 1) / 8
                return InkPoint(x: x, y: y, pressure: pressure)
            }
            page.strokes.append(InkStroke(points: points))
        }
        page.images = [PageImage(imageData: try image(seed: 31)), PageImage(x: 420, imageData: try image(seed: 37))]
        page.attachments = [NoteAttachment(filename: "reference.dat", data: randomBytes(8 * 1_024 * 1_024, seed: 121))]
        try library.update(page)
        return (library, workbook, pageID)
    }

    private static func process(_ args: [String], expects status: Int32 = 0) throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        child.arguments = args
        try child.run()
        child.waitUntilExit()
        try require(child.terminationStatus == status, "Fresh process exited with \(child.terminationStatus), expected \(status)")
    }

    private static func recovery(in root: URL) throws {
        let owner = UUID()
        let store = VersionStore(destination: root, ownerID: owner)
        var (library, _, pageID) = try fixture()
        var expected: [(URL, String)] = []
        var replacement = Data()
        for step in 0..<4 {
            if step == 1 { try library.rename(id: pageID, title: "Renamed page") }
            if step >= 2 {
                guard var page = library.node(id: pageID) else { throw Failure("Fixture page missing") }
                if step == 2 { page.strokes.append(InkStroke(points: [InkPoint(x: 43, y: 61)])) }
                else {
                    replacement = try image(seed: 121)
                    page.images[0].imageData = replacement
                }
                try library.update(page)
            }
            let archive = try LibraryArchive.encode(library)
            let expectedFile = root.appendingPathComponent("expected-\(step).inotes")
            try archive.write(to: expectedFile)
            let ownerArgs = [root.path, owner.uuidString]
            if step == 3 {
                try process(["--interrupt"] + ownerArgs + [expectedFile.path], expects: 77)
                try require(try store.revisions().count == 3, "Process death published an incomplete revision")
            }
            let saved = try store.save(archive: archive)
            if step == 3 { try require(saved.objectsWritten == 0, "Retry rewrote verified objects") }
            expected.append((expectedFile, saved.revisionID))
        }

        for (archive, revision) in expected {
            try process(["--reopen", root.path, owner.uuidString, revision, archive.path])
        }
        let missing = store.directoryURL.appendingPathComponent("Objects").appendingPathComponent(VersionStoreHash.digest(replacement))
        try FileManager.default.removeItem(at: missing)
        let availability = try store.revisions().map(\.isAvailable)
        try require(availability == [false, true, true, true], "Missing newest object hid earlier versions")
        for (archive, revision) in expected.dropLast() {
            try process(["--reopen", root.path, owner.uuidString, revision, archive.path])
        }
        print("Recovery passed: 4 fresh-process restores, terminated writer, zero-object retry, and all 3 older restores after newest-object loss.")
    }

    private struct Counter {
        var bytes: UInt64 = 0
        var seconds: Double = 0
        var writes = 0
        var files = 0
        var heldBytes: Int64 = 0
        var peakBytes: Int64 = 0

        mutating func measure(_ operation: () throws -> (Bool, Int, Int64, Int64)) throws -> UInt64 {
            let before = try processBytes()
            let start = DispatchTime.now().uptimeNanoseconds
            let (saved, fileCount, retained, peak) = try operation()
            let duration = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000
            let delta = try processBytes() - before
            bytes += delta
            seconds += duration
            if saved { writes += 1 }
            files = fileCount
            heldBytes = retained
            peakBytes = max(peakBytes, peak)
            return delta
        }

        func report(name: String, editCount: Int) {
            print("\(name): \(writes) commits, \(files) files, \(heldBytes) retained bytes, \(peakBytes) peak bytes before cleanup")
            print("  \(bytes) process write bytes in \(String(format: "%.3f", seconds)) s of writer work, \(bytes / UInt64(editCount)) bytes/edit, \(Int(Double(bytes) / seconds)) bytes/active s")
        }
    }

    private static func processBytes() throws -> UInt64 {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        guard result == 0 else { throw Failure("Could not obtain process disk-write accounting") }
        return usage.ri_diskio_byteswritten
    }

    private static func compare(in root: URL, longRun: Bool) throws {
        let owner = UUID()
        let baselineFolder = root.appendingPathComponent("qa-\(longRun)")
        let candidateFolder = root.appendingPathComponent("v2-\(longRun)")
        for directory in [baselineFolder, candidateFolder] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        }
        var (library, workbook, pageID) = try fixture()
        let candidate = WorkbookHistory(destination: candidateFolder, ownerID: owner)
        let candidateStore = VersionStore(destination: candidate.directory, ownerID: workbook)
        let policy = BackupRetentionPolicy()
        let full = ManagedBackupWriter.directory(in: baselineFolder, ownerID: owner)
        let utc = ISO8601DateFormatter()
        let baseDay = utc.date(from: "2026-12-12T00:00:00Z")!
        let count = longRun ? 46 : 20
        let bytes = try LibraryArchive.encode(library)
        print("\n\(longRun ? "Retention timeline" : "Sparse-edit run") · \(count) edits from \(bytes.count)-byte archive")
        _ = try ManagedBackupWriter.write(bytes, to: baselineFolder, ownerID: owner, date: date(at: 0))
        _ = try candidate.record(bytes, at: date(at: 0))
        let sameDay = date(at: 0)
        var qaDuplicate = Counter()
        let duplicateQA = try qaDuplicate.measure {
            let value = try ManagedBackupWriter.write(bytes, to: baselineFolder, ownerID: owner, date: sameDay)
            try require(!value.didWrite, "QA wrote an identical archive")
            return (false, value.retainedCount, value.retainedBytes, value.retainedBytes)
        }
        var versionDuplicate = Counter()
        let projectedBase = try LibraryArchive.encode(library.workbookSnapshots(among: [workbook])[0].library)
        let duplicateV2 = try versionDuplicate.measure {
            let value = try candidateStore.save(archive: projectedBase, at: sameDay)
            try require(!value.didPublish && value.objectsWritten == 0, "V2 wrote an identical archive")
            let usage = try candidateStore.usage()
            return (false, usage.fileCount, usage.bytes, usage.bytes)
        }
        print("Duplicate process write bytes: QA \(duplicateQA), v2 \(duplicateV2)")

        func date(at index: Int) -> Date {
            guard longRun else { return baseDay + Double(index * 120) }
            if index < 14 { return baseDay - Double(365 - 27 * index) * 86_400 }
            if index < 24 { return baseDay - Double(24 - index) * 86_400 }
            return baseDay + Double((index - 24) * 120)
        }

        var qa = Counter()
        var version = Counter()
        let workbookArchive = { try LibraryArchive.encode(library.workbookSnapshots(among: [workbook])[0].library) }
        for edit in 1...count {
            try autoreleasepool {
                let kind: String
                if !longRun && edit % 4 == 1 {
                    try library.rename(id: pageID, title: "Timed title edit \(edit)")
                    kind = "title"
                } else {
                    guard var page = library.node(id: pageID) else { throw Failure("Fixture page missing") }
                    if longRun || edit == 12 || edit == 20 {
                        page.attachments = [
                            NoteAttachment(filename: "reference.dat", data: randomBytes(8 * 1_024 * 1_024, seed: UInt64(80 + edit))),
                            NoteAttachment(filename: "worksheet.dat", data: randomBytes(8 * 1_024 * 1_024, seed: UInt64(110 + edit)))
                        ]
                        kind = "attachment"
                    } else if edit == 14 {
                        page.images[0].imageData = try image(seed: 56)
                        kind = "image"
                    } else {
                        page.strokes.append(InkStroke(points: [InkPoint(x: 60, y: Double(200 + edit), pressure: 0.5)]))
                        kind = "stroke"
                    }
                    try library.update(page)
                }
                let archive = try LibraryArchive.encode(library)
                let projected = try workbookArchive()
                var qaPeak: Int64 = 0
                let qaDelta = try qa.measure {
                    let result = try ManagedBackupWriter.write(archive, to: baselineFolder, ownerID: owner, date: date(at: edit),
                        id: UUID(), policy: policy, afterWriteBeforeVerification: nil, beforeRemove: { _ in
                            if qaPeak == 0 { qaPeak = try diskUsage(full) }
                        })
                    return (result.didWrite, result.retainedCount, result.retainedBytes, max(qaPeak, result.retainedBytes))
                }
                let versionDelta = try version.measure {
                    let result = try candidateStore.save(archive: projected, at: date(at: edit))
                    guard let usage = result.usage else { throw Failure("Could not measure version store") }
                    return (result.didPublish, usage.fileCount, usage.bytes, result.beforeCleanup?.bytes ?? usage.bytes)
                }
                if !longRun || edit.isMultiple(of: 5) || edit == count {
                    print("  \(edit) \(kind): QA \(qaDelta) bytes, v2 \(versionDelta) bytes")
                }
            }
        }
        qa.report(name: "QA full archive", editCount: count)
        version.report(name: "V2 workbook store", editCount: count)
        let revisions = try candidate.revisions(for: workbook)
        try require(revisions.first?.isAvailable == true, "Latest benchmark revision must be available")
    }

    private static func diskUsage(_ directory: URL) throws -> Int64 {
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey]
        guard let files = manager.enumerator(at: directory, includingPropertiesForKeys: Array(keys)) else { return 0 }
        var bytes: Int64 = 0
        for case let url as URL in files {
            let values = try url.resourceValues(forKeys: keys)
            if values.isRegularFile == true { bytes += Int64(values.fileSize ?? 0) }
        }
        return bytes
    }
}
