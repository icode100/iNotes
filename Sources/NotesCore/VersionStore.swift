import Foundation

public enum VersionStoreError: Error, LocalizedError {
    case invalidRevision, unavailableObject(String), changedFile, inspectionLimit

    public var errorDescription: String? {
        switch self {
        case .invalidRevision: "The version record is missing or invalid."
        case .unavailableObject(let hash): "The version depends on a missing or damaged object (\(hash))."
        case .changedFile: "A managed history file or folder changed during the operation."
        case .inspectionLimit: "The version store exceeded its inspection limit."
        }
    }
}

public struct VersionStoreRevision: Equatable, Sendable {
    public let id: String
    public let savedAt: Date?
    public let workbookTitle: String?
    public let isAvailable: Bool
}

public struct VersionStoreUsage: Equatable, Sendable {
    /// Managed logical file bytes, including revision records and recognized staging files.
    public let bytes: Int64
    public let fileCount: Int
}

public struct VersionStoreSave: Sendable {
    public let revisionID: String
    public let didPublish: Bool
    public let objectsWritten: Int
    public let beforeCleanup: VersionStoreUsage?
    public let usage: VersionStoreUsage?
    public let cleanupWarning: String?
}

/// A prototype for a caller-owned local destination. Call on a background queue
/// with bytes from a durable save. The store never writes the live library.
public final class VersionStore {
    public let directoryURL: URL
    private let destination: URL
    private let ownerID: UUID
    private let policy: BackupRetentionPolicy
    private final class VerifiedObject {
        let state: BackupFileState
        init(_ state: BackupFileState) { self.state = state }
    }
    private static let verifiedObjects: NSCache<NSString, VerifiedObject> = {
        let cache = NSCache<NSString, VerifiedObject>()
        cache.countLimit = 4_096
        return cache
    }()

    private static let revisionLimit = 256
    private static let objectLimit = 200_000
    private static let recordBytes = 32 * 1024 * 1024
    private static let recordScanBytes = 128 * 1024 * 1024
    private static let restoreBytes = 128 * 1024 * 1024
    private static let collectionLimit = 512

    public init(destination: URL, ownerID: UUID, policy: BackupRetentionPolicy = .init()) {
        self.destination = destination
        self.ownerID = ownerID
        self.policy = policy
        directoryURL = destination.appendingPathComponent("VersionStore-\(ownerID)", isDirectory: true)
    }

    public func save(archive: Data, at date: Date = Date()) throws -> VersionStoreSave {
        try save(archive: archive, at: date, beforePublication: {})
    }

    // Tests can terminate or fail after all candidate objects are durable.
    func save(archive: Data, at date: Date, beforePublication: () throws -> Void) throws -> VersionStoreSave {
        try save(validated: LibraryArchive.decode(archive), at: date, beforePublication: beforePublication)
    }

