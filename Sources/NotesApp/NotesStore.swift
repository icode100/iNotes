import SwiftUI
import NotesCore
import Darwin
#if os(macOS)
import AppKit
#endif

enum NotesCacheDirectory {
    static var libraryOverride: URL? {
        #if INOTES_STORAGE_QA
        // A QA executable must never fall back to the installed library or caches.
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #if INOTES_RESIZE_QA
        let expected = support.appendingPathComponent("iNotes Text Box Resize QA 1", isDirectory: true)
        let identifier = "io.inotes.qa.textboxresize1"
        #elseif INOTES_MARKDOWN_QA
        let expected = support.appendingPathComponent("iNotes Markdown QA 3", isDirectory: true)
        let identifier = "io.inotes.qa.markdown201b3"
        #else
        let expected = support.appendingPathComponent("iNotes Storage QA 1", isDirectory: true)
        let identifier = "io.inotes.qa.workbook-storage1"
        #endif
        guard Bundle.main.bundleIdentifier == identifier,
              let path = Bundle.main.object(forInfoDictionaryKey: "INotesQADataDirectory") as? String,
              URL(fileURLWithPath: path).standardizedFileURL.path == expected.standardizedFileURL.path,
              expected.resolvingSymlinksInPath().path == expected.standardizedFileURL.path else {
            fatalError("The Storage QA data folder is missing or unsafe.")
        }
        return expected
        #else
        return ProcessInfo.processInfo.environment["INOTES_DATA_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        #endif
    }

    static func root(libraryOverride: URL? = nil) -> URL {
        let override = libraryOverride ?? Self.libraryOverride
        let caches = override?.appendingPathComponent("Caches", isDirectory: true)
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("iNotes", isDirectory: true)
    }
}

struct WorkbookStorageUsage: Sendable {
    struct Item: Identifiable, Sendable {
        let id: UUID
        let name: String
        let bytes: Int64
        let inTrash: Bool
    }
    var workbooks: [Item] = []
    var liveBytes: Int64 = 0
    var available: Int64?
    var lowSpace: Bool { available.map { $0 < 512 * 1024 * 1024 } ?? false }
}

enum LibraryFilter: String, CaseIterable { case all = "All pages", favorites = "Favorites", trash = "Trash" }

/// All index commits run on one serial queue. Backup workers receive only
/// immutable, successfully committed snapshots, sharing unchanged storage.
private final class LocalLibraryWriter: @unchecked Sendable {
    let queue = DispatchQueue(label: "io.inotes.local-save", qos: .utility)
    private let repository: WorkbookRepository
    private var lastResult: (id: UUID, value: Result<Void, Error>)?
    private let archiveLock = NSLock()
    private var durable: NoteLibrary?
    private var usage = WorkbookStorageUsage()
    var storageUsage: WorkbookStorageUsage { archiveLock.withLock { usage } }

    init(url: URL) { repository = WorkbookRepository(url: url) }
    var indexURL: URL { repository.indexURL }

    func load() throws -> NoteLibrary? {
        try queue.sync {
            let library = try repository.load()
            updateSnapshot(library)
            return library
        }
    }

    func durableSnapshot() throws -> NoteLibrary {
        try archiveLock.withLock {
            guard let durable else { throw RepositoryError.recoveryRequired }
            return durable
        }
    }

    func hasBackup() -> Bool { queue.sync { (try? repository.recoverBackup()) != nil } }
    func restore() throws -> NoteLibrary {
        try queue.sync {
            let library = try repository.restoreFromBackup()
            updateSnapshot(library)
            return library
        }
    }

    func save(_ snapshot: NoteLibrary) throws {
        try queue.sync {
            try repository.save(snapshot)
            updateSnapshot(snapshot)
        }
    }

    private func updateSnapshot(_ snapshot: NoteLibrary?) {
        let sizes = repository.liveBytesByWorkbook
        let workbooks = snapshot?.nodes.compactMap { node -> WorkbookStorageUsage.Item? in
            guard node.kind == .workbook, let bytes = sizes[node.id] else { return nil }
            return .init(id: node.id, name: node.displayTitle, bytes: bytes, inTrash: node.isTrashed)
        }.sorted { $0.bytes > $1.bytes } ?? []
        let space = try? indexURL.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityKey])
        let measured = WorkbookStorageUsage(workbooks: workbooks, liveBytes: repository.liveBytes,
                                            available: space?.volumeAvailableCapacity.map(Int64.init))
        archiveLock.withLock {
            durable = snapshot
            usage = measured
        }
    }

    func autosave(_ snapshot: NoteLibrary, id: UUID, completion: @escaping @MainActor @Sendable (Result<Void, Error>) -> Void) {
        queue.async { [self] in
            let result = Result {
                try repository.save(snapshot)
                updateSnapshot(snapshot)
            }
            lastResult = (id, result)
            DispatchQueue.main.async { completion(result) }
        }
    }

    func completedResult(for id: UUID) -> Result<Void, Error> {
        queue.sync {
            guard let lastResult, lastResult.id == id else { return .failure(CocoaError(.fileWriteUnknown)) }
            return lastResult.value
        }
    }
}

@MainActor
final class NotesStore: ObservableObject {
    @Published var library = NoteLibrary() {
        didSet { updateNavigationSearchCache(from: oldValue) }
    }
    @Published var folderID: UUID?
    @Published var sheetID: UUID? {
        didSet {
            guard let sheetID, sheetID != oldValue, sheetID != rememberedPageID,
                  let position = nodePositions[sheetID], position.kind == .sheet, !position.isTrashed else { return }
            rememberWorkspacePage(sheetID)
        }
    }
    @Published private(set) var workspaceCacheClearGeneration: UInt = 0
    @Published var filter: LibraryFilter = .all
    @Published private(set) var notebookDefaults: NotebookDefaults
    @Published private(set) var autoSaveEnabled: Bool
    @Published var search = ""
    @Published var errorMessage: String?
    @Published var saveStatus = "Opening library…"
    @Published var driveFolder: URL?
    @Published var lastBackup: Date?
    @Published var iCloudFolder: URL?
    @Published var lastICloudBackup: Date?
    @Published private(set) var backupStatuses: [BackupDestination: String] = [
        .googleDrive: "Not connected", .iCloudDrive: "Not connected"
    ]
    @Published var dirty = false
    @Published private(set) var hasPendingTagEdits = false
    private var tagDrafts: [UUID: (owner: UUID, tags: [String])] = [:]
    var hasUnsavedChanges: Bool { dirty || hasPendingTagEdits }
    var displayedSaveStatus: String { hasPendingTagEdits && !dirty ? "Unsaved tag edits" : saveStatus }
    @Published var recoveryAvailable = false
    @Published private(set) var deviceHistoryWarning: String?
    @Published private(set) var deviceHistoryBytes: Int64?
    var storageUsage: WorkbookStorageUsage { writer.storageUsage }
    private let writer: LocalLibraryWriter
    private enum HistoryTarget: Hashable {
        case device, folder(BackupDestination)
        static var all: [Self] { [.device] + BackupDestination.allCases.map(Self.folder) }
    }
    private let historyQueues = Dictionary(uniqueKeysWithValues: HistoryTarget.all.map {
        ($0, DispatchQueue(label: "io.inotes.workbook-history.\($0)", qos: .utility))
    })
    private let backupInterval: Duration
    private let historyBase: URL
    private let legacyWorkspaceCacheURL: URL
    private let preferences: UserDefaults
    private let backupOwnerID: UUID
    // The legacy URL remains the stable preference and backup owner identity.
    let libraryURL: URL
    var indexURL: URL { writer.indexURL }
    let workspaceCacheURL: URL
    private static let workspaceCacheQueue = DispatchQueue(label: "io.inotes.workspace-cache", qos: .utility)
    private var rememberedPageID: UUID?
    private var pendingCacheWrite: DispatchWorkItem?
    private var rememberedWorkbookPages: [UUID: UUID] = [:]
    private var saveTask: Task<Void, Never>?
    private var scheduledSave: ContinuousClock.Instant?
    private var lastBackgroundSave: ContinuousClock.Instant?
    private var editRevision: UInt64 = 0
    // Only structural transactions rebuild this small-field index. A text or ink edit
    // marks its page and parents without looking at any other page's contents.
    private struct NodePosition: Equatable {
        let kind: NoteKind
        let parentID: UUID?
        let order: Int
        let sheetNumber: Int?
        let lastSheetNumber: Int
        let isTrashed: Bool
        let defaultPageTemplateID: UUID?

        init(_ node: NoteNode) {
            kind = node.kind
            parentID = node.parentID
            order = node.order
            sheetNumber = node.sheetNumber
            lastSheetNumber = node.lastSheetNumber
            isTrashed = node.isTrashed
            defaultPageTemplateID = node.defaultPageTemplateID
        }
    }
    private var nodePositions: [UUID: NodePosition] = [:]
    private struct NavigationSearchCache {
        var index: NotebookSearchIndex
        let offsets: [UUID: Int]
        let workbooks: Set<UUID>
        var scopes: [UUID: Set<UUID>] = [:]

