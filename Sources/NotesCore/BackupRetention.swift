import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

public struct BackupRetentionEntry: Equatable, Sendable {
    public let name: String
    public let date: Date
    public let byteCount: Int64

    public init(name: String, date: Date, byteCount: Int64) {
        self.name = name
        self.date = date
        self.byteCount = byteCount
    }
}

fileprivate enum BackupTier: String, CaseIterable {
    case recent = ""
    case daily = "Daily"
    case monthly = "Monthly"
}

fileprivate struct BackupSlot: Hashable {
    let tier: BackupTier
    let name: String
}

/// Completed UTC periods are finalized on the next backup request. The budget
/// counts full archive lengths, even if the provider shares physical blocks.
public struct BackupRetentionPolicy: Sendable {
    public let recentCount: Int
    public let dailyDays: Int
    public let monthlyMonths: Int
    public let maximumBytes: Int64

    public init(recentCount: Int = 20, dailyDays: Int = 10, monthlyMonths: Int = 12,
                maximumBytes: Int64 = 500 * 1024 * 1024) {
        self.recentCount = max(2, min(2048, recentCount))
        self.dailyDays = max(0, min(366, dailyDays))
        self.monthlyMonths = max(0, min(120, monthlyMonths))
        self.maximumBytes = max(0, maximumBytes)
    }

    public func retainedNames(in entries: [BackupRetentionEntry], now: Date) -> Set<String> {
        Set(plan(recent: entries, history: entries, blocked: [], now: now).map(\.name))
    }

    fileprivate func plan(recent: [BackupRetentionEntry], history: [BackupRetentionEntry],
                          blocked: Set<BackupSlot>, now: Date) -> [BackupSlot] {
        guard Self.supportedDate(now) else { return [] }
        func ordered(_ entries: [BackupRetentionEntry]) -> [BackupRetentionEntry] {
            var names = Set<String>()
            return entries.filter {
                !$0.name.isEmpty && Self.supportedDate($0.date) && $0.byteCount >= 0
            }.sorted {
                $0.date == $1.date ? $0.name > $1.name : $0.date > $1.date
            }.filter { names.insert($0.name).inserted }
        }
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let all = ordered(history)
        func representatives(_ tier: BackupTier, component: Calendar.Component, count: Int) -> [BackupRetentionEntry] {
            guard count > 0, let end = calendar.dateInterval(of: component, for: now)?.start,
                  let start = calendar.date(byAdding: component, value: -count, to: end) else { return [] }
            var periods = Set<Date>()
            return all.filter { entry in
                guard entry.date >= start && entry.date < end,
                      !blocked.contains(BackupSlot(tier: tier, name: entry.name)),
                      let period = calendar.dateInterval(of: component, for: entry.date)?.start else { return false }
                return periods.insert(period).inserted
            }
        }
        var result: [BackupSlot] = []
        var remaining = maximumBytes
        func reserve(_ entry: BackupRetentionEntry, _ tier: BackupTier, protected: Bool = false) {
            guard protected || entry.byteCount <= remaining else { return }
            result.append(BackupSlot(tier: tier, name: entry.name))
            remaining -= min(remaining, entry.byteCount)
        }
        let recents = ordered(recent).prefix(recentCount)
        for entry in recents.prefix(2) { reserve(entry, .recent, protected: true) }
        for entry in representatives(.monthly, component: .month, count: monthlyMonths) { reserve(entry, .monthly) }
        for entry in representatives(.daily, component: .day, count: dailyDays) { reserve(entry, .daily) }
        for entry in recents.dropFirst(2) { reserve(entry, .recent) }
        return result
    }

    static func addingBytes(_ lhs: Int64, _ rhs: Int64) -> Int64 {
        let result = lhs.addingReportingOverflow(rhs)
        return result.overflow ? .max : result.partialValue
    }

    static func supportedDate(_ date: Date) -> Bool {
        let seconds = date.timeIntervalSince1970
        return seconds.isFinite && seconds >= -62_135_596_800 && seconds < 253_402_300_799
    }
}