    // Workbook scopes are projected from an already size-checked, decoded archive.
    func save(validated library: NoteLibrary, at date: Date,
              beforePublication: () throws -> Void = {}) throws -> VersionStoreSave {
        guard BackupRetentionPolicy.supportedDate(date) else { throw VersionStoreError.invalidRevision }
        return try withDirectories(create: true) { directories in
            let (existing, invalid) = try records(in: directories.revisions)
            // A malformed record could protect objects we cannot identify.
            guard invalid.isEmpty else { throw VersionStoreError.invalidRevision }
            let installed = try files(in: directories.objects, limit: Self.objectLimit)
            var inventory: [String: Int] = [:]
            var objectsWritten = 0
            func writeObject(_ bytes: Data, hash: String) throws -> String {
                if inventory[hash] != nil { return hash }
                guard inventory.count < Self.objectLimit else { throw VersionStoreError.inspectionLimit }
                if try directories.objects.info(hash) == nil {
                    guard installed.count + objectsWritten < Self.objectLimit else {
                        throw VersionStoreError.inspectionLimit
                    }
                    try directories.objects.publish(bytes, as: hash)
                    objectsWritten += 1
                }
                try verify(hash, size: bytes.count, in: directories.objects)
                inventory[hash] = bytes.count
                return hash
            }
            let latest = existing.first
            // A format upgrade elsewhere in the library can leave this workbook untouched.
            let latestFormat = latest?.record.snapshot.formatVersion ?? 0
            var sameContent = (1...NoteLibrary.currentFormatVersion).contains(latestFormat)
                && latest?.record.snapshot.nodes.count == library.nodes.count
            var nodeIndex = 0
            let decoder = JSONDecoder()
            // Retain timestamp-only changes in memory until we know whether to publish.
            var pendingNodes: [(bytes: Data, hash: String, previousHash: String, previousSize: Int)] = []
            func writePendingNodes() throws {
                for node in pendingNodes { _ = try writeObject(node.bytes, hash: node.hash) }
                pendingNodes.removeAll()
            }
            let snapshot = try VersionSnapshot(library: library, write: { bytes in
                try writeObject(bytes, hash: VersionStoreHash.digest(bytes))
            }, writeNode: { bytes in
                let hash = VersionStoreHash.digest(bytes)
                guard sameContent, let latest else { return try writeObject(bytes, hash: hash) }
                let previousHash = latest.record.snapshot.nodes[nodeIndex]
                nodeIndex += 1
                if previousHash == hash { return try writeObject(bytes, hash: hash) }
                if let size = latest.record.objects[previousHash],
                   let previous = try? readVerified(previousHash, size: size, in: directories.objects),
                   (try? VersionSnapshot.nodeContentMatches(bytes, previous: previous, decoder: decoder)) == true {
                    pendingNodes.append((bytes, hash, previousHash, size))
                    return hash
                }
                sameContent = false
                try writePendingNodes()
                return try writeObject(bytes, hash: hash)
            })
            var matchesLatest = false
            if sameContent, let latest, snapshot.templates == latest.record.snapshot.templates {
                var existingInventory = inventory
                for node in pendingNodes { existingInventory[node.previousHash] = node.previousSize }
                matchesLatest = existingInventory == latest.record.objects
            }
            if matchesLatest { pendingNodes.removeAll() }
            else { try writePendingNodes() }
            try directories.objects.sync()
            var records = existing
            let revisionID: String
            let didPublish: Bool
            if let latest, matchesLatest {
                revisionID = latest.id
                didPublish = false
            } else {
                guard existing.count < Self.revisionLimit else { throw VersionStoreError.inspectionLimit }
                let sequence = (existing.first?.record.sequence ?? 0).addingReportingOverflow(1)
                guard !sequence.overflow else { throw VersionStoreError.invalidRevision }
                let record = Record(schema: 1, owner: ownerID, sequence: sequence.partialValue,
                                    savedAt: date, workbookTitle: library.nodes.first { $0.kind == .workbook }?.title,
                                    snapshot: snapshot, objects: inventory)
                let bytes = try VersionSnapshot.encoder().encode(record)
                guard bytes.count <= Self.recordBytes else { throw VersionStoreError.inspectionLimit }
                revisionID = VersionStoreHash.digest(bytes)
                try beforePublication()
                try directories.objects.verifyLocation()
                try directories.revisions.publish(bytes, as: revisionID)
                try directories.revisions.sync()
                let installed = try loadRecord(revisionID, in: directories.revisions)
                records.insert(installed, at: 0)
                didPublish = true
            }

            var beforeCleanup: VersionStoreUsage?
            var usage: VersionStoreUsage?
            var warning: String?
            do {
                beforeCleanup = try measure(directories)
                let incomplete = try collect(records, in: directories, now: date)
                usage = try measure(directories)
                if incomplete { warning = "Some revisions are still waiting for valid objects." }
                if let usage, usage.bytes > policy.maximumBytes {
                    warning = "Managed history is over its target. Protected revisions, unavailable files or pending cleanup can keep it over budget."
                }
            } catch {
                warning = "The revision was saved. Cleanup could not finish. \(error.localizedDescription)"
                usage = try? measure(directories)
            }
            return VersionStoreSave(revisionID: revisionID, didPublish: didPublish, objectsWritten: objectsWritten,
                                    beforeCleanup: beforeCleanup, usage: usage, cleanupWarning: warning)
        }
    }