        init(nodes: [NoteNode]) {
            index = NotebookSearchIndex(nodes: nodes)
            offsets = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($0.element.id, $0.offset) })
            workbooks = Set(nodes.lazy.filter { $0.kind == .workbook }.map(\.id))
        }
    }
    private var navigationSearchCache: NavigationSearchCache?
    // Non-nil only while publishing an accepted same-position transaction.
    private var navigationSearchEdits: [Int]?
    private var unsavedNodeRevisions: [UUID: UInt64] = [:]
    private var tagIndicatorIDs: Set<UUID> = []

    func showsUnsavedIndicator(for id: UUID) -> Bool {
        !autoSaveEnabled && (unsavedNodeRevisions[id] != nil || tagIndicatorIDs.contains(id))
    }

    private static func positions(in library: NoteLibrary) -> [UUID: NodePosition] {
        Dictionary(uniqueKeysWithValues: library.nodes.lazy.map { ($0.id, NodePosition($0)) })
    }

    private static func includePath(from id: UUID, in positions: [UUID: NodePosition], addingTo result: inout Set<UUID>) {
        var next: UUID? = id
        while let current = next, let position = positions[current], result.insert(current).inserted {
            next = position.parentID
        }
    }

    private func recordNodeEdits(_ editedIndices: [Int]?, in candidate: NoteLibrary) {
        if let editedIndices {
            for index in editedIndices {
                let node = candidate.nodes[index]
                nodePositions[node.id] = NodePosition(node)
                var next: UUID? = node.id
                while let current = next, unsavedNodeRevisions[current] != editRevision {
                    unsavedNodeRevisions[current] = editRevision
                    next = nodePositions[current]?.parentID
                }
            }
            return
        }

        let positions = Self.positions(in: candidate)
        var oldPaths = Set<UUID>()
        var newPaths = Set<UUID>()
        for (id, old) in nodePositions where positions[id] != old {
            Self.includePath(from: id, in: nodePositions, addingTo: &oldPaths)
            if positions[id] == nil { unsavedNodeRevisions.removeValue(forKey: id) }
        }
        for (id, new) in positions where nodePositions[id] != new {
            Self.includePath(from: id, in: positions, addingTo: &newPaths)
        }
        for id in oldPaths where positions[id] != nil { unsavedNodeRevisions[id] = editRevision }
        for id in newPaths { unsavedNodeRevisions[id] = editRevision }
        nodePositions = positions
        if !tagDrafts.isEmpty { refreshTagDraftStatus() }
    }

    private struct SaveRequest {
        let revision: UInt64
        let snapshot: NoteLibrary
        let id = UUID()
    }
    private var savingRequest: SaveRequest?
    private var pendingManualRequest: SaveRequest?
    private struct DurableReceipt {
        let revision: UInt64
        let date: Date
    }
    private var lastSaved: DurableReceipt?
    private var lastEditTime: ContinuousClock.Instant?
    private var backupTasks: [HistoryTarget: Task<Void, Never>] = [:]
    private var backupNeedsWrite: Set<HistoryTarget> = []
    private var verifiedBackupRevision: [HistoryTarget: UInt64] = [:]
    private var backupAccesses: [BackupDestination: BackupFolderAccess] = [:]
    private var backupSessionOnly: Set<BackupDestination> = []
    private var backupPermissionErrors: [BackupDestination: String] = [:]
    private var canSave = true
    private var estimatedSaveBytes = 0

    init(directory: URL? = nil, preferences: UserDefaults = .standard, backupInterval: Duration = .seconds(120)) {
        self.backupInterval = backupInterval
        self.preferences = preferences
        self.autoSaveEnabled = (preferences.object(forKey: "autoSaveEnabled") as? Bool) ?? true
        self.notebookDefaults = NotebookDefaults.load(from: preferences)
        let base: URL
        if let override = directory ?? NotesCacheDirectory.libraryOverride {
            base = override
        } else {
            base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("iNotes", isDirectory: true)
        }
        let appCache = NotesCacheDirectory.root(libraryOverride: directory)
        legacyWorkspaceCacheURL = appCache.appendingPathComponent("LastPage")
        workspaceCacheURL = appCache.appendingPathComponent("Workspace", isDirectory: true).appendingPathComponent("LastPage")
        historyBase = base
        libraryURL = base.appendingPathComponent("Library.json")
        // A separate identity per local library keeps QA libraries and other
        // installations from rotating each other's history in a shared folder.
        let ownerKey = "backup.owner.\(libraryURL.standardizedFileURL.path)"
        if let value = preferences.string(forKey: ownerKey), let existing = UUID(uuidString: value) {
            backupOwnerID = existing
        } else {
            #if INOTES_STORAGE_QA
            // A private history copy can be seeded under a new owner. Never
            // import provider preferences or share a production writer.
            let seed = base.appendingPathComponent("QAHistoryOwner")
            let created = (try? BoundedFileReader.read(from: seed, maximumBytes: 36))
                .flatMap { UUID(uuidString: String(decoding: $0, as: UTF8.self)) } ?? UUID()
            #else
            let created = UUID()
            #endif
            backupOwnerID = created
            preferences.set(created.uuidString, forKey: ownerKey)
        }
        writer = LocalLibraryWriter(url: libraryURL)
        do {
            if let saved = try writer.load() {
                library = saved
                nodePositions = Self.positions(in: saved)
                lastSaved = DurableReceipt(revision: editRevision, date: saved.modifiedAt)
                estimatedSaveBytes = Self.saveWeight(saved)
                saveStatus = "Saved on this device"
            } else {
                try makeWelcome()
                recordNodeEdits(nil, in: library)
                estimatedSaveBytes = Self.saveWeight(library)
                dirty = true
                if autoSaveEnabled { _ = flush() } else { saveStatus = "Unsaved changes" }
            }
            restoreWorkspaceFromCache()
        } catch {
            canSave = false
            recoveryAvailable = writer.hasBackup()
            saveStatus = "Library could not be opened"
            errorMessage = "Your original library has been left untouched. \(error.localizedDescription)\nUse File → Show Library in Finder to preserve or repair it, then restart iNotes."
        }
        restoreBackupFolders()
        if canSave, lastSaved != nil { backupNeedsWrite.insert(.device); scheduleBackups() }
    }

    func workspaceFolderPath(for id: UUID) -> Set<UUID> {
        var folders = Set<UUID>()
        var next: UUID? = id
        while let current = next, let position = nodePositions[current] {
            guard !position.isTrashed else { return [] }
            if position.kind != .sheet { folders.insert(current) }
            next = position.parentID
        }
        return folders
    }

    func restoreWorkspaceFromCache() {
        guard canSave else { return }
        search = ""
        filter = .all
        let locations = [workspaceCacheURL, legacyWorkspaceCacheURL]
        let cachedID = Self.workspaceCacheQueue.sync { () -> UUID? in
            for url in locations {
                if let bytes = try? BoundedFileReader.read(from: url, maximumBytes: 36), bytes.count == 36,
                   let string = String(data: bytes, encoding: .utf8), let id = UUID(uuidString: string) { return id }
            }
            return nil
        }
        if let id = cachedID, let position = nodePositions[id], position.kind == .sheet,
           !position.isTrashed, !workspaceFolderPath(for: id).isEmpty {
            rememberedPageID = id
            folderID = position.parentID
            sheetID = id
        } else {
            rememberedPageID = nil
            folderID = nil
            sheetID = nil
            // A cached UUID that no longer resolves must stay forgotten even if
            // its page is later restored from Trash.
            if cachedID != nil { try? removeWorkspaceCacheFile() }
        }
    }

    private func rememberWorkspacePage(_ id: UUID) {
        rememberedPageID = id
        pendingCacheWrite?.cancel()
        let url = workspaceCacheURL
        let work = DispatchWorkItem {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(id.uuidString.utf8).write(to: url, options: .atomic)
            } catch {
                // The OS may purge or disable the optional cache. Page edits and saves remain available.
            }
        }
        pendingCacheWrite = work
        Self.workspaceCacheQueue.async(execute: work)
    }

    private func removeWorkspaceCacheFile() throws {
        pendingCacheWrite?.cancel()
        let locations = [workspaceCacheURL, legacyWorkspaceCacheURL]
        try Self.workspaceCacheQueue.sync {
            for url in locations {
                guard unlink(url.path) == 0 || errno == ENOENT else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
            }
        }
        rememberedPageID = nil
        pendingCacheWrite = nil
    }

    func clearWorkspaceCache() {
        do {
            try removeWorkspaceCacheFile()
            search = ""
            filter = .all
            folderID = nil
            sheetID = nil
            workspaceCacheClearGeneration &+= 1
        } catch {
            errorMessage = "Could not clear the last-page cache. \(error.localizedDescription)"
        }
    }

    private func workspacePageURL(for workbookID: UUID) -> URL {
        workspaceCacheURL.deletingLastPathComponent().appendingPathComponent("Workbooks", isDirectory: true)
            .appendingPathComponent(workbookID.uuidString)
    }

    func cachedWorkspacePage(for workbookID: UUID) -> UUID? {
        let url = workspacePageURL(for: workbookID)
        let id = rememberedWorkbookPages[workbookID] ?? Self.workspaceCacheQueue.sync {
            (try? BoundedFileReader.read(from: url, maximumBytes: 36)).flatMap {
                UUID(uuidString: String(decoding: $0, as: UTF8.self))
            }
        } ?? rememberedPageID
        guard let id, let page = nodePositions[id], page.kind == .sheet, !page.isTrashed,
              workspaceFolderPath(for: id).contains(workbookID) else { return nil }
        return id
    }

    func rememberWorkspacePage(_ pageID: UUID, for workbookID: UUID) {
        guard rememberedWorkbookPages[workbookID] != pageID,
              nodePositions[pageID]?.kind == .sheet, workspaceFolderPath(for: pageID).contains(workbookID) else { return }
        rememberedWorkbookPages[workbookID] = pageID
        let url = workspacePageURL(for: workbookID)
        Self.workspaceCacheQueue.async {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(pageID.uuidString.utf8).write(to: url, options: .atomic)
            } catch { /* The workspace cache is optional. */ }
        }
    }

    @discardableResult
    func clearWorkspacePage(for workbookID: UUID) -> Bool {
        do {
            if let rememberedPageID, workspaceFolderPath(for: rememberedPageID).contains(workbookID) {
                try removeWorkspaceCacheFile()
            }
            let url = workspacePageURL(for: workbookID)
            try Self.workspaceCacheQueue.sync {
                guard unlink(url.path) == 0 || errno == ENOENT else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
            }
            rememberedWorkbookPages[workbookID] = nil
            return true
        } catch {
            errorMessage = "Could not clear the last-page cache. \(error.localizedDescription)"
            return false
        }
    }

    var selectedSheet: NoteNode? { library.nodes.first { $0.id == sheetID } }

    private func zoomKey(for pageID: UUID) -> String {
        "pageZoom.v1.\(backupOwnerID.uuidString).\(pageID.uuidString)"
    }

    func makeZoomSession(for pageID: UUID) -> PageZoomSession {
        let key = zoomKey(for: pageID)
        let saved = preferences.data(forKey: key).flatMap { try? JSONDecoder().decode(PageZoomSetting.self, from: $0) }
        let initial = saved.flatMap { $0.isValid ? $0 : nil } ?? notebookDefaults.zoom
        return PageZoomSession(pageID: pageID, setting: initial) { [preferences] choice in
            if let data = try? JSONEncoder().encode(choice) { preferences.set(data, forKey: key) }
        }
    }
    var canReorderSiblings: Bool {
        canReorderSiblings(filter: filter, search: search)
    }

    func canReorderSiblings(filter: LibraryFilter, search: String) -> Bool {
        canSave && filter == .all && search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var canReorderSheets: Bool { canReorderSiblings && folderID != nil }
    func sheetNumber(_ id: UUID) -> Int? { library.node(id: id)?.sheetNumber }
    func sheetHeading(_ id: UUID) -> String {
        guard let sheet = library.node(id: id), sheet.kind == .sheet,
              let parentID = sheet.parentID, let parent = library.node(id: parentID) else { return "Pages" }
        return parent.title
    }
    var folders: [NoteNode] { library.nodes.filter { $0.kind != .sheet && !$0.isTrashed } }
    var visibleSheets: [NoteNode] {
        visibleSheets(filter: filter, search: search, folderID: folderID)
    }

    func navigationSearch(_ query: String, filter: LibraryFilter = .all,
                          in workbookID: UUID? = nil, kind: NoteKind? = nil) -> [NoteNode] {
        guard query.contains(where: { !$0.isWhitespace }) else { return [] }
        if navigationSearchCache == nil { navigationSearchCache = NavigationSearchCache(nodes: library.nodes) }
        let scope: Set<UUID>?
        if let workbookID {
            if navigationSearchCache?.scopes[workbookID] == nil {
                navigationSearchCache?.scopes[workbookID] = library.subtreeIDs(rootID: workbookID)
            }
            scope = navigationSearchCache?.scopes[workbookID]
        } else {
            scope = kind == .workbook ? navigationSearchCache?.workbooks : nil
        }
        guard let cache = navigationSearchCache else { return [] }
        return cache.index.matchingIDs(query, within: scope).compactMap { id -> NoteNode? in
            guard let offset = cache.offsets[id] else { return nil }
            let node = library.nodes[offset]
            guard kind == nil || node.kind == kind else { return nil }
            switch filter {
            case .all: return node.isTrashed ? nil : node
            case .favorites: return !node.isTrashed && node.kind == .sheet && node.isFavorite ? node : nil
            case .trash: return node.isTrashed ? node : nil
            }
        }.sorted(by: NoteLibrary.pageOrder)
    }

    private func updateNavigationSearchCache(from previous: NoteLibrary) {
        guard navigationSearchCache != nil else { return }
        guard let edited = navigationSearchEdits else { navigationSearchCache = nil; return }
        for offset in edited {
            let old = previous.nodes[offset]
            let new = library.nodes[offset]
            let changed = new.kind == .sheet ? old.tags != new.tags : old.title != new.title
            if changed { navigationSearchCache?.index.update(new) }
        }
    }

    func visibleSheets(filter: LibraryFilter, search: String, folderID: UUID?, in workbookID: UUID? = nil) -> [NoteNode] {
        let searching = !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let folder = !searching && filter == .all ? folderID : nil
        if let workbookID, let folder, !workspaceFolderPath(for: folder).contains(workbookID) { return [] }
        let scopedIDs = (folder ?? workbookID).map { library.subtreeIDs(rootID: $0) }
        let hits: Set<UUID>? = searching
            ? Set(library.search(search, includingTrash: filter == .trash, matchingIDs: scopedIDs).map(\.id)) : nil
        return library.nodes.filter { node in
            guard node.kind == .sheet else { return false }
            switch filter {
            case .all: guard !node.isTrashed else { return false }
            case .favorites: guard !node.isTrashed && node.isFavorite else { return false }
            case .trash: guard node.isTrashed else { return false }
            }
            if let hits { return hits.contains(node.id) }
            return scopedIDs?.contains(node.id) ?? true
        }.sorted(by: NoteLibrary.pageOrder)
    }

    func children(_ parent: UUID?) -> [NoteNode] {
        folders.filter { $0.parentID == parent }.sorted(by: NoteLibrary.pageOrder)
    }

    func breadcrumb(_ id: UUID?) -> String {
        var pieces: [String] = []
        var next = id
        var seen = Set<UUID>()
        while let current = next, seen.insert(current).inserted,
              let node = library.nodes.first(where: { $0.id == current }) {
            pieces.insert(node.title, at: 0)
            next = node.parentID
        }
        return pieces.joined(separator: " / ")
    }

    func isDescendant(_ id: UUID, of ancestor: UUID) -> Bool {
        var next: UUID? = id
        var seen = Set<UUID>()
        while let current = next, seen.insert(current).inserted {
            if current == ancestor { return true }
            next = library.nodes.first(where: { $0.id == current })?.parentID
        }
        return false
    }

    func chooseFolder(_ id: UUID?, directPagesOnly: Bool = false) {
        folderID = id
        filter = .all
        search = ""
        if let id, directPagesOnly {
            // A topic with only descendant pages is still empty itself. Keep
            // its first-page action in that topic; Browse pages retains the
            // existing subtree query for discovering nested pages.
            sheetID = library.children(of: id).first { $0.kind == .sheet }?.id
        } else { sheetID = visibleSheets.first?.id }
    }

    @discardableResult
    func create(_ kind: NoteKind, title: String = "", parent: UUID?,
                usingTemplate choice: NewPageTemplateChoice = .workbookDefault,
                selectInLegacyWorkspace: Bool = true) -> UUID? {
        var createdID: UUID?
        let defaults = notebookDefaults
        guard mutate({ library in
            createdID = try library.create(kind: kind, title: title, parentID: parent, usingTemplate: choice,
                                           blankPaper: (defaults.paper, defaults.template, defaults.guideStyle))
        }), let id = createdID else { return nil }
        if selectInLegacyWorkspace {
            filter = .all; search = ""
            if kind == .sheet { folderID = parent; sheetID = id }
            else { folderID = id; sheetID = nil }
        }
        return id
    }

    @discardableResult
    func savePageTemplate(from pageID: UUID, name: String) -> Bool {
        mutate({ try $0.savePageTemplate(from: pageID, name: name) }, editedIndices: [])
    }

    func setDefaultPageTemplate(_ templateID: UUID?, for workbookID: UUID) {
        mutate { try $0.setDefaultPageTemplate(templateID: templateID, for: workbookID) }
    }

    func removePageTemplate(_ id: UUID) {
        mutate { try $0.removePageTemplate(id: id) }
    }

    func saveNotebookDefaults(_ value: NotebookDefaults) {
        guard value.isValid, let data = try? JSONEncoder().encode(value) else { return }
        preferences.set(data, forKey: NotebookDefaults.preferenceKey)
        notebookDefaults = value
    }

    /// Validate page transactions before the editor records undo or changes its view.
    func validatePageChange(_ id: UUID, content: PageContent) -> Bool {
        guard var node = library.node(id: id), !node.isTrashed else { return false }
        node.pageContent = content
        do {
            var candidate = library
            try candidate.update(node)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func update(_ id: UUID, _ change: (inout NoteNode) -> Void) -> Bool {
        guard let index = library.nodes.firstIndex(where: { $0.id == id }), !library.nodes[index].isTrashed else { return false }
        var node = library.nodes[index]
        change(&node)
        do {
            guard node.id == id else { throw LibraryError.invalidData("A content edit cannot change the page ID.") }
            var updatedLibrary = library
            try updatedLibrary.update(node)
            let size = estimatedSaveBytes - Self.saveWeight(library.nodes[index]) + Self.saveWeight(updatedLibrary.nodes[index])
            let samePosition = NodePosition(library.nodes[index]) == NodePosition(node)
            return mutate({ $0 = updatedLibrary }, knownSize: size, editedIndices: samePosition ? [index] : nil)
        } catch { errorMessage = error.localizedDescription; return false }
    }

    func binding<T>(_ id: UUID, _ keyPath: WritableKeyPath<NoteNode, T>, fallback: T) -> Binding<T> {
        Binding(get: { self.library.nodes.first { $0.id == id }?[keyPath: keyPath] ?? fallback },
                set: { value in self.update(id) { $0[keyPath: keyPath] = value } })
    }

    func rename(_ id: UUID, to title: String) { update(id) { $0.title = title } }

    func stageTags(_ raw: String, for pageID: UUID, owner: UUID) {
        guard let page = library.node(id: pageID), !page.isTrashed else { return }
        let tags = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let priorCount = tagDrafts.count
        tagDrafts[pageID] = tags == page.tags ? nil : (owner: owner, tags: tags)
        if priorCount != tagDrafts.count { refreshTagDraftStatus() }
    }

    private func refreshTagDraftStatus() {
        let pending = !tagDrafts.isEmpty
        var indicators = Set<UUID>()
        for id in tagDrafts.keys { Self.includePath(from: id, in: nodePositions, addingTo: &indicators) }
        if indicators != tagIndicatorIDs {
            if !autoSaveEnabled && hasPendingTagEdits == pending { objectWillChange.send() }
            tagIndicatorIDs = indicators
        }
        if hasPendingTagEdits != pending { hasPendingTagEdits = pending }
    }

    @discardableResult
    func finishTagEditing(for pageID: UUID, owner: UUID) -> Bool {
        // A different window can still be editing this page when this field disappears.
        guard tagDrafts[pageID]?.owner == owner else { return true }
        let accepted = commitPendingTags(for: [pageID])
        if !accepted {
            tagDrafts.removeValue(forKey: pageID)
            refreshTagDraftStatus()
        }
        return accepted
    }

    private func commitPendingTags(for ids: [UUID]) -> Bool {
        guard !ids.isEmpty else { return true }
        var candidate = library
        var size = estimatedSaveBytes
        var changed: [Int] = []
        do {
            for id in ids {
                guard let tags = tagDrafts[id]?.tags,
                      let index = candidate.nodes.firstIndex(where: { $0.id == id }) else { continue }
                var page = candidate.nodes[index]
                guard !page.isTrashed, page.tags != tags else { continue }
                page.tags = tags
                size += Self.saveWeight(page) - Self.saveWeight(candidate.nodes[index])
                try candidate.update(page)
                changed.append(index)
            }
            if !changed.isEmpty && !mutate({ $0 = candidate }, knownSize: size, editedIndices: changed) { return false }
            for id in ids { tagDrafts.removeValue(forKey: id) }
            refreshTagDraftStatus()
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }

    func trash(_ id: UUID) {
        guard mutate({ try $0.trash(id: id) }) else { return }
        if hasPendingTagEdits {
            tagDrafts = tagDrafts.filter { library.node(id: $0.key)?.isTrashed == false }
            refreshTagDraftStatus()
        }
        if let folderID, isDescendant(folderID, of: id) { self.folderID = nil }
        if let sheetID, isDescendant(sheetID, of: id) { self.sheetID = visibleSheets.first?.id }
    }
    func restore(_ id: UUID) {
        if mutate({ try $0.restore(id: id) }), filter == .trash { sheetID = visibleSheets.first?.id }
    }
    @discardableResult
    func duplicate(_ id: UUID, selectInLegacyWorkspace: Bool = true) -> UUID? {
        var newID: UUID?
        guard mutate({ newID = try $0.duplicate(id: id) }) else { return nil }
        if selectInLegacyWorkspace { sheetID = newID }
        return newID
    }
    @discardableResult
    func move(_ id: UUID, to parent: UUID, selectInLegacyWorkspace: Bool = true) -> Bool {
        guard mutate({ try $0.move(id: id, to: parent) }) else { return false }
        if selectInLegacyWorkspace {
            chooseFolder(parent)
            if library.node(id: id)?.kind == .sheet { sheetID = id }
        }
        return true
    }

    @discardableResult
    func reorderSheet(_ id: UUID, before siblingID: UUID?) -> Bool {
        guard let page = library.node(id: id), page.kind == .sheet, let parent = page.parentID else { return false }
        return reorder(id, in: parent, relativeTo: siblingID, after: false)
    }

    /// Resolve both ends at drop time. A chapter stays in its workbook and a
    /// page stays in its immediate chapter or topic, even if navigation changed.
    @discardableResult
    func reorderSibling(_ id: UUID, in parentID: UUID, relativeTo targetID: UUID, after: Bool,
                        filter: LibraryFilter? = nil, search: String? = nil) -> Bool {
        guard canReorderSiblings(filter: filter ?? self.filter, search: search ?? self.search) else { return false }
        return reorder(id, in: parentID, relativeTo: targetID, after: after)
    }

    private func reorder(_ id: UUID, in parent: UUID, relativeTo targetID: UUID?, after: Bool) -> Bool {
        guard canSave else { return false }
        do {
            var candidate = library
            guard let change = try candidate.reorderSibling(id, in: parent, relativeTo: targetID, after: after,
                                                             previousSize: estimatedSaveBytes) else { return false }
            if change.editedIndices.isEmpty { return true }
            return mutate({ $0 = candidate }, knownSize: change.size, editedIndices: change.editedIndices)
        } catch { errorMessage = error.localizedDescription; return false }
    }

    /// Native list offsets refer to the displayed sheets, while core move positions
    /// include every immediate sibling, including folders and retained Trash items.
    /// Reordering never changes the selected sheet or its native editor identity.
    @discardableResult
    func reorderSheets(fromOffsets offsets: IndexSet, toOffset destination: Int) -> Bool {
        guard canReorderSheets, offsets.count == 1, let source = offsets.first else { return false }
        let displayed = visibleSheets
        guard displayed.indices.contains(source), (0...displayed.count).contains(destination) else { return false }
        if destination == source || destination == source + 1 { return true }
        let moving = displayed[source]
        let insertAfter = destination == displayed.count
        let target = displayed[insertAfter ? displayed.count - 1 : destination]
        guard let parent = moving.parentID else { return false }
        return reorderSibling(moving.id, in: parent, relativeTo: target.id, after: insertAfter)
    }

    @discardableResult private func mutate(_ work: (inout NoteLibrary) throws -> Void, knownSize: Int? = nil,
                                           editedIndices: [Int]? = nil) -> Bool {
        guard canSave else { errorMessage = "The library is in recovery mode. Restart after repairing the original library."; return false }
        do {
            var candidate = library
            try work(&candidate)
            if knownSize == nil { try candidate.validate() }
            estimatedSaveBytes = knownSize ?? Self.saveWeight(candidate)
            editRevision &+= 1
            recordNodeEdits(editedIndices, in: candidate)
            navigationSearchEdits = editedIndices
            library = candidate
            navigationSearchEdits = nil
            if editedIndices == nil, let id = rememberedPageID, nodePositions[id]?.isTrashed != false {
                try? removeWorkspaceCacheFile()
            }
            dirty = true
            lastEditTime = .now
            saveStatus = autoSaveEnabled ? "Saving…" : "Unsaved changes"
            if autoSaveEnabled { scheduleAutosave() }
            return true
        } catch { errorMessage = error.localizedDescription; return false }
    }

    /// Keep the existing quiet period during uninterrupted typing. Combine
    /// short pauses so successive background snapshots are spaced apart.
    func setAutoSaveEnabled(_ enabled: Bool) {
        guard autoSaveEnabled != enabled else { return }
        autoSaveEnabled = enabled
        preferences.set(enabled, forKey: "autoSaveEnabled")
        cancelSaveDelay()
        guard dirty, canSave, savingRequest?.revision != editRevision else { return }
        saveStatus = enabled ? "Saving…" : "Unsaved changes"
        if enabled { scheduleAutosave() }
    }

    // Used only to pace automatic saves. Avoid base64 conversion, encoding a
    // page on every pen lift, or traversing unrelated workbooks for an edit.
    private static func saveWeight(_ node: NoteNode) -> Int {
        var bytes = 512 + node.body.utf8.count + (node.richTextRTF?.count ?? 0) + (node.pencilKitData?.count ?? 0)
        for image in node.images { bytes += image.imageData.count * 4 / 3 }
        for file in node.attachments { bytes += file.data.count * 4 / 3 }
        for stroke in node.strokes { bytes += 128 + stroke.points.count * 64 }
        for box in node.textBoxes { bytes += box.text.utf8.count + (box.rtfData?.count ?? 0) }
        return bytes
    }

    private static func saveWeight(_ library: NoteLibrary) -> Int {
        library.nodes.reduce(0) { $0 + saveWeight($1) }
    }

    private func scheduleAutosave() {
        guard autoSaveEnabled, pendingManualRequest == nil else { return }
        let quiet = (lastEditTime ?? .now).advanced(by: .milliseconds(650))
        // Unchanged workbook data is reused. Bound the time between eligible
        // saves so a large library cannot defer saving for minutes.
        let spacing = Duration.seconds(min(10, max(4, Double(estimatedSaveBytes) / (1024 * 1024))))
        let deadline = max(quiet, lastBackgroundSave?.advanced(by: spacing) ?? quiet)
        guard deadline != scheduledSave else { return }
        saveTask?.cancel()
        scheduledSave = deadline
        saveTask = Task { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard !Task.isCancelled, let self else { return }
            self.saveTask = nil
            self.scheduledSave = nil
            if self.autoSaveEnabled { self.startBackgroundSave() }
        }
    }

    /// An explicit toolbar or keyboard request bypasses the timer, while the
    /// actual archive work stays on the serial writer. If it is busy, the
    /// next snapshot includes every accepted edit through the latest request.
    func saveNow() {
        guard canSave, commitPendingTags(for: Array(tagDrafts.keys)), dirty else { return }
        if let savingRequest {
            if savingRequest.revision != editRevision, pendingManualRequest?.revision != editRevision {
                pendingManualRequest = SaveRequest(revision: editRevision, snapshot: library)
                cancelSaveDelay()
            }
            return
        }
        startBackgroundSave()
    }

    private func startBackgroundSave(_ requested: SaveRequest? = nil) {
        guard canSave, dirty, savingRequest == nil else { return }
        cancelSaveDelay()
        pendingManualRequest = nil
        lastBackgroundSave = .now
        if saveStatus != "Saving…" { saveStatus = "Saving…" }
        let request = requested ?? SaveRequest(revision: editRevision, snapshot: library)
        savingRequest = request
        writer.autosave(request.snapshot, id: request.id) { [weak self] result in
            guard let self, self.savingRequest?.id == request.id else { return }
            self.savingRequest = nil
            _ = self.finishSave(result, request: request)
            if let next = self.pendingManualRequest {
                self.startBackgroundSave(next)
            } else if self.autoSaveEnabled && self.editRevision != request.revision && self.saveTask == nil {
                self.scheduleAutosave()
            }
        }
    }

    private func cancelSaveDelay() {
        saveTask?.cancel()
        saveTask = nil
        scheduledSave = nil
    }

    private func cancelPendingAutosave() {
        cancelSaveDelay()
        pendingManualRequest = nil
        savingRequest = nil
    }

    @discardableResult func flush() -> Bool {
        let inFlight = savingRequest
        cancelPendingAutosave()
        guard canSave else { return false }
        guard dirty else { return true }
        let request = SaveRequest(revision: editRevision, snapshot: library)
        let result = Result { try writer.save(request.snapshot) }
        if case .failure = result, let inFlight, case .success = writer.completedResult(for: inFlight.id) {
            // The queued snapshot did reach disk. Keep it eligible for backup
            // without treating the subsequent failed flush as a clean save.
            if inFlight.revision < request.revision { clearSavedIndicators(through: inFlight.revision) }
            recordDurable(inFlight)
        }
        return finishSave(result, request: request)
    }

    private func clearSavedIndicators(through revision: UInt64) {
        if revision == editRevision { unsavedNodeRevisions.removeAll() }
        else { unsavedNodeRevisions = unsavedNodeRevisions.filter { $0.value > revision } }
    }

    private func recordDurable(_ request: SaveRequest) {
        lastSaved = DurableReceipt(revision: request.revision, date: request.snapshot.modifiedAt)
        for target in HistoryTarget.all where history(for: target) != nil {
            if verifiedBackupRevision[target].map({ $0 < request.revision }) ?? true { backupNeedsWrite.insert(target) }
        }
        scheduleBackups()
    }

    private func finishSave(_ result: Result<Void, Error>, request: SaveRequest) -> Bool {
        do {
            try result.get()
            clearSavedIndicators(through: request.revision)
            dirty = editRevision != request.revision
            saveStatus = dirty ? (autoSaveEnabled ? "Saving…" : "Unsaved changes") : "Saved on this device"
            recordDurable(request)
            return true
        } catch {
            saveStatus = "Not saved — retry with ⌘S"
            errorMessage = "Could not save your changes. Keep iNotes open and export a backup. \(error.localizedDescription)"
            return false
        }
    }

    func archiveData() throws -> Data {
        guard canSave else { throw RepositoryError.recoveryRequired }
        return try LibraryArchive.encode(library)
    }

    func recoverPreviousVersion() {
        do {
            library = try writer.restore()
            nodePositions = Self.positions(in: library)
            unsavedNodeRevisions.removeAll()
            tagDrafts.removeAll()
            refreshTagDraftStatus()
            cancelPendingAutosave()
            editRevision &+= 1
            estimatedSaveBytes = Self.saveWeight(library)
            recordDurable(SaveRequest(revision: editRevision, snapshot: library))
            canSave = true
            recoveryAvailable = false
            dirty = false
            saveStatus = "Previous version restored"
            errorMessage = nil
            restoreWorkspaceFromCache()
            scheduleBackups()
        } catch { errorMessage = error.localizedDescription }
    }

    func importArchive(_ data: Data, selectInLegacyWorkspace: Bool = true) {
        do {
            let incoming = try LibraryArchive.decode(data)
            var roots: [UUID] = []
            if mutate({ roots = try $0.merge(incoming) }), selectInLegacyWorkspace {
                chooseFolder(roots.first)
            }
        } catch { errorMessage = "Could not import this backup. \(error.localizedDescription)" }
    }

    func backupFolder(for destination: BackupDestination) -> URL? {
        destination == .googleDrive ? driveFolder : iCloudFolder
    }

    func lastBackup(for destination: BackupDestination) -> Date? {
        destination == .googleDrive ? lastBackup : lastICloudBackup
    }

    func backupStatus(for destination: BackupDestination) -> String {
        backupStatuses[destination] ?? "Not connected"
    }

    func backupPermissionDiagnostic(for destination: BackupDestination) -> String {
        backupPermissionErrors[destination] ?? "none"
    }

    func backupToDrive() { backupNow(to: .googleDrive) }

    func backupNow(to destination: BackupDestination, workbookID: UUID? = nil) {
        startBackup(.folder(destination), immediate: true, workbooks: workbookID.map { [$0] })
    }

    func checkpointWorkbook(_ workbook: UUID) async {
        startBackup(.device, immediate: true, workbooks: [workbook])
        await backupTasks[.device]?.value
    }

    private func history(for target: HistoryTarget) -> WorkbookHistory? {
        switch target {
        case .device: return WorkbookHistory(destination: historyBase, ownerID: backupOwnerID)
        case .folder(let destination):
            return backupFolder(for: destination).map { WorkbookHistory(destination: $0, ownerID: backupOwnerID) }
        }
    }

    private func startBackup(_ target: HistoryTarget, immediate: Bool, workbooks: Set<UUID>? = nil) {
        guard canSave, lastSaved != nil, history(for: target) != nil, let queue = historyQueues[target] else { return }
        if immediate {
            backupTasks.removeValue(forKey: target)?.cancel()
            if case .folder(let destination) = target { backupStatuses[destination] = "Preparing workbook versions…" }
        }
        guard backupTasks[target] == nil else { return }
        let deadline = ContinuousClock.now + (immediate ? .zero : backupInterval)
        backupTasks[target] = Task { [weak self] in
            try? await Task.sleep(until: deadline, clock: .continuous)
            guard let self, !Task.isCancelled, let request = self.backupTasks[target],
                  let receipt = self.lastSaved, let location = self.history(for: target) else { return }
            let access: BackupFolderAccess?
            if case .folder(let destination) = target {
                access = self.backupAccesses[destination]
                self.backupStatuses[destination] = "Saving workbook versions…"
            } else {
                access = nil
            }
            let archive = Result { try self.writer.durableSnapshot() }
            let result: Result<WorkbookHistory.Batch, Error> = await withCheckedContinuation { continuation in
                queue.async {
                    continuation.resume(returning: Result {
                        guard !request.isCancelled else { throw CancellationError() }
                        let archive = try archive.get()
                        return try withExtendedLifetime(access) {
                            if case .folder = target {
                                return try coordinateWorkbookFolder(location.directory.deletingLastPathComponent().deletingLastPathComponent()) {
                                    try location.record(library: archive, workbooks: workbooks, cancelled: { request.isCancelled })
                                }
                            }
                            return try location.record(library: archive, workbooks: workbooks, cancelled: { request.isCancelled })
                        }
                    })
                }
            }
            guard !Task.isCancelled else { return }
            self.backupTasks.removeValue(forKey: target)
            self.finishBackup(result, target: target, receipt: receipt, scoped: workbooks != nil, manual: immediate)
        }
    }

    private func finishBackup(_ result: Result<WorkbookHistory.Batch, Error>, target: HistoryTarget,
                              receipt: DurableReceipt, scoped: Bool, manual: Bool) {
        switch result {
        case .success(let saved):
            let latest = receipt.revision == lastSaved?.revision
            if !scoped {
                verifiedBackupRevision[target] = receipt.revision
                if latest { backupNeedsWrite.remove(target) }
            }
            if case .device = target {
                deviceHistoryBytes = saved.managedBytes
                deviceHistoryWarning = saved.cleanupWarning
            }
            if case .folder(let destination) = target {
                let now = Date()
                if destination == .googleDrive { lastBackup = now } else { lastICloudBackup = now }
                let size = ByteCountFormatter.string(fromByteCount: saved.managedBytes, countStyle: .file)
                backupStatuses[destination] = (saved.publishedCount > 0 ? "Workbook versions saved to folder. " : "Workbook versions are current. ")
                    + "\(size) managed · \(destination.title) handles uploading."
                    + (saved.cleanupWarning.map { " \($0)" } ?? "")
                    + (backupNeedsWrite.contains(target) ? " More saved changes are pending." : "")
                if !scoped && latest { preferences.set(receipt.date, forKey: workbookBackupKey(destination)) }
            }
        case .failure(let error):
            backupNeedsWrite.insert(target)
            if case .device = target {
                deviceHistoryWarning = "Device history will retry in two minutes. \(error.localizedDescription)"
            }
            if case .folder(let destination) = target {
                backupStatuses[destination] = "Workbook history needs attention. Retrying in 2 minutes. \(error.localizedDescription)"
            }
            if manual { errorMessage = error.localizedDescription }
        }
        scheduleBackups()
    }

    func managedBackupDirectory(for destination: BackupDestination) -> URL? {
        history(for: .folder(destination))?.directory
    }

    func measureDeviceHistory() async {
        do {
            let total = try await readHistory(destination: nil) { try $0.managedBytes() }
            deviceHistoryBytes = total
        } catch {
            deviceHistoryWarning = "Could not measure local history. \(error.localizedDescription)"
        }
    }

    func recoverableWorkbooks(in destination: BackupDestination?) async throws -> [WorkbookHistory.SavedWorkbook] {
        try await readHistory(destination: destination) { try $0.savedWorkbooks() }
    }

    func historySummary(workbook: UUID, destination: BackupDestination?) async throws -> (entries: [VersionStoreRevision], usage: VersionStoreUsage) {
        try await readHistory(destination: destination) { history in
            (try history.revisions(for: workbook), try history.usage(for: workbook))
        }
    }

    func loadHistoryRevision(_ id: String, workbook: UUID, destination: BackupDestination?) async throws -> NoteLibrary {
        try await readHistory(destination: destination) { try $0.restore(id, of: workbook) }
    }

    private func readHistory<Value: Sendable>(destination: BackupDestination?,
                                               operation: @escaping @Sendable (WorkbookHistory) throws -> Value) async throws -> Value {
        let target = destination.map(HistoryTarget.folder) ?? .device
        guard let location = history(for: target), let queue = historyQueues[target] else {
            throw LibraryError.invalidData("Reconnect the backup folder to view its versions.")
        }
        let access = destination.flatMap { backupAccesses[$0] }
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try withExtendedLifetime(access) { try operation(location) } })
            }
        }
    }

    @discardableResult
    func restoreHistoryCopy(_ snapshot: NoteLibrary, workbook: UUID, page: UUID?) -> UUID? {
        guard snapshot.node(id: workbook)?.kind == .workbook else { return nil }
        var restored: UUID?
        if let page, let previous = snapshot.node(id: page), previous.kind == .sheet {
            guard library.node(id: workbook)?.isTrashed == false else {
                errorMessage = "Restore the workbook as a copy to recover pages from a workbook in Trash."
                return nil
            }
            let surviving = library.subtreeIDs(rootID: workbook)
            let accepted = mutate { library in
                let former = snapshot.path(to: page).dropLast().reversed().first {
                    ($0.kind == .chapter || $0.kind == .topic) && surviving.contains($0.id)
                        && library.node(id: $0.id)?.isTrashed == false
                }
                let existing = library.children(of: workbook).first { $0.kind == .chapter && $0.title == "Recovered pages" }
                let parent = try former?.id ?? existing?.id ?? library.create(kind: .chapter, title: "Recovered pages", parentID: workbook)
                restored = try library.copyHistoricalPage(previous, into: parent, minimumFormat: snapshot.formatVersion)
            }
            if !accepted { restored = nil }
        } else {
            let accepted = mutate { library in
                var recovered = snapshot
                if recovered.node(id: workbook)?.isTrashed == true { try recovered.restore(id: workbook) }
                restored = try library.merge(recovered).first
            }
            if !accepted { restored = nil }
        }
        return restored
    }

    func previewOlderBackups(for destination: BackupDestination) async throws -> LegacyBackupPreview {
        guard let folder = backupFolder(for: destination) else {
            throw LibraryError.invalidData("Reconnect the backup folder before reviewing older copies.")
        }
        let access = backupAccesses[destination]
        return try await Task.detached(priority: .utility) {
            try withExtendedLifetime(access) { try LegacyBackupCleanup.preview(in: folder) }
        }.value
    }

    func removeOlderBackups(_ ids: Set<String>, from preview: LegacyBackupPreview,
                           destination: BackupDestination) async throws -> LegacyBackupCleanupResult {
        guard let folder = backupFolder(for: destination),
              folder.standardizedFileURL == preview.folderURL.standardizedFileURL else {
            throw LibraryError.invalidData("The backup folder changed. Review its older backups again.")
        }
        // The legacy review requires a verified portable archive as a safety
        // copy for this explicitly requested cleanup.
        let access = backupAccesses[destination]
        let writer = writer
        return try await Task.detached(priority: .utility) {
            try withExtendedLifetime(access) {
                let current = try coordinateWorkbookFolder(folder) {
                    try LegacyBackupCleanup.writeVerificationCopy(LibraryArchive.encode(writer.durableSnapshot()), in: folder)
                }
                return try LegacyBackupCleanup.remove(ids, from: preview, verifiedBackupURL: current)
            }
        }.value
    }

    private func scheduleBackups() {
        for target in backupNeedsWrite { startBackup(target, immediate: false) }
    }

    private func workbookBackupKey(_ destination: BackupDestination) -> String {
        "\(destination.lastBackupKey).workbooks.\(backupOwnerID)"
    }

    private func drainRequestedSaves() {
        guard let active = savingRequest else { return }
        let pending = pendingManualRequest
        let result = writer.completedResult(for: active.id)
        cancelPendingAutosave()
        _ = finishSave(result, request: active)
        if let pending {
            _ = finishSave(Result { try writer.save(pending.snapshot) }, request: pending)
        }
    }

    func handleSceneDeactivation(background: Bool) {
        // A transient loss of focus keeps the normal, size-aware debounce.
        // Background suspension needs a durable result for authorized edits.
        if background {
            _ = prepareForQuit()
        }
    }

    func prepareForQuit(saveUnsaved: Bool = false) -> Bool {
        if pendingCacheWrite != nil || !rememberedWorkbookPages.isEmpty {
            // Background, updater and termination callbacks may each flush the
            // same navigation. Drain the serial queue after all submitted writes.
            Self.workspaceCacheQueue.sync {}
            pendingCacheWrite = nil
        }
        if autoSaveEnabled || saveUnsaved {
            guard commitPendingTags(for: Array(tagDrafts.keys)), flush() else { return false }
        } else {
            drainRequestedSaves()
            guard canSave && !hasUnsavedChanges else { return false }
        }
        // Quit waits for the local primary. Provider history follows its
        // normal checkpoint cadence and can resume on the next launch.
        return true
    }

    func emptyTrash(in workbookID: UUID? = nil) {
        let scope = workbookID.map { library.subtreeIDs(rootID: $0) }
        let removed = library.nodes.filter { $0.isTrashed && $0.kind == .sheet && (scope?.contains($0.id) ?? true) }.map(\.id)
        guard mutate({ $0.emptyTrash(in: workbookID) }) else { return }
        for pageID in removed { preferences.removeObject(forKey: zoomKey(for: pageID)) }
        if workbookID == nil { sheetID = nil }
    }

    func rememberDriveFolder(_ url: URL) { rememberBackupFolder(url, for: .googleDrive) }

    func rememberBackupFolder(_ url: URL, for destination: BackupDestination) {
        let access = BackupFolderAccess(url: url)
        let target = HistoryTarget.folder(destination)
        backupTasks.removeValue(forKey: target)?.cancel()
        verifiedBackupRevision.removeValue(forKey: target)
        backupAccesses[destination] = access
        if destination == .googleDrive { driveFolder = url; lastBackup = nil }
        else { iCloudFolder = url; lastICloudBackup = nil }
        preferences.removeObject(forKey: workbookBackupKey(destination))
        backupSessionOnly.remove(destination)
        do {
            preferences.set(try access.bookmark(), forKey: destination.bookmarkKey)
            backupPermissionErrors.removeValue(forKey: destination)
        } catch {
            preferences.removeObject(forKey: destination.bookmarkKey)
            backupSessionOnly.insert(destination)
            backupPermissionErrors[destination] = BackupFolderAccess.diagnostic(error)
            errorMessage = "The \(destination.title) folder is connected for this session. Reconnect it after restarting iNotes. \(error.localizedDescription)"
        }
        backupNeedsWrite.insert(target)
        backupStatuses[destination] = "Connected. Automatic versions use your saved changes."
        backupNow(to: destination)
    }

    func disconnectDrive() { disconnectBackup(.googleDrive) }

    func disconnectBackup(_ destination: BackupDestination) {
        let target = HistoryTarget.folder(destination)
        backupTasks.removeValue(forKey: target)?.cancel()
        verifiedBackupRevision.removeValue(forKey: target)
        backupNeedsWrite.remove(target)
        backupSessionOnly.remove(destination)
        backupPermissionErrors.removeValue(forKey: destination)
        backupAccesses.removeValue(forKey: destination)
        if destination == .googleDrive { driveFolder = nil; lastBackup = nil }
        else { iCloudFolder = nil; lastICloudBackup = nil }
        backupStatuses[destination] = "Not connected"
        preferences.removeObject(forKey: destination.bookmarkKey)
        preferences.removeObject(forKey: workbookBackupKey(destination))
    }

    private func restoreBackupFolders() {
        for destination in BackupDestination.allCases {
            guard let bookmark = preferences.data(forKey: destination.bookmarkKey) else { continue }
            do {
                let restored = try BackupFolderAccess.restore(bookmark)
                backupAccesses[destination] = restored.access
                let last = preferences.object(forKey: workbookBackupKey(destination)) as? Date
                if destination == .googleDrive { driveFolder = restored.access.url; lastBackup = last }
                else { iCloudFolder = restored.access.url; lastICloudBackup = last }
                backupStatuses[destination] = "Folder connected. Cloud upload is managed by \(destination.title)."
                if restored.stale {
                    do { preferences.set(try restored.access.bookmark(), forKey: destination.bookmarkKey) }
                    catch {
                        backupSessionOnly.insert(destination)
                        backupPermissionErrors[destination] = BackupFolderAccess.diagnostic(error)
                    }
                }
                if last.map({ library.modifiedAt > $0 }) ?? true {
                    backupNeedsWrite.insert(.folder(destination))
                    backupStatuses[destination] = "Automatic backup pending. The provider handles cloud uploading."
                }
            } catch {
                backupPermissionErrors[destination] = BackupFolderAccess.diagnostic(error)
                backupStatuses[destination] = "Folder permission needs attention. Reconnect the folder."
            }
        }
        if canSave { scheduleBackups() }
    }

    private func makeWelcome() throws {
        let workbook = try library.create(kind: .workbook, title: "My Notebook", parentID: nil)
        let chapter = try library.create(kind: .chapter, title: "Getting started", parentID: workbook)
        let id = try library.create(kind: .sheet, title: "A little space for big ideas", parentID: chapter)
        if var page = library.nodes.first(where: { $0.id == id }) {
            page.strokes = [InkStroke(points: [InkPoint(x: 385, y: 58, pressure: 0.5), InkPoint(x: 397, y: 72, pressure: 0.8), InkPoint(x: 426, y: 39, pressure: 0.6)], colorHex: "#3869B2", width: 3)]
            page.body = "Welcome to iNotes\n\nA quiet, native home for your notes.\n\n• Organize workbooks into chapters, nested topics, and pages.\n• Type rich text and write over or alongside it with your pen.\n• Use pen, pencil, marker, highlighter, and Text on the same page.\n• Choose dotted, grid, ruled, or blank paper; your choice saves with the page.\n• Search by folder name or page tag, or keep a page in Favorites.\n• Auto Save is on by default. In Notebook defaults, turn it off to save changes with Save or ⌘S.\n\nWorkbook history\nOpen Version History to preview a saved version or recover a copy. Connect a folder in Automatic backups to keep a separate history. To move notes to another device, export a library backup and import it there.\n\nKeyboard\n⌘N — New page\n⌘S — Save now\n⌘B / ⌘I — Bold / Italic\n⌘F — Search\n\nMake yourself at home."
            try library.update(page)
        }
    }
}

