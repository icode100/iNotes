import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Live storage. One instance belongs to the local writer's serial queue.
/// A commit replaces one index after every referenced object is durable.
/// History, portable exports and both pre-migration JSON files are independent.
public final class WorkbookRepository {
    public let indexURL: URL
    private let legacyURL: URL
    private let previousURL: URL
    private let folder: URL
    private static let objects = "Library.workbooks"
    private static let catalog = "Templates"
    private static let indexLimit = 16 * 1024 * 1024
    private static let migration = ".Library.migrating"

    public init(url: URL) {
        legacyURL = url
        folder = url.deletingLastPathComponent()
        indexURL = folder.appendingPathComponent("Library.index.json")
        previousURL = folder.appendingPathComponent("Library.index.previous.json")
    }

    // Checksum the exact bytes, independent of changes to JSON formatting.
    private struct Envelope: Codable {
        let payload: Data
        let checksum: String
    }

    private struct Index: Codable {
        let schema: Int
        let legacyDigest: String?
        let formatVersion: Int
        let modifiedAt: Date
        let order: [UUID]
        let parts: [String: Reference]
    }

    private struct Reference: Codable, Equatable {
        let hash: String
        let size: Int
    }

    // The inventory lets collection inspect an old revision without loading
    // its images and ink. The snapshot itself is also content-addressed.
    private struct Record: Codable {
        let snapshot: VersionSnapshot
        let sizes: [String: Int]
    }

    private struct Part {
        let reference: Reference
        let library: NoteLibrary
        let verified: [String: BackupFileState]
        var bytes: Int64 { verified.values.reduce(0) { $0 + $1.size } }
    }

    private struct Generation {
        let index: Index
        let bytes: Data
        let parts: [String: Part]
    }

    private struct Head: Equatable {
        var index: BackupFileState?
        var previous: BackupFileState?
        var legacy: BackupFileState?
        var legacyPrevious: BackupFileState?
    }

    private var head = Head()
    private var current: Generation?
    private var damaged = false
    private var conflicted = false

    /// Logical bytes of the last verified, committed generation. The shared
    /// template catalog and index contribute only to the library total.
    public var liveBytesByWorkbook: [UUID: Int64] {
        var result: [UUID: Int64] = [:]
        if let current {
            for (name, part) in current.parts {
                if let id = UUID(uuidString: name) { result[id] = part.bytes }
            }
        }
        return result
    }

    public var liveBytes: Int64 {
        guard let current else { return 0 }
        return current.parts.values.reduce(Int64(current.bytes.count)) { $0 + $1.bytes }
    }

    public func load() throws -> NoteLibrary? {
        damaged = true
        conflicted = false
        current = nil
        do {
            return try locked { root in
                head = try observe(root)
                if let state = head.index {
                    let bytes = try root.read(indexURL.lastPathComponent, state: state, maximumBytes: Self.indexLimit)
                    let (generation, library) = try decodeGeneration(bytes, in: root)
                    current = generation
                    clearMigration(in: root)
                    damaged = false
                    return library
                }
                // A missing index must never silently roll a migrated library
                // back to its original JSON or seed a new sample notebook.
                guard head.previous == nil else { throw RepositoryError.recoveryRequired }
                let original = try legacy(in: root)
                let digest = original.map(VersionStoreHash.digest)
                let marker = try root.info(Self.migration)
                if let marker {
                    guard try root.read(Self.migration, state: marker.state, maximumBytes: 64) == Data((digest ?? "-").utf8)
                    else { throw RepositoryError.externalModification }
                } else if try root.info(Self.objects) != nil {
                    throw RepositoryError.recoveryRequired
                }
                guard let original, let digest else {
                    guard head.legacyPrevious == nil else { throw RepositoryError.recoveryRequired }
                    damaged = false
                    return nil
                }
                let library = try LibraryArchive.decode(original)
                if marker == nil {
                    try root.publish(Data(digest.utf8), as: Self.migration)
                    try root.sync()
                }
                try commit(library, in: root, legacyDigest: digest)
                clearMigration(in: root)
                damaged = false
                return library
            }
        } catch RepositoryError.externalModification {
            conflicted = true
            throw RepositoryError.externalModification
        } catch {
            throw RepositoryError.corruptLibrary(backupURL: previousURL, detail: error.localizedDescription)
        }
    }