    public func revisions() throws -> [VersionStoreRevision] {
        try withDirectories(create: false) { directories in
            let (records, invalid) = try records(in: directories.revisions)
            let valid = records.map {
                VersionStoreRevision(id: $0.id, savedAt: $0.record.savedAt, workbookTitle: $0.record.workbookTitle,
                                     isAvailable: isComplete($0.record, in: directories.objects))
            }
            return valid + invalid.sorted().map { VersionStoreRevision(id: $0, savedAt: nil, workbookTitle: nil, isAvailable: false) }
        }
    }

    /// Lightweight picker metadata. Availability is verified on opening the history.
    func latestSummary() throws -> (title: String?, date: Date)? {
        try withDirectories(create: false) { directories in
            try records(in: directories.revisions).0.first.map { ($0.record.workbookTitle, $0.record.savedAt) }
        }
    }

    /// Reconstructs and validates a portable snapshot. This does not replace a live library.
    public func restore(_ revisionID: String) throws -> NoteLibrary {
        guard VersionStoreHash.isDigest(revisionID) else { throw VersionStoreError.invalidRevision }
        return try withDirectories(create: false) { directories in
            let record = try loadRecord(revisionID, in: directories.revisions).record
            var readBytes = 0
            var visited = Set<String>()
            let library = try record.snapshot.restore { hash in
                guard let size = record.objects[hash] else { throw VersionStoreError.invalidRevision }
                guard size <= Self.restoreBytes - readBytes else { throw LibraryError.tooLarge }
                readBytes += size
                visited.insert(hash)
                return try readVerified(hash, size: size, in: directories.objects)
            }
            guard visited.count == record.objects.count else { throw VersionStoreError.invalidRevision }
            _ = try LibraryArchive.encode(library)
            return library
        }
    }

    public func usage() throws -> VersionStoreUsage {
        try withDirectories(create: false, measure)
    }

    func trim(at date: Date) throws -> VersionStoreUsage {
        try withDirectories(create: false) { directories in
            let (revisions, invalid) = try records(in: directories.revisions)
            guard invalid.isEmpty else { throw VersionStoreError.invalidRevision }
            _ = try collect(revisions, in: directories, now: date)
            return try measure(directories)
        }
    }

    private struct Record: Codable {
        let schema: Int
        let owner: UUID
        let sequence: UInt64
        let savedAt: Date
        let workbookTitle: String?
        let snapshot: VersionSnapshot
        let objects: [String: Int]
    }

    private struct StoredRecord {
        let id: String
        let state: BackupFileState
        let record: Record
    }

    private struct Directories {
        let revisions: VersionStoreDirectory
        let objects: VersionStoreDirectory
    }

    private func withDirectories<T>(create: Bool, _ operation: (Directories) throws -> T) throws -> T {
        let target = try VersionStoreDirectory(destination: destination)
        let root = try VersionStoreDirectory(name: directoryURL.lastPathComponent, under: target, create: create)
        return try root.locked(create: create) {
            let directories = try Directories(
                revisions: VersionStoreDirectory(name: "Revisions", under: root, create: create),
                objects: VersionStoreDirectory(name: "Objects", under: root, create: create))
            return try operation(directories)
        }
    }