#if os(macOS)
extension NotesStore {
    /// Reopen the committed index from scratch so persistence checks exercise
    /// the new repository, including every referenced data object.
    func savedArchiveForDiagnostics() throws -> Data {
        guard let saved = try WorkbookRepository(url: libraryURL).load() else { throw LibraryError.nodeNotFound }
        return try LibraryArchive.encode(saved)
    }

    func selectWelcomePageForDiagnostics() throws {
        guard let page = library.nodes.first(where: { $0.kind == .sheet && !$0.isTrashed }),
              let parent = page.parentID else { throw LibraryError.nodeNotFound }
        chooseFolder(parent, directPagesOnly: true)
    }

    private static func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        guard try condition() else { throw NSError(domain: "iNotes.AutosaveChecks", code: 1,
                                                    userInfo: [NSLocalizedDescriptionKey: message]) }
    }

    private static func wait(_ message: String, for condition: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 5)
        while !condition() && Date() < deadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        try check(condition(), message)
    }

    private static func hold(_ queue: DispatchQueue) -> DispatchSemaphore {
        let gate = DispatchSemaphore(value: 0)
        queue.async { _ = gate.wait(timeout: .now() + 12) }
        return gate
    }

    static func verifyScheduledWrites() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-autosave-\(UUID())")
        let suite = "io.inotes.autosave.\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer {
            preferences.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let store = NotesStore(directory: root.appendingPathComponent("local"), preferences: preferences, backupInterval: .milliseconds(180))
        try store.selectWelcomePageForDiagnostics()
        guard let id = store.selectedSheet?.id else { throw LibraryError.nodeNotFound }
        let reader = WorkbookRepository(url: store.libraryURL)
        let gate = hold(store.writer.queue)
        defer { gate.signal() }
        store.rename(id, to: "First snapshot")
        try wait("The main loop stays available while the local writer is held") { store.savingRequest != nil }
        store.rename(id, to: "Latest snapshot")
        try wait("The second debounce expires while the first snapshot is queued") { store.saveTask == nil }
        try check(store.dirty, "Queued snapshots must keep unsaved edits dirty")
        gate.signal()
        try wait("The latest queued edit eventually becomes durable") { !store.dirty }
        try check(try reader.load()?.node(id: id)?.title == "Latest snapshot", "The latest revision reaches the disk")
        try check(try reader.recoverBackup().node(id: id)?.title == "First snapshot", "The prior revision is recoverable")

        let manualGate = hold(store.writer.queue)
        defer { manualGate.signal() }
        store.rename(id, to: "Manual first")
        store.saveNow()
        for _ in 0..<5 { store.saveNow() }
        try check(store.dirty && store.savingRequest?.revision == store.editRevision && store.pendingManualRequest == nil,
                  "Save returns while the writer is held and repeats share the in-flight revision")
        store.rename(id, to: "Manual second")
        store.saveNow()
        store.rename(id, to: "Manual latest")
        store.saveNow()
        try check(store.pendingManualRequest?.revision == store.editRevision && store.saveTask == nil,
                  "Later requests coalesce behind the busy writer without waiting on the main thread")
        manualGate.signal()
        try wait("The last manual request becomes durable") { !store.dirty }
        try check(try reader.load()?.node(id: id)?.title == "Manual latest", "The latest accepted edit is durable")
        try check(try reader.recoverBackup().node(id: id)?.title == "Manual first",
                  "Intermediate requests did not rotate in another recovery revision")
        for _ in 0..<5 { store.saveNow() }
        try check(store.savingRequest == nil && store.pendingManualRequest == nil && store.saveTask == nil,
                  "Clean Save neither schedules nor enqueues a write")

        store.rename(id, to: "Automatic before explicit")
        store.startBackgroundSave()
        store.rename(id, to: "Explicit save")
        try check(store.flush(), "An explicit save drains an older queued snapshot")
        store.rename(id, to: "Still dirty")
        var reachedMainQueue = false
        DispatchQueue.main.async { reachedMainQueue = true }
        try wait("Previously queued save callbacks are delivered") { reachedMainQueue }
        try check(store.dirty && store.saveStatus == "Saving…", "An old receipt must not mark the next edit saved")
        try check(try reader.load()?.node(id: id)?.title == "Explicit save", "An older write cannot follow a newer explicit save")

        let folder = root.appendingPathComponent("provider", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store.driveFolder = folder
        let target = HistoryTarget.folder(.googleDrive)
        let queue = store.historyQueues[target]!
        let providerGate = hold(queue)
        defer { providerGate.signal() }
        try check(store.flush(), "The pending edit saves before a scheduled folder version")
        try wait("A scheduled backup leaves the main loop available while its writer is held") {
            store.backupStatus(for: .googleDrive) == "Saving workbook versions…"
        }
        store.rename(id, to: "Edited during folder backup")
        try check(store.flush(), "Local saves continue while a provider is busy")
        providerGate.signal()
        try wait("The earlier provider write completes") { store.lastBackup != nil }
        try check(store.backupNeedsWrite.contains(target), "The earlier snapshot cannot mark later changes backed up")
        try wait("The next scheduled checkpoint completes") { !store.backupNeedsWrite.contains(target) }
        guard let workbook = store.library.roots.first?.id, let history = store.history(for: target) else {
            throw LibraryError.nodeNotFound
        }
        let revisions = try history.revisions(for: workbook)
        let titles = try revisions.map { try history.restore($0.id, of: workbook).node(id: id)?.title }
        try check(titles == ["Edited during folder backup", "Still dirty"], "Both verified revisions match their durable receipts")

        let disconnectGate = hold(queue)
        defer { disconnectGate.signal() }
        store.rename(id, to: "Disconnected write")
        try check(store.flush(), "A new folder backup can be scheduled")
        try wait("The next backup is pending on the writer") {
            store.backupStatus(for: .googleDrive) == "Saving workbook versions…"
        }
        store.disconnectDrive()
        disconnectGate.signal()
        queue.sync {}
        try check(try history.revisions(for: workbook) == revisions && store.backupStatus(for: .googleDrive) == "Not connected",
                  "Disconnect cancels a queued write to the former destination")

        var external = try reader.load()!
        try external.rename(id: id, title: "External edit")
        try reader.save(external)
        store.rename(id, to: "Local conflict")
        try wait("An automatic save reports an external modification") { store.errorMessage != nil }
        try check(store.dirty && store.selectedSheet?.title == "Local conflict", "A failed autosave preserves local edits")
        try check(try reader.load()?.node(id: id)?.title == "External edit", "A failed autosave preserves the external file")

        // Finish the write while the main actor still holds its success receipt.
        // A synchronous flush can then encounter an external edit, and the
        // user's retry owns a new request for the very same local revision.
        let retryStore = NotesStore(directory: root.appendingPathComponent("local"), preferences: preferences)
        retryStore.driveFolder = folder
        retryStore.rename(id, to: "Manual revision")
        retryStore.saveNow()
        retryStore.writer.queue.sync {}
        var changed = try reader.load()!
        try changed.rename(id: id, title: "External after manual save")
        try reader.save(changed)
        retryStore.setAutoSaveEnabled(false)
        try check(!retryStore.flush() && retryStore.dirty, "A later external edit blocks explicit flush")
        try check(retryStore.showsUnsavedIndicator(for: id), "A failed current flush keeps its page marked despite an older callback for the same revision")
        try check(try retryStore.writer.durableSnapshot().node(id: id)?.title == "Manual revision"
                  && retryStore.backupNeedsWrite.contains(.folder(.googleDrive)),
                  "A failed flush retains its preceding successful snapshot for folder backup")
        let retryGate = hold(retryStore.writer.queue)
        defer { retryGate.signal() }
        retryStore.saveNow()
        var oldReceiptDelivered = false
        DispatchQueue.main.async { oldReceiptDelivered = true }
        try wait("The obsolete success callback has drained") { oldReceiptDelivered }
        try check(retryStore.dirty && retryStore.savingRequest != nil,
                  "An old success cannot acknowledge a retry of the same revision")
        retryGate.signal()
        try wait("The retry receives its own result") { retryStore.savingRequest == nil }
        try check(retryStore.dirty && retryStore.errorMessage != nil, "A failed retry keeps local changes")
        try check(try reader.load()?.node(id: id)?.title == "External after manual save",
                  "Manual retries preserve external changes")
        try verifyManualOnlyWrites(in: root)
    }

    private static func verifyManualOnlyWrites(in root: URL) throws {
        let suite = "io.inotes.manual-save.\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        let directory = root.appendingPathComponent("manual-library")
        let store = NotesStore(directory: directory, preferences: preferences, backupInterval: .milliseconds(480))
        try store.selectWelcomePageForDiagnostics()
        guard let id = store.sheetID else { throw LibraryError.nodeNotFound }
        let reader = WorkbookRepository(url: store.libraryURL)
        try check(store.autoSaveEnabled, "Auto Save is enabled for a new preference domain")

        let provider = root.appendingPathComponent("manual-provider", isDirectory: true)
        try FileManager.default.createDirectory(at: provider, withIntermediateDirectories: true)
        store.driveFolder = provider
        store.rename(id, to: "Saved before switching off")
        try check(store.flush() && store.backupTasks[.folder(.googleDrive)] != nil,
                  "A durable snapshot schedules a backup before the next edit")
        let savedBytes = try store.savedArchiveForDiagnostics()
        store.rename(id, to: "Pending at switch-off")
        guard let originalDeadline = store.scheduledSave else {
            throw LibraryError.invalidData("Expected a pending debounce before switching off Auto Save.")
        }
        store.setAutoSaveEnabled(false)
        store.rename(id, to: "Unrequested edit")
        store.handleSceneDeactivation(background: false)
        store.handleSceneDeactivation(background: true)
        // Observe past the actual former debounce while the provider's queued task starts.
        while ContinuousClock.now <= originalDeadline { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        try check(store.dirty && store.saveTask == nil && store.savingRequest == nil,
                  "Editing, idle, inactivity and backgrounding leave manual-only edits pending")
        try check(try store.savedArchiveForDiagnostics() == savedBytes,
                  "The canceled debounce and scene callbacks leave the primary archive byte-for-byte intact")
        try wait("The queued provider backs up the previously saved snapshot") { store.lastBackup != nil }
        guard let history = store.history(for: .folder(.googleDrive)),
              let workbook = store.library.roots.first?.id,
              let saved = try reader.load()?.workbookSnapshots(among: [workbook]).first else {
            throw LibraryError.nodeNotFound
        }
        let revisions = try history.revisions(for: workbook)
        try check(revisions.count == 1 && (try history.restore(revisions[0].id, of: workbook)) == saved.library,
                  "A provider scheduled before the edit copies only the durable workbook")
        store.disconnectDrive()
        try check(!store.prepareForQuit() && store.dirty && (try store.savedArchiveForDiagnostics()) == savedBytes,
                  "A quit without the user's Save leaves the unsaved edit in memory")

        let gate = hold(store.writer.queue)
        defer { gate.signal() }
        store.rename(id, to: "Requested first")
        store.saveNow()
        store.rename(id, to: "Requested second")
        store.saveNow()
        store.rename(id, to: "Typed after Save")
        gate.signal()
        try wait("Both explicitly requested revisions finish on the serial writer") { store.savingRequest == nil }
        try check(store.dirty && store.selectedSheet?.title == "Typed after Save" && store.saveTask == nil,
                  "An older manual receipt preserves the newer unsaved edit")
        try check(try reader.load()?.node(id: id)?.title == "Requested second" &&
                  reader.recoverBackup().node(id: id)?.title == "Requested first",
                  "A queued manual request writes the exact captured revision and its predecessor")

        let relaunched = NotesStore(directory: directory, preferences: preferences)
        try check(!relaunched.autoSaveEnabled && relaunched.selectedSheet?.title == "Requested second",
                  "Relaunch restores manual-only mode and opens the most recent requested save")
        store.saveNow()
        store.rename(id, to: "Later unrequested edit")
        store.handleSceneDeactivation(background: true)
        try check(store.dirty && (try reader.load()?.node(id: id)?.title) == "Typed after Save",
                  "Background drains an explicitly submitted write while keeping subsequent edits in memory")
        try check(!store.prepareForQuit() && store.selectedSheet?.title == "Later unrequested edit",
                  "A newer unrequested edit still requires a decision on quit")
        try check(store.prepareForQuit(saveUnsaved: true) && !store.dirty &&
                  (try reader.load()?.node(id: id)?.title) == "Later unrequested edit",
                  "An explicit Save on quit persists the remaining edit")

        // Hold both main-actor receipts until quit to exercise draining a pending request.
        store.rename(id, to: "Manual before quit")
        store.saveNow()
        store.rename(id, to: "Requested before quit")
        store.saveNow()
        try check(store.prepareForQuit() && !store.dirty &&
                  (try reader.load()?.node(id: id)?.title) == "Requested before quit",
                  "Quit drains an already requested save even when it was queued behind another write")
        store.rename(id, to: "Pending when Auto Save resumes")
        store.setAutoSaveEnabled(true)
        try wait("Re-enabling Auto Save persists the dirty library") { !store.dirty }
        try check(try reader.load()?.node(id: id)?.title == "Pending when Auto Save resumes",
                  "The re-enabled autosave writes the pending edit")

        guard let previousStart = store.lastBackgroundSave else { throw LibraryError.nodeNotFound }
        let attachment = NoteAttachment(filename: "large-page.bin", data: Data(repeating: 8, count: 6 * 1024 * 1024))
        try check(store.update(id) { $0.attachments = [attachment] }, "Accept a larger library for autosave spacing")
        guard let largeDeadline = store.scheduledSave else { throw LibraryError.nodeNotFound }
        try check(previousStart.duration(to: largeDeadline) >= .seconds(8),
                  "The changed archive size immediately expands the interval for automatic saves")
        store.handleSceneDeactivation(background: false)
        try check(store.dirty && store.scheduledSave == largeDeadline,
                  "Transient inactivity preserves the size-aware schedule")
        try check(store.prepareForQuit() && !store.dirty, "Quitting with Auto Save on flushes a large pending edit")
        try verifyProviderSnapshotOrdering(in: root)
        try verifyUnsavedIndicators(in: root)
    }

    private static func verifyUnsavedIndicators(in root: URL) throws {
        let suite = "io.inotes.unsaved-indicators.\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.set(false, forKey: "autoSaveEnabled")
        let directory = root.appendingPathComponent("indicators")
        let store = NotesStore(directory: directory, preferences: preferences)
        func expect(_ expected: Set<UUID>, _ description: String) throws {
            let actual = Set(store.library.nodes.map(\.id).filter { store.showsUnsavedIndicator(for: $0) })
            try check(actual == expected, description)
        }
        try store.selectWelcomePageForDiagnostics()
        guard let pageA = store.selectedSheet, let chapter = pageA.parentID,
              let workbook = store.library.node(id: chapter)?.parentID else { throw LibraryError.nodeNotFound }
        let a = pageA.id
        try expect([workbook, chapter, a], "The initial manual-only notebook is unsaved")
        store.create(.topic, title: "Nested topic", parent: chapter)
        guard let topic = store.folderID else { throw LibraryError.nodeNotFound }
        store.create(.sheet, parent: topic)
        guard let b = store.sheetID else { throw LibraryError.nodeNotFound }
        try check(store.flush(), "Save both initial pages")
        try expect([], "The saved outline starts clean")

        let first = hold(store.writer.queue)
        defer { first.signal() }
        store.setAutoSaveEnabled(true)
        store.rename(a, to: "First request")
        try expect([], "Auto Save hides indicators during debounce")
        store.setAutoSaveEnabled(false)
        try expect([workbook, chapter, a], "Switching off immediately reveals the existing dirty page and ancestors")
        store.saveNow()
        let firstRevision = store.editRevision
        let second = hold(store.writer.queue)
        defer { second.signal() }
        store.rename(b, to: "Second request")
        store.saveNow()
        try expect([workbook, chapter, topic, a, b], "In-flight and queued requests keep both paths marked")
        first.signal()
        try wait("The first page receives its local save receipt") { store.lastSaved?.revision == firstRevision }
        try expect([workbook, chapter, topic, b], "An older success clears just its page while its sibling is pending")
        store.rename(a, to: "Typed after both requests")
        second.signal()
        try wait("The explicitly requested second page becomes durable") { store.savingRequest == nil }
        try expect([workbook, chapter, a], "A newer edit to the first page outlives the second page's save")

        let owner = UUID()
        store.stageTags("draft", for: b, owner: owner)
        try expect([workbook, chapter, topic, a, b], "A pending tag draft adds its page and ancestor path")
        store.stageTags("", for: b, owner: owner)
        try expect([workbook, chapter, a], "Reverting the tag draft immediately clears just that path")
        store.stageTags("saved tag", for: b, owner: owner)
        store.saveNow()
        try wait("Manual Save accepts and persists the tag draft") { !store.hasUnsavedChanges }
        try expect([], "Saving clears committed edits and pending tag indicators")
        let reopened = NotesStore(directory: directory, preferences: preferences)
        try check(!reopened.showsUnsavedIndicator(for: b) && reopened.library.node(id: b)?.tags == ["saved tag"],
                  "Reopen starts clean with the saved tag bytes")

        store.create(.chapter, title: "Destination", parent: workbook)
        guard let destination = store.folderID else { throw LibraryError.nodeNotFound }
        try expect([workbook, destination], "A new chapter marks itself and its workbook")
        try check(store.flush(), "Save the destination chapter")
        store.move(b, to: destination)
        try expect([workbook, chapter, topic, destination, b], "Moving a page marks its old and new ancestor paths")
        try check(store.flush(), "Save the moved page")
        store.trash(b)
        try expect([workbook, destination, b], "Trash marks only the removed page and its current ancestors")
        try check(store.flush(), "Save the trashed page")
        store.emptyTrash()
        try expect([workbook, destination], "Permanent removal marks its surviving ancestors")
        try check(!store.showsUnsavedIndicator(for: b) && store.flush(), "A deleted page cannot retain an indicator")
        try expect([], "Saving the deletion clears the surviving folder indicators")
        print("Per-page and ancestor unsaved indicators passed, including gated save receipts, tag drafts and hierarchy changes.")
    }

    private static func verifyProviderSnapshotOrdering(in root: URL) throws {
        let suite = "io.inotes.provider-order.\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        let store = NotesStore(directory: root.appendingPathComponent("provider-order-library"), preferences: preferences,
                               backupInterval: .milliseconds(480))
        try store.selectWelcomePageForDiagnostics()
        guard let workbook = store.library.roots.first?.id, let page = store.selectedSheet else { throw LibraryError.nodeNotFound }
        let folder = root.appendingPathComponent("provider-order-folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store.rememberBackupFolder(folder, for: .googleDrive)
        defer { store.disconnectDrive() }
        try wait("A newly connected destination receives the durable snapshot") { store.lastBackup != nil }
        guard let history = store.history(for: .folder(.googleDrive)) else { throw LibraryError.nodeNotFound }
        func titles() throws -> [String] {
            try history.revisions(for: workbook).compactMap { try history.restore($0.id, of: workbook).node(id: page.id)?.title }
        }

        store.setAutoSaveEnabled(false)
        store.rename(page.id, to: "Unsaved transient edit")
        store.backupNow(to: .googleDrive, workbookID: workbook)
        try wait("Manual checkpoint finishes asynchronously") { store.backupTasks[.folder(.googleDrive)] == nil }
        try check(try titles() == [page.title] && store.dirty, "Manual checkpoint reads only durable changes")

        store.rename(page.id, to: "Intermediate save")
        try check(store.flush(), "First edit becomes durable")
        store.rename(page.id, to: "Final coalesced save")
        try check(store.flush(), "Second edit becomes durable")
        try check(try titles() == [page.title], "Intermediate local saves do not produce immediate history writes")
        try wait("The cadence writes the latest durable checkpoint") { store.backupTasks[.folder(.googleDrive)] == nil }
        try check(try titles() == ["Final coalesced save", page.title], "The timer coalesces successive durable saves")
    }

    static func waitForHistoryDiagnostics(_ operation: () -> Bool) throws {
        try wait("Workbook history task completes", for: operation)
    }

    func completedHistoryDiagnostics(_ destination: BackupDestination) -> Bool {
        backupTasks[.folder(destination)] == nil || backupStatus(for: destination).contains("Retrying")
    }

    func historyDiagnostics(_ destination: BackupDestination) -> WorkbookHistory? {
        history(for: .folder(destination))
    }
}