    public func save(_ library: NoteLibrary) throws {
        try save(library, beforePublication: {})
    }

    // Fault injection after object publication, before either index is changed.
    func save(_ library: NoteLibrary, beforePublication: () throws -> Void) throws {
        guard !damaged else { throw RepositoryError.recoveryRequired }
        try library.validate()
        try locked { root in
            try checkHead(root)
            if current == nil {
                if let marker = try root.info(Self.migration) {
                    guard try root.read(Self.migration, state: marker.state, maximumBytes: 1) == Data("-".utf8)
                    else { throw RepositoryError.externalModification }
                } else {
                    guard try root.info(Self.objects) == nil else { throw RepositoryError.recoveryRequired }
                    try root.publish(Data("-".utf8), as: Self.migration)
                    try root.sync()
                }
            }
            try commit(library, in: root, legacyDigest: current?.index.legacyDigest, beforePublication: beforePublication)
            clearMigration(in: root)
        }
    }

    public func recoverBackup() throws -> NoteLibrary {
        try locked { root in try backup(in: root) }
    }

    @discardableResult
    public func restoreFromBackup() throws -> NoteLibrary {
        try locked { root in
            try checkHead(root)
            let library = try backup(in: root)
            if head.index != nil {
                let preserved = folder.appendingPathComponent("Library-damaged-\(UUID()).index.json")
                try FileManager.default.copyItem(at: indexURL, to: preserved)
            }
            // Neither the damaged primary nor a partially decoded object
            // graph is a suitable replacement for the last verified backup.
            current = nil
            damaged = true
            try commit(library, in: root, legacyDigest: try legacy(in: root).map(VersionStoreHash.digest), recovering: true)
            clearMigration(in: root)
            damaged = false
            return library
        }
    }

    private func backup(in root: VersionStoreDirectory) throws -> NoteLibrary {
        guard !conflicted else { throw RepositoryError.externalModification }
        if let previous = try root.info(previousURL.lastPathComponent) {
            let bytes = try root.read(previousURL.lastPathComponent, state: previous.state, maximumBytes: Self.indexLimit)
            return try decodeGeneration(bytes, in: root).1
        }
        // Until a second generation exists, the intact migration input is
        // newer than Library.previous.json. Never replace either legacy file.
        if try root.info(Self.objects) != nil, let bytes = try legacy(in: root),
           let library = try? LibraryArchive.decode(bytes) {
            return library
        }
        let name = legacyURL.deletingPathExtension().appendingPathExtension("previous.json").lastPathComponent
        guard let previous = try root.info(name) else { throw RepositoryError.missingBackup }
        return try LibraryArchive.decode(root.read(name, state: previous.state, maximumBytes: LibraryArchive.maximumBytes))
    }

    private func legacy(in root: VersionStoreDirectory) throws -> Data? {
        let name = legacyURL.lastPathComponent
        guard let file = try root.info(name) else { return nil }
        return try root.read(name, state: file.state, maximumBytes: LibraryArchive.maximumBytes)
    }

    private func clearMigration(in root: VersionStoreDirectory) {
        if let marker = try? root.info(Self.migration) { try? root.remove(Self.migration, state: marker.state) }
    }

    private func decodeIndex(_ bytes: Data) throws -> Index {
        let envelope = try JSONDecoder().decode(Envelope.self, from: bytes)
        guard VersionStoreHash.digest(envelope.payload) == envelope.checksum else { throw VersionStoreError.invalidRevision }
        let index = try JSONDecoder().decode(Index.self, from: envelope.payload)
        guard index.schema == 1, index.modifiedAt.timeIntervalSinceReferenceDate.isFinite,
              index.parts.count <= 50_001, index.order.count <= 50_000,
              Set(index.order).count == index.order.count,
              index.parts.keys.allSatisfy({ $0 == Self.catalog || UUID(uuidString: $0)?.uuidString == $0 })
        else { throw VersionStoreError.invalidRevision }
        return index
    }