    private func loadRecord(_ id: String, in directory: VersionStoreDirectory) throws -> StoredRecord {
        guard let info = try directory.info(id), info.isRegular else { throw VersionStoreError.invalidRevision }
        let bytes = try directory.read(id, state: info.state, maximumBytes: Self.recordBytes)
        guard VersionStoreHash.digest(bytes) == id else { throw VersionStoreError.invalidRevision }
        let record = try JSONDecoder().decode(Record.self, from: bytes)
        guard record.schema == 1, record.owner == ownerID, record.sequence > 0,
              BackupRetentionPolicy.supportedDate(record.savedAt), record.objects.count <= Self.objectLimit,
              record.snapshot.nodes.count + record.snapshot.templates.count <= 50_000,
              record.objects.allSatisfy({ VersionStoreHash.isDigest($0.key) && (0...LibraryArchive.maximumBytes).contains($0.value) }),
              record.snapshot.nodes.allSatisfy({ record.objects[$0] != nil }),
              record.snapshot.templates.allSatisfy({ record.objects[$0] != nil }) else {
            throw VersionStoreError.invalidRevision
        }
        return StoredRecord(id: id, state: info.state, record: record)
    }

    private func records(in directory: VersionStoreDirectory) throws -> ([StoredRecord], [String]) {
        let names = try directory.names(limit: Self.revisionLimit + Self.collectionLimit)
        var records: [StoredRecord] = []
        var invalid: [String] = []
        var remaining = Int64(Self.recordScanBytes)
        for id in names where VersionStoreHash.isDigest(id) {
            guard records.count + invalid.count < Self.revisionLimit else { throw VersionStoreError.inspectionLimit }
            if let info = try directory.info(id), info.isRegular, (0...Int64(Self.recordBytes)).contains(info.state.size) {
                guard info.state.size <= remaining else { throw VersionStoreError.inspectionLimit }
                remaining -= info.state.size
            }
            do { records.append(try loadRecord(id, in: directory)) }
            catch { invalid.append(id) }
        }
        records.sort {
            $0.record.sequence == $1.record.sequence ? $0.id > $1.id : $0.record.sequence > $1.record.sequence
        }
        return (records, invalid)
    }

    private func isComplete(_ record: Record, in directory: VersionStoreDirectory) -> Bool {
        do {
            for (hash, size) in record.objects { try verify(hash, size: size, in: directory) }
            return true
        } catch { return false }
    }

    private func verify(_ hash: String, size: Int, in directory: VersionStoreDirectory) throws {
        guard let info = try directory.info(hash), info.isRegular, info.state.size == size else {
            throw VersionStoreError.unavailableObject(hash)
        }
        if Self.verifiedObjects.object(forKey: verificationKey(hash))?.state == info.state { return }
        _ = try readVerified(hash, size: size, in: directory)
    }

    private func verificationKey(_ hash: String) -> NSString {
        directoryURL.appendingPathComponent("Objects").appendingPathComponent(hash).path as NSString
    }

    private func readVerified(_ hash: String, size: Int, in directory: VersionStoreDirectory) throws -> Data {
        guard let info = try directory.info(hash), info.isRegular, info.state.size == size else {
            throw VersionStoreError.unavailableObject(hash)
        }
        let bytes = try directory.read(hash, state: info.state, maximumBytes: size)
        guard VersionStoreHash.digest(bytes) == hash else { throw VersionStoreError.unavailableObject(hash) }
        Self.verifiedObjects.setObject(VerifiedObject(info.state), forKey: verificationKey(hash))
        return bytes
    }

    private func files(in directory: VersionStoreDirectory, limit: Int) throws -> [String: BackupFileState] {
        var files: [String: BackupFileState] = [:]
        for name in try directory.names(limit: limit) where VersionStoreHash.isDigest(name) || Self.isStaging(name) {
            if let info = try directory.info(name), info.isRegular { files[name] = info.state }
        }
        return files
    }

    private static func isStaging(_ name: String) -> Bool {
        name.hasPrefix(".writing-") && UUID(uuidString: String(name.dropFirst(".writing-".count))) != nil
    }

    private func measure(_ directories: Directories) throws -> VersionStoreUsage {
        let objects = try files(in: directories.objects, limit: Self.objectLimit)
        let records = try files(in: directories.revisions, limit: Self.revisionLimit + Self.collectionLimit)
        let bytes = (Array(objects.values) + records.values).reduce(0) { BackupRetentionPolicy.addingBytes($0, $1.size) }
        return VersionStoreUsage(bytes: bytes, fileCount: objects.count + records.count)
    }