@MainActor
enum BackupDiagnostics {
    static func run() throws -> String {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-backup-check-\(UUID())")
        let suite = "io.inotes.backup-diagnostics.\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer {
            preferences.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        func require(_ value: @autoclosure () throws -> Bool, _ reason: String) throws {
            if try !value() { throw NSError(domain: "iNotes.BackupDiagnostics", code: 1, userInfo: [NSLocalizedDescriptionKey: reason]) }
        }
        let google = root.appendingPathComponent("Google", isDirectory: true)
        let cloud = root.appendingPathComponent("iCloud", isDirectory: true)
        for folder in [google, cloud] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        let store = NotesStore(directory: root.appendingPathComponent("Library"), preferences: preferences,
                               backupInterval: .milliseconds(450))
        guard let book = store.library.roots.first?.id else { throw LibraryError.nodeNotFound }
        store.rememberBackupFolder(google, for: .googleDrive)
        store.rememberBackupFolder(cloud, for: .iCloudDrive)
        try NotesStore.waitForHistoryDiagnostics { store.lastBackup != nil && store.lastICloudBackup != nil }
        try require(preferences.data(forKey: BackupDestination.googleDrive.bookmarkKey) != nil
                    && preferences.data(forKey: BackupDestination.iCloudDrive.bookmarkKey) != nil,
                    "Folder permissions persist independently")
        if BackupFolderAccess.isKnownNonSandboxed {
            let fallback = try BackupFolderAccess(url: google).bookmark(scopedCreator: { _ in throw CocoaError(.fileReadNoPermission) })
            try require(BackupFolderAccess.isOrdinaryBookmark(fallback), "Forced scoped failures use ordinary bookmarks outside the sandbox")
            let restoredFallback = try BackupFolderAccess.restore(fallback)
            let proof = restoredFallback.access.url.appendingPathComponent("ordinary-bookmark-proof.txt")
            try Data("fallback access proof".utf8).write(to: proof, options: .atomic)
            try require(try String(contentsOf: proof, encoding: .utf8) == "fallback access proof", "The fallback restores real writable access")
        }
        let restored = NotesStore(directory: root.appendingPathComponent("Library"), preferences: preferences)
        try require(restored.driveFolder?.resolvingSymlinksInPath() == google.resolvingSymlinksInPath()
                    && restored.iCloudFolder?.resolvingSymlinksInPath() == cloud.resolvingSymlinksInPath(),
                    "Both folder bookmarks reopen after restarting")
        guard let googleHistory = store.historyDiagnostics(.googleDrive), let cloudHistory = store.historyDiagnostics(.iCloudDrive) else {
            throw LibraryError.nodeNotFound
        }
        try require(restored.managedBackupDirectory(for: .googleDrive)?.resolvingSymlinksInPath().path
                    == googleHistory.directory.resolvingSymlinksInPath().path, "Workbook history ownership survives relaunch")
        store.backupNow(to: .googleDrive, workbookID: book)
        try NotesStore.waitForHistoryDiagnostics { store.completedHistoryDiagnostics(.googleDrive) }
        try require(try googleHistory.revisions(for: book).count == 1, "Rechecking a workbook skips identical versions")

        try store.selectWelcomePageForDiagnostics()
        guard let sheet = store.selectedSheet else { throw LibraryError.nodeNotFound }
        store.iCloudFolder = root.appendingPathComponent("Unavailable")
        store.update(sheet.id) { $0.body = "A new durable workbook edit" }
        try require(store.prepareForQuit(), "An offline provider cannot block the primary save")
        try NotesStore.waitForHistoryDiagnostics { store.backupStatus(for: .iCloudDrive).contains("Retrying") }
        try NotesStore.waitForHistoryDiagnostics { store.completedHistoryDiagnostics(.googleDrive) }
        let googleEntries = try googleHistory.revisions(for: book)
        try require(googleEntries.count == 2 && (try cloudHistory.revisions(for: book)).count == 1,
                    "One destination succeeding does not change the other history")
        try require(try googleHistory.restore(googleEntries[0].id, of: book).node(id: sheet.id)?.body == "A new durable workbook edit",
                    "A folder version restores the exact latest saved page")
        store.iCloudFolder = cloud
        store.backupNow(to: .iCloudDrive)
        try NotesStore.waitForHistoryDiagnostics { store.completedHistoryDiagnostics(.iCloudDrive) }
        try require(try cloudHistory.revisions(for: book).count == 2, "A repaired destination can retry without discarding versions")
        for index in 0..<22 {
            store.update(sheet.id) { $0.body = "Rotating workbook version \(index)" }
            try require(store.flush(), "Checkpoint uses the durable primary")
            store.backupNow(to: .googleDrive, workbookID: book)
            try NotesStore.waitForHistoryDiagnostics { store.completedHistoryDiagnostics(.googleDrive) }
        }
        let retained = try googleHistory.revisions(for: book)
        try require(retained.count == 20, "Same-day edits retain the twenty most recent versions")
        try require(try googleHistory.restore(retained[0].id, of: book).node(id: sheet.id)?.body == "Rotating workbook version 21",
                    "Rotation preserves the newest complete revision")
        try require(try cloudHistory.revisions(for: book).count <= 20, "Cloud history has independent retention")
        store.disconnectDrive()
        try require(store.driveFolder == nil && store.iCloudFolder == cloud && preferences.data(forKey: BackupDestination.iCloudDrive.bookmarkKey) != nil, "Disconnecting Google preserves iCloud connection and permission")
        store.disconnectBackup(.iCloudDrive)
        restored.disconnectDrive()
        restored.disconnectBackup(.iCloudDrive)
        return "Workbook history checks passed: independent destinations, bookmarks on relaunch, duplicate suppression, bounded rotation, durable restore, offline provider isolation and retry"
    }
}
#endif

private func coordinateWorkbookFolder<T>(_ folder: URL, writing: @escaping () throws -> T) throws -> T {
    var result: Result<T, Error>?
    var coordinationError: NSError?
    NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: folder, options: .forMerging,
                                                      error: &coordinationError) { _ in
        result = Result { try writing() }
    }
    if let coordinationError { throw coordinationError }
    guard let result else { throw CocoaError(.fileWriteUnknown) }
    return try result.get()
}