public struct ManagedBackupResult: Sendable {
    public let url: URL
    public let didWrite: Bool
    public let removedCount: Int
    public let retainedCount: Int
    public let retainedBytes: Int64
    public let cleanupWarning: String?
}

public enum ManagedBackupError: Error, LocalizedError {
    case unsafeDirectory
    case changedFile
    case verificationFailed
    case workLimit
    case historyInspectionLimit

    public var errorDescription: String? {
        switch self {
        case .unsafeDirectory: "The backup location must use real folders, not symbolic links."
        case .changedFile: "A backup changed while it was being checked. Its contents were kept."
        case .verificationFailed: "The newly written backup could not be verified. Earlier backups were kept."
        case .workLimit: "Backup cleanup reached its safety limit. Some older files were kept."
        case .historyInspectionLimit: "This backup folder has too many entries to inspect. Choose another backup folder or export a backup."
        }
    }
}

/// Complete, portable archives owned by one local library installation. Legacy
/// archives, exports and other owners never participate in automatic cleanup.
public enum ManagedBackupWriter {
    public static func directory(in folder: URL, ownerID: UUID) -> URL {
        folder.appendingPathComponent("iNotes Backups", isDirectory: true)
            .appendingPathComponent("Automatic-\(ownerID.uuidString)", isDirectory: true)
    }

    public static func write(_ data: Data, to folder: URL, ownerID: UUID,
                             date: Date = Date(), id: UUID = UUID()) throws -> ManagedBackupResult {
        try write(data, to: folder, ownerID: ownerID, date: date, id: id,
                  policy: BackupRetentionPolicy(), afterWriteBeforeVerification: nil, beforeRemove: nil)
    }