    private func read(_ reference: Reference, in directory: VersionStoreDirectory) throws -> (Data, BackupFileState) {
        guard VersionStoreHash.isDigest(reference.hash), (0...LibraryArchive.maximumBytes).contains(reference.size),
              let file = try directory.info(reference.hash), file.isRegular, file.state.size == reference.size
        else { throw VersionStoreError.invalidRevision }
        let bytes = try directory.read(reference.hash, state: file.state, maximumBytes: reference.size)
        guard VersionStoreHash.digest(bytes) == reference.hash else { throw VersionStoreError.unavailableObject(reference.hash) }
        return (bytes, file.state)
    }

    private func decodeGeneration(_ bytes: Data, in root: VersionStoreDirectory) throws -> (Generation, NoteLibrary) {
        let index = try decodeIndex(bytes)
        guard try legacy(in: root).map(VersionStoreHash.digest) == index.legacyDigest else {
            throw RepositoryError.externalModification
        }
        let objects = try VersionStoreDirectory(name: Self.objects, under: root, create: false)
        var parts: [String: Part] = [:]
        var nodes: [UUID: NoteNode] = [:]
        var templates: [SavedPageTemplate] = []
        var remaining = 50_000
        for (name, reference) in index.parts {
            let directory = try VersionStoreDirectory(name: name, under: objects, create: false)
            let (data, state) = try read(reference, in: directory)
            let record = try JSONDecoder().decode(Record.self, from: data)
            remaining -= record.snapshot.nodes.count + record.snapshot.templates.count
            guard remaining >= 0 else { throw VersionStoreError.invalidRevision }
            var verified: [String: BackupFileState] = [:]
            let library = try record.snapshot.restore { hash in
                guard let size = record.sizes[hash] else { throw VersionStoreError.invalidRevision }
                let (bytes, state) = try read(Reference(hash: hash, size: size), in: directory)
                verified[hash] = state
                return bytes
            }
            guard verified.count == record.sizes.count else { throw VersionStoreError.invalidRevision }
            if name == Self.catalog {
                guard library.nodes.isEmpty else { throw VersionStoreError.invalidRevision }
                templates = library.savedPageTemplates
            } else {
                guard library.savedPageTemplates.isEmpty,
                      library.nodes.filter({ $0.kind == .workbook }).map({ $0.id.uuidString }) == [name]
                else { throw VersionStoreError.invalidRevision }
                let ids = Set(library.nodes.map(\.id))
                for item in library.nodes {
                    guard item.parentID.map(ids.contains) ?? true, nodes.updateValue(item, forKey: item.id) == nil
                    else { throw VersionStoreError.invalidRevision }
                }
            }
            verified[reference.hash] = state
            parts[name] = Part(reference: reference, library: library, verified: verified)
        }
        let ordered = index.order.compactMap { nodes[$0] }
        guard ordered.count == nodes.count, ordered.count == index.order.count else { throw VersionStoreError.invalidRevision }
        let library = NoteLibrary(versionStoreNodes: ordered, templates: templates, modifiedAt: index.modifiedAt,
                                  formatVersion: index.formatVersion)
        try library.validate()
        return (Generation(index: index, bytes: bytes, parts: parts), library)
    }

