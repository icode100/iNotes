import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Reads a regular file using one handle, consuming at most the limit plus one byte.
/// The extra byte detects growth beyond the limit without loading the rest of the file.
public enum BoundedFileReader {
    public static func read(from url: URL, maximumBytes: Int) throws -> Data {
        try read(from: url, maximumBytes: maximumBytes) { handle, count in
            try handle.read(upToCount: count)
        }
    }

    // The chunk operation is injectable so tests can change a real file after its
    // metadata check, without a timing-dependent race against the filesystem.
    static func read(from url: URL, maximumBytes: Int,
                     readChunk: (FileHandle, Int) throws -> Data?) throws -> Data {
        guard maximumBytes >= 0 else { throw LibraryError.invalidData("The file size limit must not be negative.") }
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        #if canImport(Darwin) || canImport(Glibc)
        // Nonblocking open lets us inspect and reject a FIFO without waiting for a
        // writer. fstat checks the opened file, not a path that can be replaced.
        let descriptor = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var status = stat()
        guard fstat(descriptor, &status) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard status.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else {
            throw LibraryError.invalidData("Choose a regular file.")
        }
        guard status.st_size <= Int64(maximumBytes) else { throw LibraryError.tooLarge }
        #else
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true else { throw LibraryError.invalidData("Choose a regular file.") }
        guard (values.fileSize ?? 0) <= maximumBytes else { throw LibraryError.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        #endif

        var data = Data()
        while true {
            let remaining = maximumBytes - data.count
            let count = remaining >= 64 * 1024 ? 64 * 1024 : remaining + 1
            guard let chunk = try readChunk(handle, count), !chunk.isEmpty else { return data }
            guard chunk.count <= remaining else { throw LibraryError.tooLarge }
            data.append(chunk)
        }
    }
}

public enum LibraryArchive {
    /// A bound for one untrusted, monolithic JSON transfer. The live store and
    /// automatic history never serialize the library into this representation.
    public static let maximumBytes = 512 * 1024 * 1024

    public static func encode(_ library: NoteLibrary) throws -> Data {
        try encode(library, maximumBytes: maximumBytes)
    }

    // A smaller ceiling lets tests exercise the exact boundary without
    // allocating a half-gigabyte document.
    static func encode(_ library: NoteLibrary, maximumBytes: Int) throws -> Data {
        try library.validate()
        let limit = min(maximumBytes, Self.maximumBytes)
        try preflight(library, limit: limit)
        let data = try encoder().encode(library)
        guard data.count <= limit else { throw LibraryError.portableArchiveTooLarge }
        return data
    }