    // Hooks exercise real filesystem failure boundaries using temporary folders.
    static func write(_ data: Data, to folder: URL, ownerID: UUID,
                      date: Date = Date(), id: UUID = UUID(), policy: BackupRetentionPolicy,
                      inspectionLimit: Int = 2_048,
                      afterWriteBeforeVerification: ((URL) throws -> Void)?,
                      beforeRemove: ((URL) throws -> Void)?) throws -> ManagedBackupResult {
        _ = try LibraryArchive.decode(data)
        guard BackupRetentionPolicy.supportedDate(date), folder.isFileURL else {
            throw LibraryError.invalidData("The backup date or folder is invalid.")
        }
        var result: Result<ManagedBackupResult, Error>?
        let operation: (URL) -> Void = { coordinatedFolder in
            result = Result {
                let access = try BackupDirectoryAccess(folder: coordinatedFolder, ownerID: ownerID)
                // Allow a one-day clock rollback and a second for rapid writes.
                // The grace period applies to filename ordering only.
                let latestHistoryDate = date.addingTimeInterval(86_401)
                let scan = try access.scan(noLaterThan: latestHistoryDate, limit: inspectionLimit)
                var directories: [BackupTier: BackupDirectoryAccess] = [.recent: access]
                var warning = scan.warning
                var files: [BackupSlot: BackupRecord] = [:]
                func register(_ records: [BackupRecord], in tier: BackupTier) {
                    for record in records { files[BackupSlot(tier: tier, name: record.entry.name)] = record }
                }
                register(scan.records, in: .recent)
                for tier in [BackupTier.daily, .monthly] {
                    if let child = try access.child(tier, create: false) {
                        directories[tier] = child
                        let history = try child.scan(noLaterThan: latestHistoryDate, limit: inspectionLimit)
                        register(history.records, in: tier)
                        warning = history.warning ?? warning
                    }
                }
                var canPrune = true
                let records = scan.records
                var invalid = Set<BackupSlot>()
                var current: BackupRecord?
                var didWrite = true

                // Compare only the newest recognized file. If it is damaged,
                // write a fresh copy instead of falling back to an older match.
                if let newest = records.first {
                    do {
                        let existing = try access.read(newest)
                        if existing == data {
                            BackupVerification.remember(newest)
                            current = newest
                            didWrite = false
                        } else {
                            _ = try LibraryArchive.decode(existing)
                            BackupVerification.remember(newest)
                        }
                    } catch {
                        invalid.insert(BackupSlot(tier: .recent, name: newest.entry.name))
                        warning = "Some existing backup files could not be verified and were kept."
                    }
                }
                if current == nil {
                    // Keep a strict ordering for rapid manual requests and a
                    // backwards-moving clock. Ten milliseconds also survives
                    // the formatter's millisecond precision and Date rounding.
                    let nextStamp = max(date, records.first?.entry.date.addingTimeInterval(0.01) ?? date)
                    // Leave room for the filename formatter's rounding. If
                    // ordering cannot advance safely, save without pruning.
                    let canAdvance = nextStamp.addingTimeInterval(0.001) <= latestHistoryDate
                        && BackupRetentionPolicy.supportedDate(nextStamp)
                    let stamp = canAdvance ? nextStamp : date
                    if !canAdvance {
                        canPrune = false
                        warning = "Backup saved. Cleanup paused because existing backup timestamps are ahead of this device."
                    }
                    let name = try BackupRecord.fileName(date: stamp, id: id)
                    try access.atomicWrite(data, named: name)
                    let url = access.url.appendingPathComponent(name)
                    try afterWriteBeforeVerification?(url)
                    let written = try access.record(named: name)
                    guard let written, try access.read(written) == data else {
                        throw ManagedBackupError.verificationFailed
                    }
                    BackupVerification.remember(written)
                    current = written
                    register([written], in: .recent)
                }
                guard let current else { throw ManagedBackupError.verificationFailed }
                var removed = 0
                let verificationBudget = BackupReadBudget()
                let deletionBudget = BackupReadBudget()
                func validate(_ record: BackupRecord, in directory: BackupDirectoryAccess, budget: BackupReadBudget) throws {
                    if !BackupVerification.contains(record) {
                        _ = try LibraryArchive.decode(directory.read(record, budget: budget))
                        BackupVerification.remember(record)
                    }
                }
                if canPrune {
                    do {
                        while true {
                            let usable = files.filter { !invalid.contains($0.key) }
                            let recent = usable.compactMap { $0.key.tier == .recent ? $0.value.entry : nil }
                            let selected = policy.plan(recent: recent, history: usable.values.map(\.entry),
                                                       blocked: invalid, now: date)
                            let keep = Set(selected)
                            let obsolete = files.keys.filter { !keep.contains($0) && !invalid.contains($0) }
                            if obsolete.isEmpty && selected.allSatisfy({ files[$0] != nil }) { break }
                            var recalculate = false
                            for slot in selected {
                                // Prefer the copy already in the intended folder. Backfill from
                                // existing history when upgrading or returning after a quiet period.
                                let sources = BackupTier.allCases.map { BackupSlot(tier: $0, name: slot.name) }
                                let sourceSlot = usable[slot] == nil ? sources.first { usable[$0] != nil } : slot
                                guard let source = sourceSlot, let record = usable[source],
                                      let directory = directories[source.tier] else {
                                    throw ManagedBackupError.changedFile
                                }
                                do { try validate(record, in: directory, budget: verificationBudget) }
                                catch ManagedBackupError.workLimit { throw ManagedBackupError.workLimit }
                                catch {
                                    invalid.insert(source)
                                    warning = "Some existing backup files could not be verified and were kept."
                                    recalculate = true
                                    break
                                }
                                if files[slot] == nil {
                                    if directories[slot.tier] == nil {
                                        directories[slot.tier] = try access.child(slot.tier, create: true)
                                    }
                                    guard let destination = directories[slot.tier] else { throw ManagedBackupError.unsafeDirectory }
                                    let copy = try destination.archive(record, from: directory)
                                    files[slot] = copy
                                    BackupVerification.remember(copy)
                                }
                            }
                            if recalculate { continue }
                            for slot in obsolete.sorted(by: { $0.name < $1.name }) {
                                guard let record = files[slot], let directory = directories[slot.tier] else { continue }
                                try beforeRemove?(record.url)
                                for keeper in selected {
                                    guard let saved = files[keeper], let dir = directories[keeper.tier] else {
                                        throw ManagedBackupError.changedFile
                                    }
                                    try dir.verifyDirectories()
                                    guard try dir.record(named: keeper.name)?.state == saved.state else {
                                        throw ManagedBackupError.changedFile
                                    }
                                }
                                do {
                                    _ = try LibraryArchive.decode(directory.read(record, budget: deletionBudget))
                                    try directory.remove(record)
                                    files.removeValue(forKey: slot)
                                    removed += 1
                                } catch ManagedBackupError.workLimit { throw ManagedBackupError.workLimit }
                                catch { warning = "Backup saved, but some older files could not be safely removed." }
                            }
                            break
                        }
                    } catch {
                        warning = "Backup saved. Cleanup paused: \(error.localizedDescription)"
                    }
                }
                let remaining = Array(files.values)
                if remaining.reduce(Int64(0), { BackupRetentionPolicy.addingBytes($0, $1.entry.byteCount) }) > policy.maximumBytes {
                    warning = (warning.map { $0 + " " } ?? "") + "This managed history is above its storage target."
                }
                try access.verifyDirectories()
                return makeResult(current: current, didWrite: didWrite, removed: removed,
                                  records: remaining, warning: warning)
            }
        }
        #if os(macOS) || os(iOS)
        let coordinator = NSFileCoordinator(filePresenter: nil)
        var coordinationError: NSError?
        coordinator.coordinate(writingItemAt: folder, options: .forMerging,
                               error: &coordinationError, byAccessor: operation)
        if let coordinationError { throw coordinationError }
        #else
        operation(folder)
        #endif
        guard let result else { throw BackupArchiveError.folderUnavailable }
        return try result.get()
    }