    private func commit(_ library: NoteLibrary, in root: VersionStoreDirectory, legacyDigest: String?,
                        recovering: Bool = false, beforePublication: () throws -> Void = {}) throws {
        let objects = try VersionStoreDirectory(name: Self.objects, under: root, create: true)
        var parts: [String: Part] = [:]
        func add(_ name: String, _ content: NoteLibrary) throws {
            if let prior = current?.parts[name], Self.unchanged(prior.library, content) {
                parts[name] = prior
            } else {
                let directory = try VersionStoreDirectory(name: name, under: objects, create: true)
                parts[name] = try stage(content, in: directory, reusing: current?.parts[name], recovering: recovering)
            }
        }
        // A history snapshot includes a copy of the workbook's default
        // template. The live catalog stores every template exactly once.
        for (id, workbook) in library.workbookSnapshots() {
            try add(id.uuidString, NoteLibrary(versionStoreNodes: workbook.nodes, templates: [],
                                               modifiedAt: workbook.modifiedAt, formatVersion: library.formatVersion))
        }
        if !library.savedPageTemplates.isEmpty {
            try add(Self.catalog, NoteLibrary(versionStoreNodes: [], templates: library.savedPageTemplates,
                                              modifiedAt: library.modifiedAt, formatVersion: library.formatVersion))
        }
        let index = Index(schema: 1, legacyDigest: legacyDigest, formatVersion: library.formatVersion,
                          modifiedAt: library.modifiedAt, order: library.nodes.map(\.id), parts: parts.mapValues(\.reference))
        let encoder = VersionSnapshot.encoder()
        let payload = try encoder.encode(index)
        let bytes = try encoder.encode(Envelope(payload: payload, checksum: VersionStoreHash.digest(payload)))
        guard bytes.count <= Self.indexLimit else { throw VersionStoreError.inspectionLimit }
        let next = Generation(index: index, bytes: bytes, parts: parts)
        try beforePublication()
        try checkHead(root)
        // Before switching away from a legacy archive or publishing a
        // recovery, exercise the same complete read path as the next launch.
        if current == nil, recovering || legacyDigest != nil {
            let (_, restored) = try decodeGeneration(bytes, in: root)
            guard restored == library else { throw VersionStoreError.invalidRevision }
        }
        try verify(current?.parts ?? [:], in: objects)
        try verify(parts, in: objects)
        guard bytes != current?.bytes else { return }

        let retiring = current == nil ? nil : try? retiringIndex(in: root)
        if let current {
            try replace(previousURL, with: current.bytes, in: root)
            head.previous = try root.info(previousURL.lastPathComponent)?.state
        }
        try replace(indexURL, with: bytes, in: root)
        let prior = current
        current = next
        head.index = try root.info(indexURL.lastPathComponent)?.state
        if let retiring, let prior, (try? observe(root)) == head {
            collect(retiring, keeping: prior, and: next, in: objects)
        }
    }

    private func stage(_ library: NoteLibrary, in directory: VersionStoreDirectory,
                       reusing prior: Part?, recovering: Bool) throws -> Part {
        var verified: [String: BackupFileState] = [:]
        func store(_ bytes: Data) throws -> String {
            guard bytes.count <= LibraryArchive.maximumBytes else { throw VersionStoreError.inspectionLimit }
            let hash = VersionStoreHash.digest(bytes)
            if verified[hash] != nil { return hash }
            let reference = Reference(hash: hash, size: bytes.count)
            if let file = try directory.info(hash) {
                if prior?.verified[hash] == file.state {
                    verified[hash] = file.state
                    return hash
                }
                do {
                    verified[hash] = try read(reference, in: directory).1
                    return hash
                } catch {
                    guard recovering, file.isRegular else { throw error }
                    // An intact migration input can repair an object with a
                    // damaged digest. Preserve its original bytes first.
                    let original = try directory.read(hash, state: file.state, maximumBytes: LibraryArchive.maximumBytes)
                    try directory.publish(original, as: ".damaged-\(UUID())")
                    try directory.sync()
                    try directory.remove(hash, state: file.state)
                }
            }
            try directory.publish(bytes, as: hash)
            verified[hash] = try read(reference, in: directory).1
            return hash
        }
        let snapshot = try VersionSnapshot(library: library, write: store, writeNode: store)
        let record = Record(snapshot: snapshot, sizes: verified.mapValues { Int($0.size) })
        let bytes = try VersionSnapshot.encoder().encode(record)
        let reference = Reference(hash: try store(bytes), size: bytes.count)
        try directory.sync()
        return Part(reference: reference, library: library, verified: verified)
    }

    // Equatable alone treats canonically equivalent Unicode sequences as
    // identical. Reuse only unchanged UTF-8 and shared nested value storage.
    private static func unchanged(_ old: NoteLibrary, _ new: NoteLibrary) -> Bool {
        func shared<T>(_ a: [T], _ b: [T]) -> Bool {
            a.count == b.count && a.withUnsafeBufferPointer { lhs in
                b.withUnsafeBufferPointer { rhs in lhs.baseAddress == rhs.baseAddress }
            }
        }
        return shared(old.savedPageTemplates, new.savedPageTemplates) && old.nodes.elementsEqual(new.nodes) { a, b in
            a == b && a.title.utf8.elementsEqual(b.title.utf8) && a.body.utf8.elementsEqual(b.body.utf8)
                && shared(a.attachments, b.attachments) && shared(a.tags, b.tags) && shared(a.strokes, b.strokes)
                && shared(a.images, b.images) && shared(a.diagrams, b.diagrams)
                && shared(a.equations, b.equations) && shared(a.textBoxes, b.textBoxes)
        }
    }

