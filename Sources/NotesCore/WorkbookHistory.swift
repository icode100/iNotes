import Foundation

/// An independently recoverable version store per workbook. A destination's
/// stores share one budget for each local library owner.
public struct WorkbookHistory: Sendable {
    public let directory: URL
    public let policy: BackupRetentionPolicy

    public init(destination: URL, ownerID: UUID, policy: BackupRetentionPolicy = .init()) {
        directory = destination.appendingPathComponent("iNotes Workbook History", isDirectory: true)
            .appendingPathComponent(ownerID.uuidString, isDirectory: true)
        self.policy = policy
    }

    public struct Batch: Sendable {
        public let publishedCount: Int
        public let savedCount: Int
        public let managedBytes: Int64
        public let cleanupWarning: String?
    }

    public struct SavedWorkbook: Identifiable, Sendable {
        public let id: UUID
        public let title: String?
        public let lastVersion: Date
    }

    /// Includes saved workbooks absent from the current library.
    public func savedWorkbooks() throws -> [SavedWorkbook] {
        let root: VersionStoreDirectory
        do { root = try VersionStoreDirectory(destination: directory) }
        catch let error as POSIXError where error.code == .ENOENT { return [] }
        var result: [SavedWorkbook] = []
        for name in try root.names(limit: 2_048) where name.hasPrefix("VersionStore-") {
            guard let id = UUID(uuidString: String(name.dropFirst("VersionStore-".count))),
                  let summary = try? store(for: id, capacity: policy.maximumBytes).latestSummary() else { continue }
            result.append(SavedWorkbook(id: id, title: summary.title, lastVersion: summary.date))
        }
        return result.sorted { $0.lastVersion > $1.lastVersion }
    }

    public func revisions(for workbook: UUID) throws -> [VersionStoreRevision] {
        do { return try store(for: workbook, capacity: policy.maximumBytes).revisions() }
        catch let error as POSIXError where error.code == .ENOENT { return [] }
    }

    public func usage(for workbook: UUID) throws -> VersionStoreUsage {
        do { return try store(for: workbook, capacity: policy.maximumBytes).usage() }
        catch let error as POSIXError where error.code == .ENOENT { return VersionStoreUsage(bytes: 0, fileCount: 0) }
    }

    /// Includes histories of removed workbooks. Inspect file sizes only.
    public func managedBytes() throws -> Int64 {
        let root: VersionStoreDirectory
        do { root = try VersionStoreDirectory(destination: directory) }
        catch let error as POSIXError where error.code == .ENOENT { return 0 }
        var total: Int64 = 0
        for name in try root.names(limit: 2_048) where name.hasPrefix("VersionStore-") {
            guard let id = UUID(uuidString: String(name.dropFirst("VersionStore-".count))) else { continue }
            total = BackupRetentionPolicy.addingBytes(total, try usage(for: id).bytes)
        }
        return total
    }

    public func restore(_ revision: String, of workbook: UUID) throws -> NoteLibrary {
        let library = try store(for: workbook, capacity: policy.maximumBytes).restore(revision)
        guard library.nodes.filter({ $0.kind == .workbook }).map(\.id) == [workbook] else {
            throw VersionStoreError.invalidRevision
        }
        return library
    }

    /// The supplied bytes must already represent a durable local save. A manual
    /// export remains a separate portable .inotes file.
    public func record(_ archive: Data, workbooks requested: Set<UUID>? = nil,
                       at date: Date = Date(), cancelled: () -> Bool = { false }) throws -> Batch {
        try recordValidated(LibraryArchive.decode(archive), workbooks: requested, at: date, cancelled: cancelled)
    }

    /// Use an immutable snapshot of the latest completed local save. Splitting
    /// the library into workbooks must not require a portable archive first.
    public func record(library: NoteLibrary, workbooks requested: Set<UUID>? = nil,
                       at date: Date = Date(), cancelled: () -> Bool = { false }) throws -> Batch {
        try library.validate()
        return try recordValidated(library, workbooks: requested, at: date, cancelled: cancelled)
    }

    private func recordValidated(_ library: NoteLibrary, workbooks requested: Set<UUID>?,
                                 at date: Date, cancelled: () -> Bool) throws -> Batch {
        let snapshots = library.workbookSnapshots(among: requested)
        // A library-level lock serializes budget accounting with every other
        // writer for this owner's history at this destination.
        let base = try VersionStoreDirectory(destination: directory.deletingLastPathComponent().deletingLastPathComponent())
        let history = try VersionStoreDirectory(name: directory.deletingLastPathComponent().lastPathComponent,
                                                under: base, create: true)
        let owner = try VersionStoreDirectory(name: directory.lastPathComponent, under: history, create: true)
        return try owner.locked(create: true) {
            var volumes: [UUID: Int64] = [:]
            var warnings: [String] = []
            for name in try owner.names(limit: 2_048) where name.hasPrefix("VersionStore-") {
                guard let id = UUID(uuidString: String(name.dropFirst("VersionStore-".count))) else { continue }
                do { volumes[id] = try usage(for: id).bytes }
                catch { warnings.append("A workbook’s managed history could not be measured.") }
            }
            func total(excluding id: UUID? = nil) -> Int64 {
                volumes.reduce(0) { total, item in
                    item.key == id ? total : BackupRetentionPolicy.addingBytes(total, item.value)
                }
            }
            var publishedCount = 0
            for (id, snapshot) in snapshots {
                guard !cancelled() else { throw CancellationError() }
                let capacity = max(0, policy.maximumBytes - total(excluding: id))
                let version = try store(for: id, capacity: capacity).save(validated: snapshot, at: date)
                if let measured = version.usage { volumes[id] = measured.bytes }
                else { warnings.append("A workbook’s managed history could not be measured.") }
                if version.didPublish { publishedCount += 1 }
                if let warning = version.cleanupWarning, version.usage?.bytes ?? 0 <= capacity {
                    warnings.append(warning)
                }
            }
            if total() > policy.maximumBytes {
                // Each store retains both newest verified revisions even under
                // destination-wide pressure. Reclaim from larger stores first.
                for (id, size) in volumes.sorted(by: { $0.value > $1.value }) {
                    let overflow = total() - policy.maximumBytes
                    guard overflow > 0 else { break }
                    guard !cancelled() else { throw CancellationError() }
                    do { volumes[id] = try store(for: id, capacity: max(0, size - overflow)).trim(at: date).bytes }
                    catch { warnings.append("Some workbook history could not be cleaned up.") }
                }
            }
            let bytes = total()
            if bytes > policy.maximumBytes {
                warnings.append("Managed history exceeds its destination target. Pre-upgrade versions, the two newest verified versions per workbook and unavailable files are protected.")
            }
            return Batch(publishedCount: publishedCount, savedCount: snapshots.count, managedBytes: bytes,
                         cleanupWarning: warnings.isEmpty ? nil : warnings.reduce(into: [String]()) {
                            if !$0.contains($1) { $0.append($1) }
                         }.joined(separator: " "))
        }
    }

    private func store(for workbook: UUID, capacity: Int64) -> VersionStore {
        VersionStore(destination: directory, ownerID: workbook,
                     policy: BackupRetentionPolicy(recentCount: policy.recentCount, dailyDays: policy.dailyDays,
                                                   monthlyMonths: policy.monthlyMonths, maximumBytes: capacity))
    }
}