    private static func makeResult(current: BackupRecord, didWrite: Bool, removed: Int,
                                   records: [BackupRecord], warning: String?) -> ManagedBackupResult {
        ManagedBackupResult(url: current.url, didWrite: didWrite, removedCount: removed,
                            retainedCount: records.count,
                            retainedBytes: records.reduce(Int64(0)) { BackupRetentionPolicy.addingBytes($0, $1.entry.byteCount) },
                            cleanupWarning: warning)
    }
}

struct BackupFileState: Equatable {
    let device: UInt64
    let inode: UInt64
    let size: Int64
    let modifiedSeconds: Int64
    let modifiedNanoseconds: Int64
    let changedSeconds: Int64
    let changedNanoseconds: Int64

    init(_ value: stat) {
        device = UInt64(bitPattern: Int64(value.st_dev))
        inode = UInt64(value.st_ino)
        size = Int64(value.st_size)
        #if canImport(Darwin)
        modifiedSeconds = Int64(value.st_mtimespec.tv_sec)
        modifiedNanoseconds = Int64(value.st_mtimespec.tv_nsec)
        changedSeconds = Int64(value.st_ctimespec.tv_sec)
        changedNanoseconds = Int64(value.st_ctimespec.tv_nsec)
        #else
        modifiedSeconds = Int64(value.st_mtim.tv_sec)
        modifiedNanoseconds = Int64(value.st_mtim.tv_nsec)
        changedSeconds = Int64(value.st_ctim.tv_sec)
        changedNanoseconds = Int64(value.st_ctim.tv_nsec)
        #endif
    }
}

/// Cache successful decodes in memory. Every scan obtains a fresh no-follow
/// identity including ctime, and removals recheck every selected recovery file.
private final class BackupVerification {
    let state: BackupFileState
    init(_ state: BackupFileState) { self.state = state }
    private static let cache: NSCache<NSURL, BackupVerification> = {
        let cache = NSCache<NSURL, BackupVerification>()
        cache.countLimit = 256
        return cache
    }()
    static func contains(_ record: BackupRecord) -> Bool {
        cache.object(forKey: record.url as NSURL)?.state == record.state
    }
    static func remember(_ record: BackupRecord) {
        cache.setObject(BackupVerification(record.state), forKey: record.url as NSURL)
    }
}