    /// Only complete revisions are eligible for pruning. Removing records and
    /// syncing their directory first makes interruption leave reclaimable objects.
    private func collect(_ records: [StoredRecord], in directories: Directories, now: Date) throws -> Bool {
        let objects = try files(in: directories.objects, limit: Self.objectLimit)
        let (complete, incomplete) = records.reduce(into: ([StoredRecord](), [StoredRecord]())) { groups, record in
            if isComplete(record.record, in: directories.objects) { groups.0.append(record) }
            else { groups.1.append(record) }
        }
        // Protect the revision returned by save even when newer incomplete
        // records coexist with a clock rollback.
        var candidates: [VersionRetention.Candidate] = []
        func prioritize(_ revision: StoredRecord, protected: Bool = false) {
            candidates.append(.init(id: revision.id, metadataBytes: revision.state.size,
                                    objects: revision.record.objects.keys, isProtected: protected))
        }
        for revision in incomplete { prioritize(revision, protected: true) }
        let recent = Array(complete.prefix(policy.recentCount))
        for revision in recent.prefix(2) { prioritize(revision, protected: true) }
        let descending = complete.sorted {
            $0.record.savedAt == $1.record.savedAt
                ? $0.record.sequence > $1.record.sequence : $0.record.savedAt > $1.record.savedAt
        }
        var utc = Calendar(identifier: .iso8601)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        func retainPeriods(_ component: Calendar.Component, count: Int) {
            guard count > 0, let end = utc.dateInterval(of: component, for: now)?.start,
                  let start = utc.date(byAdding: component, value: -count, to: end) else { return }
            var periods = Set<Date>()
            for revision in descending where revision.record.savedAt >= start && revision.record.savedAt < end {
                if let period = utc.dateInterval(of: component, for: revision.record.savedAt)?.start,
                   periods.insert(period).inserted { prioritize(revision) }
            }
        }
        retainPeriods(.month, count: policy.monthlyMonths)
        retainPeriods(.day, count: policy.dailyDays)
        for revision in recent.dropFirst(2) { prioritize(revision) }
        let (retained, reachable) = try VersionRetention.plan(candidates, maximumBytes: policy.maximumBytes) {
            objects[$0]?.size ?? 0
        }

        let obsolete = complete.filter { !retained.contains($0.id) }
        let formerlyReferenced = Set(obsolete.flatMap { $0.record.objects.keys })
        for revision in obsolete {
            try directories.revisions.remove(revision.id, state: revision.state)
        }
        let revisionFiles = try files(in: directories.revisions, limit: Self.revisionLimit + Self.collectionLimit)
        let currentRecords = revisionFiles.filter { VersionStoreHash.isDigest($0.key) }
        guard currentRecords.count == retained.count,
              records.filter({ retained.contains($0.id) }).allSatisfy({ currentRecords[$0.id] == $0.state }) else {
            throw VersionStoreError.changedFile
        }
        // Unknown objects may have arrived from a provider ahead of their
        // record. Leave fresh ones alone. A retired verified record provides
        // positive evidence for immediate reclamation of its unique objects.
        let staleBefore = Int64(Date().timeIntervalSince1970) - 7 * 86_400
        let staging = revisionFiles.filter { Self.isStaging($0.key) && $0.value.modifiedSeconds < staleBefore }
            .prefix(Self.collectionLimit)
        for (name, state) in staging {
            try directories.revisions.remove(name, state: state)
        }
        try directories.revisions.sync()
        let orphans = objects.filter {
            !reachable.contains($0.key) && (formerlyReferenced.contains($0.key) || $0.value.modifiedSeconds < staleBefore)
        }
        for (hash, state) in orphans.prefix(Self.collectionLimit - staging.count) {
            try directories.objects.remove(hash, state: state)
            Self.verifiedObjects.removeObject(forKey: verificationKey(hash))
        }
        try directories.objects.sync()
        return !incomplete.isEmpty
    }
}