    // Count a lower bound before JSONEncoder expands shared objects into
    // independent copies. The final check above includes escaping and keys.
    private static func preflight(_ library: NoteLibrary, limit: Int) throws {
        var remaining = limit
        func consume(_ count: Int) throws {
            guard count <= remaining else { throw LibraryError.portableArchiveTooLarge }
            remaining -= count
        }
        func binary(_ data: Data?) throws {
            guard let data else { return }
            guard data.count <= remaining else { throw LibraryError.portableArchiveTooLarge }
            try consume((data.count + 2) / 3 * 4) // Base64, before JSON slash escaping.
        }
        func page(_ content: PageContent, files: [NoteAttachment]) throws {
            // Each item below includes at least a 36-byte UUID. Empty objects
            // in a frequently reused template still take space in the export.
            let objects = files.count + content.images.count + content.textBoxes.count
                + content.equations.count + content.diagrams.count + content.strokes.count
            try consume(objects * 36)
            try consume(content.text.utf8.count)
            try binary(content.rtfData)
            try binary(content.pencilKitData)
            for file in files {
                try consume(file.filename.utf8.count)
                try consume(file.mediaType.utf8.count)
                try binary(file.data)
            }
            for image in content.images { try binary(image.imageData) }
            for box in content.textBoxes {
                try consume(box.text.utf8.count)
                try binary(box.rtfData)
            }
            for equation in content.equations { try consume(equation.latex.utf8.count) }
            for diagram in content.diagrams {
                try consume(diagram.text.utf8.count)
                for cell in diagram.cells { try consume(cell.utf8.count) }
            }
            for stroke in content.strokes {
                try consume(stroke.colorHex.utf8.count)
                try consume(stroke.points.count * #"{"pressure":0,"x":0,"y":0}"#.utf8.count)
            }
        }
        for node in library.nodes {
            try consume(node.title.utf8.count)
            try consume(node.tags.count * 2)
            for tag in node.tags { try consume(tag.utf8.count) }
            try page(node.pageContent, files: node.attachments)
        }
        for template in library.savedPageTemplates {
            try consume(template.name.utf8.count)
            try page(template.content, files: template.attachments)
        }
    }

    /// Matches an individual node's exact JSON byte contribution to the archive.
    /// Callers may cache totals to budget frequent text edits without serializing other notes.
    public static func encodedNodeSize(_ node: NoteNode) throws -> Int {
        try encoder().encode(node).count
    }

    /// Exact archive size after NoteLibrary.update replaces a single node. A move,
    /// deletion or reorder may also renumber siblings, so measure those in full.
    public static func sizeAfterUpdatingNode(at index: Int, from old: NoteLibrary, to new: NoteLibrary,
                                             previousSize: Int) throws -> Int {
        guard old.nodes.count == new.nodes.count, old.nodes.indices.contains(index) else { return try encode(new).count }
        let before = old.nodes[index], after = new.nodes[index]
        guard before.id == after.id, before.parentID == after.parentID,
              before.isTrashed == after.isTrashed, before.order == after.order else {
            return try encode(new).count
        }
        // Retained strokes share immutable point storage across a pen lift, Undo
        // or erasure. Only serialize the changed middle of each stroke array.
        var first = 0, oldEnd = before.strokes.count, newEnd = after.strokes.count
        while first < min(oldEnd, newEnd), sameEncodedStroke(before.strokes[first], after.strokes[first]) {
            first += 1
        }
        while oldEnd > first, newEnd > first, sameEncodedStroke(before.strokes[oldEnd - 1], after.strokes[newEnd - 1]) {
            oldEnd -= 1
            newEnd -= 1
        }
        func contribution(_ library: NoteLibrary, node: NoteNode, other: NoteNode, end: Int) throws -> Int {
            var shell = node
            shell.strokes = Array(node.strokes[first..<end])
            // Common payloads make the same byte contribution on both sides.
            if sharesStorage(node.images, other.images) { shell.images = [] }
            if sharesStorage(node.attachments, other.attachments) { shell.attachments = [] }
            if sharesStorage(node.textBoxes, other.textBoxes) { shell.textBoxes = [] }
            if sharesStorage(node.equations, other.equations) { shell.equations = [] }
            if sharesStorage(node.diagrams, other.diagrams) { shell.diagrams = [] }
            if node.richTextRTF == other.richTextRTF { shell.richTextRTF = nil }
            if node.pencilKitData == other.pencilKitData { shell.pencilKitData = nil }
            if node.body.utf8.elementsEqual(other.body.utf8) { shell.body = "" }
            // All omitted strokes and their internal commas cancel. A nonempty
            // middle has one extra comma joining it to those common strokes.
            let joiningComma = !shell.strokes.isEmpty && shell.strokes.count < node.strokes.count ? 1 : 0
            let fields = ChangedArchiveFields(node: shell, modifiedAt: library.modifiedAt, formatVersion: library.formatVersion)
            return try encoder().encode(fields).count + joiningComma
        }
        let delta = try contribution(new, node: after, other: before, end: newEnd)
            - contribution(old, node: before, other: after, end: oldEnd)
        let (size, overflow) = previousSize.addingReportingOverflow(delta)
        guard !overflow, size >= 0 else { throw LibraryError.tooLarge }
        return size
    }

    /// Reordering keeps every payload and JSON key. Only the decimal integer
    /// widths and the wire representations of the two dates can change size.
    static func sizeAfterReordering(from old: NoteLibrary, to new: NoteLibrary, movedIndex: Int,
                                    editedIndices: [Int], previousSize: Int) throws -> Int {
        guard previousSize >= 0, previousSize < Int.max - 1_000_000 else { throw LibraryError.tooLarge }
        let encoder = encoder()
        let oldDates = try encoder.encode([old.modifiedAt, old.nodes[movedIndex].updatedAt])
        let newDates = try encoder.encode([new.modifiedAt, new.nodes[movedIndex].updatedAt])
        var size = previousSize + newDates.count - oldDates.count
        for index in editedIndices {
            let before = old.nodes[index], after = new.nodes[index]
            if before.order != after.order {
                size += String(after.order).utf8.count - String(before.order).utf8.count
            }
            if let a = before.sheetNumber, let b = after.sheetNumber, a != b {
                size += String(b).utf8.count - String(a).utf8.count
            }
        }
        guard size >= 0 else { throw LibraryError.tooLarge }
        return size
    }

    private struct ChangedArchiveFields: Encodable {
        var node: NoteNode
        var modifiedAt: Date
        var formatVersion: Int
    }

    private static func sharesStorage<T>(_ lhs: [T], _ rhs: [T]) -> Bool {
        lhs.count == rhs.count && lhs.withUnsafeBufferPointer { left in
            rhs.withUnsafeBufferPointer { right in left.baseAddress == right.baseAddress }
        }
    }

    private static func sameEncodedStroke(_ lhs: InkStroke, _ rhs: InkStroke) -> Bool {
        // Equatable alone can equate different JSON (e.g. signed-zero
        // coordinates or canonically equivalent Unicode with different bytes).
        sharesStorage(lhs.points, rhs.points) && lhs == rhs
            && lhs.width.bitPattern == rhs.width.bitPattern && lhs.colorHex.utf8.elementsEqual(rhs.colorHex.utf8)
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func decode(_ data: Data) throws -> NoteLibrary {
        guard data.count <= maximumBytes else { throw LibraryError.portableArchiveTooLarge }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let library = try decoder.decode(NoteLibrary.self, from: data)
        try library.validate()
        return library
    }

    public static func read(from url: URL) throws -> Data {
        do { return try BoundedFileReader.read(from: url, maximumBytes: maximumBytes) }
        catch LibraryError.tooLarge { throw LibraryError.portableArchiveTooLarge }
    }
}

public enum RepositoryError: Error, LocalizedError {
    case externalModification
    case corruptLibrary(backupURL: URL, detail: String)
    case recoveryRequired
    case missingBackup

    public var errorDescription: String? {
        switch self {
        case .externalModification: "The library changed outside this app. Reopen it before saving; your current notes have not overwritten the other copy."
        case .corruptLibrary(_, let detail): "The library could not be read. Its original bytes are preserved. You can restore the previous backup. \(detail)"
        case .recoveryRequired: "Saving is paused until you recover or reopen the damaged library."
        case .missingBackup: "No previous library backup is available."
        }
    }
}

/// Own one instance per opened library. Synchronous operations belong on the caller's serial queue.
/// Data writes are atomic, protected by a process-shared advisory lock, and compare
/// the last read bytes before replacement. No file-provider daemon is needed.
public final class LibraryRepository {
    public let url: URL
    public let backupURL: URL
    private enum State { case unopened, missing, loaded(Data), damaged }
    private var state: State = .unopened

    public init(url: URL) {
        self.url = url
        self.backupURL = url.deletingPathExtension().appendingPathExtension("previous.json")
    }

    public func load() throws -> NoteLibrary? {
        guard FileManager.default.fileExists(atPath: url.path) else { state = .missing; return nil }
        do {
            let data = try LibraryArchive.read(from: url)
            let library = try LibraryArchive.decode(data)
            state = .loaded(data)
            return library
        } catch {
            state = .damaged
            throw RepositoryError.corruptLibrary(backupURL: backupURL, detail: error.localizedDescription)
        }
    }

    /// Bytes already owned by the last successful load/save. The caller must
    /// read them on the repository queue. Moving them to a background consumer
    /// shares their storage instead of retaining another live notebook graph.
    public func durableArchive() throws -> Data {
        guard case .loaded(let bytes) = state else { throw RepositoryError.recoveryRequired }
        return bytes
    }

    public func save(_ library: NoteLibrary) throws {
        if case .damaged = state { throw RepositoryError.recoveryRequired }
        let data = try LibraryArchive.encode(library)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try coordinateWrite { coordinatedURL in
            let exists = FileManager.default.fileExists(atPath: coordinatedURL.path)
            switch state {
            case .loaded(let expected):
                guard exists else { throw RepositoryError.externalModification }
                let size = try coordinatedURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= LibraryArchive.maximumBytes else { throw RepositoryError.externalModification }
                if expected == data {
                    guard try LibraryArchive.read(from: coordinatedURL) == expected else {
                        throw RepositoryError.externalModification
                    }
                    return
                }
                if try clonePreviousIfSupported(from: coordinatedURL, expected: expected) {
                    #if canImport(Darwin)
                    if try replaceChangedBlocks(from: expected, with: data, at: coordinatedURL) {
                        state = .loaded(data)
                        return
                    }
                    #endif
                } else {
                    guard try LibraryArchive.read(from: coordinatedURL) == expected else {
                        throw RepositoryError.externalModification
                    }
                    try expected.write(to: backupURL, options: .atomic)
                }
            case .unopened, .missing:
                guard !exists else { throw RepositoryError.externalModification }
            case .damaged: throw RepositoryError.recoveryRequired
            }
            // Commit the known-good recovery version before replacing the primary.
            try data.write(to: coordinatedURL, options: .atomic)
            state = .loaded(data)
        }
    }

    #if canImport(Darwin)
    /// Publish a new primary with its own inode while retaining unchanged APFS blocks.
    /// Fall back to an ordinary atomic write for small or substantially changed archives.
    private func replaceChangedBlocks(from previous: Data, with next: Data, at primary: URL) throws -> Bool {
        let blockSize = 16 * 1024
        guard next.count >= 256 * 1024 else { return false }
        var changed: [Range<Int>] = []
        var changedBytes = 0
        next.withUnsafeBytes { (new: UnsafeRawBufferPointer) in
            previous.withUnsafeBytes { (old: UnsafeRawBufferPointer) in
                for offset in stride(from: 0, to: new.count, by: blockSize) {
                    let end = min(offset + blockSize, new.count)
                    if end <= old.count,
                       memcmp(old.baseAddress! + offset, new.baseAddress! + offset, end - offset) == 0 {
                        continue
                    }
                    changedBytes += end - offset
                    if changed.last?.upperBound == offset {
                        changed[changed.count - 1] = changed[changed.count - 1].lowerBound..<end
                    } else {
                        changed.append(offset..<end)
                    }
                }
            }
        }
        guard changedBytes <= next.count / 2 else { return false }

        let staging = primary.deletingLastPathComponent().appendingPathComponent(".primary-\(UUID().uuidString)")
        guard try cloneRegularFile(backupURL, to: staging) else { return false }
        defer { try? FileManager.default.removeItem(at: staging) }
        let descriptor = open(staging.path, O_WRONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            // A read-only primary can still be atomically replaced in a writable
            // directory. Its clone inherits the same read-only permissions.
            if errno == EACCES || errno == EPERM { return false }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else {
            throw RepositoryError.externalModification
        }
        do {
            for range in changed {
                try handle.seek(toOffset: UInt64(range.lowerBound))
                try handle.write(contentsOf: next[range])
            }
            if previous.count != next.count { try handle.truncate(atOffset: UInt64(next.count)) }
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
        // The old recovery file could have been changed externally after rotation.
        // Validate every byte before installing the independently patched file.
        guard try LibraryArchive.read(from: staging) == next else { throw RepositoryError.externalModification }
        guard rename(staging.path, primary.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return true
    }

    private func cloneRegularFile(_ source: URL, to staging: URL) throws -> Bool {
        let file = open(source.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
            throw RepositoryError.externalModification
        }
        return fclonefileat(file, AT_FDCWD, staging.path, 0) == 0
    }
    #endif

    /// APFS can preserve the old file's blocks without writing its payload
    /// again. Verify the independent clone before publishing it as recovery.
    private func clonePreviousIfSupported(from primary: URL, expected: Data) throws -> Bool {
        #if canImport(Darwin)
        let staging = backupURL.deletingLastPathComponent().appendingPathComponent(".previous-\(UUID().uuidString)")
        guard try cloneRegularFile(primary, to: staging) else { return false }
        defer { try? FileManager.default.removeItem(at: staging) }
        guard try LibraryArchive.read(from: staging) == expected else { throw RepositoryError.externalModification }
        guard rename(staging.path, backupURL.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return true
        #else
        return false
        #endif
    }

    /// Inspects the backup without replacing the damaged primary file or unlocking saves.
    public func recoverBackup() throws -> NoteLibrary {
        guard FileManager.default.fileExists(atPath: backupURL.path) else { throw RepositoryError.missingBackup }
        return try LibraryArchive.decode(LibraryArchive.read(from: backupURL))
    }

    /// Explicit recovery keeps a uniquely named copy of the damaged primary before restoring.
    @discardableResult
    public func restoreFromBackup() throws -> NoteLibrary {
        let library = try recoverBackup()
        let data = try LibraryArchive.encode(library)
        try coordinateWrite { coordinatedURL in
            if FileManager.default.fileExists(atPath: coordinatedURL.path) {
                let preserved = coordinatedURL.deletingLastPathComponent().appendingPathComponent("Library-damaged-\(UUID().uuidString).json")
                try FileManager.default.copyItem(at: coordinatedURL, to: preserved)
            }
            try data.write(to: coordinatedURL, options: .atomic)
            state = .loaded(data)
        }
        return library
    }

    private func coordinateWrite(_ operation: (URL) throws -> Void) throws {
        #if canImport(Darwin) || canImport(Glibc)
        let lockURL = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).lock")
        let descriptor = open(lockURL.path, O_CREAT | O_RDWR, mode_t(0o600))
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { _ = close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { _ = flock(descriptor, LOCK_UN) }
        try operation(url)
        #else
        try operation(url)
        #endif
    }
}