private struct BackupRecord {
    let entry: BackupRetentionEntry
    let state: BackupFileState
    let url: URL

    static func newestFirst(_ lhs: BackupRecord, _ rhs: BackupRecord) -> Bool {
        lhs.entry.date == rhs.entry.date ? lhs.entry.name > rhs.entry.name : lhs.entry.date > rhs.entry.date
    }

    static func fileName(date: Date, id: UUID) throws -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let stamp = formatter.string(from: date).replacingOccurrences(of: ":", with: "-")
        let name = "iNotes-\(stamp)-\(id.uuidString).inotes"
        guard self.date(in: name) != nil else { throw LibraryError.invalidData("The backup date is invalid.") }
        return name
    }

    static func date(in name: String) -> Date? {
        guard (name.utf8.count == 71 || name.utf8.count == 75),
              name.utf8.allSatisfy({ $0 >= 32 && $0 <= 126 }),
              name.hasPrefix("iNotes-"), name.hasSuffix(".inotes") else { return nil }
        let stem = String(name.dropFirst(7).dropLast(7))
        let stampCount = name.utf8.count == 75 ? 24 : 20
        let stamp = String(stem.prefix(stampCount))
        let idText = String(stem.suffix(36))
        guard stem[stem.index(stem.startIndex, offsetBy: stampCount)] == "-",
              let id = UUID(uuidString: idText), id.uuidString == idText else { return nil }
        // Exact round trip rejects alternate spellings and path fragments.
        let source = String(stamp.prefix(11)) + stamp.dropFirst(11).replacingOccurrences(of: "-", with: ":")
        let formatter = ISO8601DateFormatter()
        if stampCount == 24 { formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds] }
        guard let date = formatter.date(from: source),
              formatter.string(from: date).replacingOccurrences(of: ":", with: "-") == stamp else { return nil }
        return date
    }
}

private final class BackupReadBudget {
    private var remainingBytes = 512 * 1024 * 1024
    private var remainingFiles = 128
    private(set) var exhausted = false

    func reserve(_ bytes: Int64) throws {
        guard bytes >= 0, bytes <= Int64(remainingBytes), remainingFiles > 0 else {
            exhausted = true
            throw ManagedBackupError.workLimit
        }
        remainingBytes -= Int(bytes)
        remainingFiles -= 1
    }
}

/// Hold the actual directories open throughout the coordinated transaction.
/// Relative no-follow operations cannot traverse a substituted owner directory.
private final class BackupDirectoryAccess {
    let url: URL
    private let descriptor: Int32
    private let folder: URL
    private let ownerName: String
    private let rootIdentity: Identity
    private let backupsIdentity: Identity
    private let ownerIdentity: Identity

    private var parent: BackupDirectoryAccess?
    private var tier: BackupTier?

    private struct Identity: Equatable {
        let device: UInt64
        let inode: UInt64
    }

    init(folder: URL, ownerID: UUID) throws {
        let root = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard root >= 0 else { throw ManagedBackupError.unsafeDirectory }
        defer { close(root) }
        self.folder = folder
        rootIdentity = try Self.identity(of: root)
        let backups = try Self.openDirectory("iNotes Backups", under: root)
        defer { close(backups) }
        backupsIdentity = try Self.identity(of: backups)
        ownerName = "Automatic-\(ownerID.uuidString)"
        let owner = try Self.openDirectory(ownerName, under: backups)
        do { ownerIdentity = try Self.identity(of: owner) }
        catch { close(owner); throw error }
        descriptor = owner
        url = ManagedBackupWriter.directory(in: folder, ownerID: ownerID)
    }

    private init(parent: BackupDirectoryAccess, tier: BackupTier, fd: Int32) throws {
        self.parent = parent
        self.tier = tier
        descriptor = fd
        folder = parent.folder
        ownerName = parent.ownerName
        rootIdentity = parent.rootIdentity
        backupsIdentity = parent.backupsIdentity
        ownerIdentity = try Self.identity(of: fd)
        url = parent.url.appendingPathComponent(tier.rawValue, isDirectory: true)
    }