    private func verify(_ parts: [String: Part], in objects: VersionStoreDirectory) throws {
        for (name, part) in parts {
            let directory = try VersionStoreDirectory(name: name, under: objects, create: false)
            for (hash, state) in part.verified {
                guard try directory.info(hash)?.state == state else { throw RepositoryError.externalModification }
            }
        }
    }

    private func retiringIndex(in root: VersionStoreDirectory) throws -> Index? {
        guard let state = head.previous else { return nil }
        return try decodeIndex(root.read(previousURL.lastPathComponent, state: state, maximumBytes: Self.indexLimit))
    }

    // Delete only files belonging to the displaced previous generation.
    // Never sweep unknown files, interrupted writes, or damaged objects.
    private func collect(_ retiring: Index, keeping prior: Generation, and next: Generation,
                         in objects: VersionStoreDirectory) {
        for (name, reference) in retiring.parts {
            let old = prior.parts[name], new = next.parts[name]
            guard reference != old?.reference, reference != new?.reference else { continue }
            do {
                let directory = try VersionStoreDirectory(name: name, under: objects, create: false)
                let bytes = try read(reference, in: directory).0
                let record = try JSONDecoder().decode(Record.self, from: bytes)
                var candidates = record.sizes
                candidates[reference.hash] = reference.size
                for (hash, size) in candidates where old?.verified[hash] == nil && new?.verified[hash] == nil {
                    let state = try read(Reference(hash: hash, size: size), in: directory).1
                    try directory.remove(hash, state: state)
                }
                try directory.sync()
            } catch { continue } // Cleanup never invalidates a successful save.
        }
    }

    private func observe(_ root: VersionStoreDirectory) throws -> Head {
        try Head(index: root.info(indexURL.lastPathComponent)?.state, previous: root.info(previousURL.lastPathComponent)?.state,
                 legacy: root.info(legacyURL.lastPathComponent)?.state,
                 legacyPrevious: root.info(legacyURL.deletingPathExtension().appendingPathExtension("previous.json").lastPathComponent)?.state)
    }

    private func checkHead(_ root: VersionStoreDirectory) throws {
        guard !conflicted else { throw RepositoryError.externalModification }
        let observed = try observe(root)
        if observed == head { return }
        // Returning a temporarily displaced index changes its ctime. Only
        // accept that same inode with the exact previously verified bytes.
        var restored = head
        restored.index = observed.index
        guard restored == observed, let current, let index = observed.index,
              index.device == head.index?.device, index.inode == head.index?.inode,
              try root.read(indexURL.lastPathComponent, state: index, maximumBytes: Self.indexLimit) == current.bytes
        else { throw RepositoryError.externalModification }
        head = observed
    }

    private func replace(_ url: URL, with bytes: Data, in root: VersionStoreDirectory) throws {
        let name = ".index-\(UUID())"
        try root.publish(bytes, as: name)
        guard let file = try root.info(name) else { throw RepositoryError.externalModification }
        defer { try? root.remove(name, state: file.state) }
        guard try root.read(name, state: file.state, maximumBytes: Self.indexLimit) == bytes else {
            throw RepositoryError.externalModification
        }
        try root.verifyLocation()
        try checkHead(root)
        guard rename(folder.appendingPathComponent(name).path, url.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        try root.sync()
    }

    // Share the legacy writer's advisory lock so an older app cannot change
    // the migration source between the final identity check and publication.
    private func locked<T>(_ operation: (VersionStoreDirectory) throws -> T) throws -> T {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let root = try VersionStoreDirectory(destination: folder)
        let name = ".\(legacyURL.lastPathComponent).lock"
        let descriptor = open(folder.appendingPathComponent(name).path,
                              O_RDWR | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, mode_t(0o600))
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(descriptor) }
        var status = stat()
        guard fstat(descriptor, &status) == 0, status.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              flock(descriptor, LOCK_EX) == 0, try root.info(name)?.state == BackupFileState(status)
        else { throw RepositoryError.externalModification }
        try root.verifyLocation()
        return try operation(root)
    }
}