    func child(_ tier: BackupTier, create: Bool) throws -> BackupDirectoryAccess? {
        try verifyDirectories()
        let fd: Int32
        if create {
            fd = try Self.openDirectory(tier.rawValue, under: descriptor)
        } else {
            fd = openat(descriptor, tier.rawValue, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            if fd < 0 && errno == ENOENT { return nil }
            guard fd >= 0 else { throw ManagedBackupError.unsafeDirectory }
        }
        do { return try BackupDirectoryAccess(parent: self, tier: tier, fd: fd) }
        catch { close(fd); throw error }
    }

    deinit { close(descriptor) }

    private static func openDirectory(_ name: String, under parent: Int32) throws -> Int32 {
        if mkdirat(parent, name, mode_t(0o700)) != 0 && errno != EEXIST { throw failure() }
        let child = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard child >= 0 else { throw ManagedBackupError.unsafeDirectory }
        return child
    }

    private static func identity(of file: Int32) throws -> Identity {
        var value = stat()
        guard fstat(file, &value) == 0 else { throw failure() }
        guard value.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR) else { throw ManagedBackupError.unsafeDirectory }
        return Identity(device: UInt64(bitPattern: Int64(value.st_dev)), inode: UInt64(value.st_ino))
    }

    func verifyDirectories() throws {
        if let parent, let tier {
            try parent.verifyDirectories()
            let fd = openat(parent.descriptor, tier.rawValue, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw ManagedBackupError.unsafeDirectory }
            defer { close(fd) }
            guard try Self.identity(of: fd) == ownerIdentity else { throw ManagedBackupError.changedFile }
            return
        }
        let root = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard root >= 0 else { throw ManagedBackupError.unsafeDirectory }
        defer { close(root) }
        guard try Self.identity(of: root) == rootIdentity else { throw ManagedBackupError.changedFile }
        let backups = openat(root, "iNotes Backups", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard backups >= 0 else { throw ManagedBackupError.unsafeDirectory }
        defer { close(backups) }
        guard try Self.identity(of: backups) == backupsIdentity else { throw ManagedBackupError.changedFile }
        let owner = openat(backups, ownerName, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard owner >= 0 else { throw ManagedBackupError.unsafeDirectory }
        defer { close(owner) }
        guard try Self.identity(of: owner) == ownerIdentity else { throw ManagedBackupError.changedFile }
    }

    func scan(noLaterThan latestHistoryDate: Date, limit: Int) throws -> (records: [BackupRecord], warning: String?) {
        try verifyDirectories()
        let copy = dup(descriptor)
        guard copy >= 0 else { throw Self.failure() }
        guard let stream = fdopendir(copy) else { close(copy); throw Self.failure() }
        defer { closedir(stream) }
        var records: [BackupRecord] = []
        var count = 0
        var warning: String?
        while true {
            errno = 0
            guard let item = readdir(stream) else {
                if errno != 0 { throw Self.failure() }
                break
            }
            let name = withUnsafePointer(to: &item.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
            }
            guard name != "." && name != ".." else { continue }
            if tier == nil && (name == BackupTier.daily.rawValue || name == BackupTier.monthly.rawValue) { continue }
            count += 1
            // A partial listing cannot establish the newest copy. Appending an
            // archive on every retry would keep growing this folder.
            guard count <= limit else { throw ManagedBackupError.historyInspectionLimit }
            do {
                if let record = try record(named: name) {
                    if record.entry.date <= latestHistoryDate, BackupRetentionPolicy.supportedDate(record.entry.date) {
                        records.append(record)
                    } else {
                        warning = "Backups with timestamps too far ahead of this device were kept outside the automatic backup policy."
                    }
                } else { warning = "Unrecognized files were kept outside the automatic backup policy." }
            } catch { warning = "Some existing backup files could not be inspected and were kept." }
        }
        try verifyDirectories()
        return (records.sorted(by: BackupRecord.newestFirst), warning)
    }

    func record(named name: String) throws -> BackupRecord? {
        guard let date = BackupRecord.date(in: name) else { return nil }
        var value = stat()
        guard fstatat(descriptor, name, &value, AT_SYMLINK_NOFOLLOW) == 0 else { throw Self.failure() }
        guard value.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG), value.st_size >= 0 else { return nil }
        return BackupRecord(entry: BackupRetentionEntry(name: name, date: date, byteCount: Int64(value.st_size)),
                            state: BackupFileState(value), url: url.appendingPathComponent(name))
    }

    func read(_ record: BackupRecord, budget: BackupReadBudget? = nil) throws -> Data {
        try verifyDirectories()
        let file = openat(descriptor, record.entry.name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard file >= 0 else { throw Self.failure() }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        defer { try? handle.close() }
        var before = stat()
        guard fstat(file, &before) == 0 else { throw Self.failure() }
        guard before.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              BackupFileState(before) == record.state else { throw ManagedBackupError.changedFile }
        guard before.st_size <= Int64(LibraryArchive.maximumBytes) else { throw LibraryError.tooLarge }
        try budget?.reserve(Int64(before.st_size))
        let maximumBytes = Int(before.st_size)
        var data = Data()
        while true {
            let remaining = maximumBytes - data.count
            let requested = remaining >= 64 * 1024 ? 64 * 1024 : remaining + 1
            guard let chunk = try handle.read(upToCount: requested), !chunk.isEmpty else { break }
            guard chunk.count <= remaining else { throw ManagedBackupError.changedFile }
            data.append(chunk)
        }
        var after = stat()
        guard fstat(file, &after) == 0 else { throw Self.failure() }
        guard BackupFileState(after) == record.state, Int64(data.count) == record.entry.byteCount,
              try self.record(named: record.entry.name)?.state == record.state else {
            throw ManagedBackupError.changedFile
        }
        try verifyDirectories()
        return data
    }

    /// Calendar copies are created once per completed period. APFS clones
    /// share the payload blocks. Providers without cloning get one atomic copy.
    func archive(_ source: BackupRecord, from directory: BackupDirectoryAccess) throws -> BackupRecord {
        let name = source.entry.name
        let bytes = try directory.read(source)
        try verifyDirectories()
        #if canImport(Darwin)
        if clonefileat(directory.descriptor, name, descriptor, name, UInt32(CLONE_NOFOLLOW)) != 0 {
            guard errno == ENOTSUP || errno == EXDEV || errno == ENOSYS || errno == EINVAL else { throw Self.failure() }
            try atomicWrite(bytes, named: name)
        }
        #else
        try atomicWrite(bytes, named: name)
        #endif
        guard let copy = try record(named: name), try read(copy) == bytes,
              try directory.record(named: name)?.state == source.state else { throw ManagedBackupError.verificationFailed }
        return copy
    }

    func atomicWrite(_ data: Data, named name: String) throws {
        let temporary = ".writing-\(UUID().uuidString)"
        let file = openat(descriptor, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard file >= 0 else { throw Self.failure() }
        defer { unlinkat(descriptor, temporary, 0) }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        defer { try? handle.close() }
        try handle.write(contentsOf: data)
        try handle.synchronize()
        try verifyDirectories()
        #if canImport(Darwin)
        guard renameatx_np(descriptor, temporary, descriptor, name, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EEXIST { throw BackupArchiveError.alreadyExists }
            throw Self.failure()
        }
        #else
        // POSIX link publishes a complete file without replacing an existing name.
        guard linkat(descriptor, temporary, descriptor, name, 0) == 0 else {
            if errno == EEXIST { throw BackupArchiveError.alreadyExists }
            throw Self.failure()
        }
        #endif
    }

    func remove(_ record: BackupRecord) throws {
        try verifyDirectories()
        guard try self.record(named: record.entry.name)?.state == record.state else {
            throw ManagedBackupError.changedFile
        }
        guard unlinkat(descriptor, record.entry.name, 0) == 0 else { throw Self.failure() }
    }

    private static func failure() -> POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
