import SwiftUI
import NotesCore
import Darwin
#if os(macOS)
import AppKit
#endif

enum LibraryFilter: String, CaseIterable { case all = "All pages", favorites = "Favorites", trash = "Trash" }

/// Each repository operation runs on one queue, including the compare-and-replace
/// against the bytes read on the previous operation. Only snapshots and results
/// cross the queue boundary.
private final class LocalLibraryWriter: @unchecked Sendable {
    let queue = DispatchQueue(label: "io.inotes.local-save", qos: .utility)
    private let repository: LibraryRepository
    private var lastResult: (id: UUID, value: Result<Void, Error>)?

    init(url: URL) { repository = LibraryRepository(url: url) }

    func load() throws -> NoteLibrary? { try queue.sync { try repository.load() } }
    func hasBackup() -> Bool { queue.sync { (try? repository.recoverBackup()) != nil } }
    func restore() throws -> NoteLibrary { try queue.sync { try repository.restoreFromBackup() } }
    func save(_ snapshot: NoteLibrary) throws { try queue.sync { try repository.save(snapshot) } }

    func autosave(_ snapshot: NoteLibrary, id: UUID, completion: @escaping @MainActor @Sendable (Result<Void, Error>) -> Void) {
        queue.async { [self] in
            let result = Result { try repository.save(snapshot) }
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
    @Published var library = NoteLibrary()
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
    private let writer: LocalLibraryWriter
    private let backupQueue = DispatchQueue(label: "io.inotes.folder-backup", qos: .utility)
    private let preferences: UserDefaults
    private let backupOwnerID: UUID
    let libraryURL: URL
    let workspaceCacheURL: URL
    private static let workspaceCacheQueue = DispatchQueue(label: "io.inotes.workspace-cache", qos: .utility)
    private var rememberedPageID: UUID?
    private var pendingCacheWrite: DispatchWorkItem?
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
    private var lastSaved: SaveRequest?
    private var lastEditTime: ContinuousClock.Instant?
    private var backupTasks: [BackupDestination: Task<Void, Never>] = [:]
    private var backupNeedsWrite: Set<BackupDestination> = []
    // Back up now can verify a newer in-memory revision while an older local save completes.
    private var verifiedBackupRevision: [BackupDestination: UInt64] = [:]
    private var backupRetryAfter: [BackupDestination: Date] = [:]
    private var backupAccesses: [BackupDestination: BackupFolderAccess] = [:]
    private var backupSessionOnly: Set<BackupDestination> = []
    private var backupPermissionErrors: [BackupDestination: String] = [:]
    private var canSave = true
    private var serializedBytes = 0

    init(directory: URL? = nil, preferences: UserDefaults = .standard) {
        self.preferences = preferences
        self.autoSaveEnabled = (preferences.object(forKey: "autoSaveEnabled") as? Bool) ?? true
        self.notebookDefaults = NotebookDefaults.load(from: preferences)
        let base: URL
        let cacheRoot: URL
        if let override = directory ?? ProcessInfo.processInfo.environment["INOTES_DATA_DIR"].map({
            URL(fileURLWithPath: $0, isDirectory: true)
        }) {
            base = override
            cacheRoot = override.appendingPathComponent("Caches", isDirectory: true)
        } else {
            base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("iNotes", isDirectory: true)
            cacheRoot = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        }
        workspaceCacheURL = cacheRoot.appendingPathComponent("iNotes", isDirectory: true).appendingPathComponent("LastPage")
        libraryURL = base.appendingPathComponent("Library.json")
        // A separate identity per local library keeps QA libraries and other
        // installations from rotating each other's history in a shared folder.
        let ownerKey = "backup.owner.\(libraryURL.standardizedFileURL.path)"
        if let value = preferences.string(forKey: ownerKey), let existing = UUID(uuidString: value) {
            backupOwnerID = existing
        } else {
            let created = UUID()
            backupOwnerID = created
            preferences.set(created.uuidString, forKey: ownerKey)
        }
        writer = LocalLibraryWriter(url: libraryURL)
        do {
            if let saved = try writer.load() {
                library = saved
                nodePositions = Self.positions(in: saved)
                lastSaved = SaveRequest(revision: editRevision, snapshot: saved)
                serializedBytes = try LibraryArchive.encode(saved).count
                saveStatus = "Saved on this device"
            } else {
                try makeWelcome()
                recordNodeEdits(nil, in: library)
                serializedBytes = try LibraryArchive.encode(library).count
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
        let url = workspaceCacheURL
        let cachedID = Self.workspaceCacheQueue.sync { () -> UUID? in
            guard let bytes = try? BoundedFileReader.read(from: url, maximumBytes: 36), bytes.count == 36,
                  let string = String(data: bytes, encoding: .utf8) else { return nil }
            return UUID(uuidString: string)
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
        let url = workspaceCacheURL
        try Self.workspaceCacheQueue.sync {
            guard unlink(url.path) == 0 || errno == ENOENT else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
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
        let hits: Set<UUID>? = search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil : Set(library.search(search, includingTrash: filter == .trash).map(\.id))
        let scopedIDs = hits == nil && filter == .all
            ? folderID.map { library.subtreeIDs(rootID: $0) } : nil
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

    func create(_ kind: NoteKind, title: String = "", parent: UUID?,
                usingTemplate choice: NewPageTemplateChoice = .workbookDefault) {
        var createdID: UUID?
        let defaults = notebookDefaults
        if mutate({ library in
            createdID = try library.create(kind: kind, title: title, parentID: parent, usingTemplate: choice,
                                           blankPaper: (defaults.paper, defaults.template, defaults.guideStyle))
        }), let id = createdID {
            filter = .all; search = ""
            if kind == .sheet { folderID = parent; sheetID = id }
            else { folderID = id; sheetID = nil }
        }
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
            _ = try LibraryArchive.encode(candidate)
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
            let size = try LibraryArchive.sizeAfterUpdatingNode(at: index, from: library, to: updatedLibrary,
                                                               previousSize: serializedBytes)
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
        var size = serializedBytes
        var changed: [Int] = []
        do {
            for id in ids {
                guard let tags = tagDrafts[id]?.tags,
                      let index = candidate.nodes.firstIndex(where: { $0.id == id }) else { continue }
                var page = candidate.nodes[index]
                guard !page.isTrashed, page.tags != tags else { continue }
                page.tags = tags
                let previous = candidate
                try candidate.update(page)
                size = try LibraryArchive.sizeAfterUpdatingNode(at: index, from: previous, to: candidate, previousSize: size)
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
    func duplicate(_ id: UUID) {
        var newID: UUID?
        if mutate({ newID = try $0.duplicate(id: id) }) { sheetID = newID }
    }
    func move(_ id: UUID, to parent: UUID) {
        if mutate({ try $0.move(id: id, to: parent) }) {
            chooseFolder(parent)
            if library.node(id: id)?.kind == .sheet { sheetID = id }
        }
    }

    @discardableResult
    func reorderSheet(_ id: UUID, before siblingID: UUID?) -> Bool {
        guard let page = library.node(id: id), page.kind == .sheet, let parent = page.parentID else { return false }
        return reorder(id, in: parent, relativeTo: siblingID, after: false)
    }

    /// Resolve both ends at drop time. A chapter stays in its workbook and a
    /// page stays in its immediate chapter or topic, even if navigation changed.
    @discardableResult
    func reorderSibling(_ id: UUID, in parentID: UUID, relativeTo targetID: UUID, after: Bool) -> Bool {
        guard canReorderSiblings else { return false }
        return reorder(id, in: parentID, relativeTo: targetID, after: after)
    }

    private func reorder(_ id: UUID, in parent: UUID, relativeTo targetID: UUID?, after: Bool) -> Bool {
        guard canSave else { return false }
        do {
            var candidate = library
            guard let change = try candidate.reorderSibling(id, in: parent, relativeTo: targetID, after: after,
                                                             previousSize: serializedBytes) else { return false }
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
            serializedBytes = try knownSize ?? LibraryArchive.encode(candidate).count
            editRevision &+= 1
            recordNodeEdits(editedIndices, in: candidate)
            library = candidate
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

    private func scheduleAutosave() {
        guard autoSaveEnabled, pendingManualRequest == nil else { return }
        let quiet = (lastEditTime ?? .now).advanced(by: .milliseconds(650))
        // A short pause shouldn't rewrite a 64 MiB archive every four seconds.
        // Space recurring saves by the serialized primary's size at 1 MiB/s.
        let spacing = Duration.seconds(max(4.0, Double(serializedBytes) / (1024 * 1024)))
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
        lastSaved = request
        for destination in BackupDestination.allCases where needsBackup(request.revision, at: destination) {
            backupNeedsWrite.insert(destination)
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
            serializedBytes = try LibraryArchive.encode(library).count
            lastSaved = SaveRequest(revision: editRevision, snapshot: library)
            canSave = true
            recoveryAvailable = false
            dirty = false
            saveStatus = "Previous version restored"
            errorMessage = nil
            restoreWorkspaceFromCache()
        } catch { errorMessage = error.localizedDescription }
    }

    func importArchive(_ data: Data) {
        do {
            let incoming = try LibraryArchive.decode(data)
            var roots: [UUID] = []
            if mutate({ roots = try $0.merge(incoming) }) {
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

    func backupNow(to destination: BackupDestination) {
        backupTasks.removeValue(forKey: destination)?.cancel()
        performBackup(to: destination, reportFailure: true)
    }

    @discardableResult
    private func performBackup(to destination: BackupDestination, reportFailure: Bool) -> ManagedBackupResult? {
        guard let write = backupWrite(to: destination, snapshot: library) else { return nil }
        let result = Result { try backupQueue.sync(execute: write) }
        return finishBackup(result, to: destination, revision: editRevision, snapshotDate: library.modifiedAt,
                            reportFailure: reportFailure)
    }

    private func backupWrite(to destination: BackupDestination, snapshot: NoteLibrary) -> (@Sendable () throws -> ManagedBackupResult)? {
        guard let folder = backupFolder(for: destination) else { return nil }
        return { [access = backupAccesses[destination], backupOwnerID, canSave] in
            guard canSave else { throw RepositoryError.recoveryRequired }
            return try withExtendedLifetime(access) {
                try ManagedBackupWriter.write(LibraryArchive.encode(snapshot), to: folder, ownerID: backupOwnerID)
            }
        }
    }

    private func needsBackup(_ revision: UInt64, at destination: BackupDestination) -> Bool {
        verifiedBackupRevision[destination].map { revision > $0 } ?? true
    }

    @discardableResult
    private func finishBackup(_ write: Result<ManagedBackupResult, Error>, to destination: BackupDestination,
                              revision: UInt64, snapshotDate: Date, reportFailure: Bool) -> ManagedBackupResult? {
        do {
            let result = try write.get()
            let now = Date()
            verifiedBackupRevision[destination] = revision
            let latest = revision >= (lastSaved?.revision ?? editRevision)
            // Relaunch compares modifiedAt with this date. Never mark edits
            // made during a provider write as already backed up.
            let backedUpThrough = revision == editRevision ? now : snapshotDate
            if destination == .googleDrive { lastBackup = backedUpThrough } else { lastICloudBackup = backedUpThrough }
            preferences.set(backedUpThrough, forKey: destination.lastBackupKey)
            if latest { backupNeedsWrite.remove(destination) }
            backupRetryAfter[destination] = latest ? nil : now.addingTimeInterval(BackupSchedule.minimumInterval)
            let history = result.cleanupWarning == nil
                ? "\(result.retainedCount) managed backups · \(ByteCountFormatter.string(fromByteCount: result.retainedBytes, countStyle: .file)). " : ""
            backupStatuses[destination] = (result.didWrite ? "Backup saved to folder. " : "Backup already current. ")
                + history + "\(destination.title) handles uploading."
                + (result.cleanupWarning.map { " Cleanup needs attention: \($0)" } ?? "")
                + (latest ? "" : " Newer edits are pending.")
                + (backupSessionOnly.contains(destination) ? " Reconnect after restarting iNotes." : "")
            if !latest { scheduleBackups() }
            return result
        } catch {
            let canRetry = lastSaved.map { needsBackup($0.revision, at: destination) } ?? false
            if canRetry {
                backupNeedsWrite.insert(destination)
                backupRetryAfter[destination] = Date().addingTimeInterval(BackupSchedule.minimumInterval)
            } else {
                backupNeedsWrite.remove(destination)
                backupRetryAfter.removeValue(forKey: destination)
            }
            if case ManagedBackupError.historyInspectionLimit = error {
                backupStatuses[destination] = error.localizedDescription
            } else if canRetry {
                backupStatuses[destination] = "Backup failed; retrying in 1 minute. Your notes remain on this device."
            } else {
                backupStatuses[destination] = "Backup failed. Choose Back up now to retry."
            }
            if reportFailure { errorMessage = "The \(destination.title) folder backup failed. Your notes remain in iNotes. \(error.localizedDescription)" }
            scheduleBackups()
            return nil
        }
    }

    func managedBackupDirectory(for destination: BackupDestination) -> URL? {
        backupFolder(for: destination).map { ManagedBackupWriter.directory(in: $0, ownerID: backupOwnerID) }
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
        // A current, read-back-verified copy must exist before the user's
        // explicit legacy cleanup. Local notes and manual exports are untouched.
        backupTasks.removeValue(forKey: destination)?.cancel()
        guard let current = performBackup(to: destination, reportFailure: false) else {
            throw LibraryError.invalidData("A current backup could not be verified. Older copies were kept. \(backupStatus(for: destination))")
        }
        let access = backupAccesses[destination]
        return try await Task.detached(priority: .utility) {
            try withExtendedLifetime(access) {
                try LegacyBackupCleanup.remove(ids, from: preview, verifiedBackupURL: current.url)
            }
        }.value
    }

    private func scheduleBackups() {
        for destination in BackupDestination.allCases {
            guard backupFolder(for: destination) != nil, backupNeedsWrite.contains(destination), backupTasks[destination] == nil else { continue }
            let delay = BackupSchedule.delay(now: Date(), lastSuccess: lastBackup(for: destination), retryAfter: backupRetryAfter[destination])
            backupTasks[destination] = Task { [weak self] in
                if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
                guard !Task.isCancelled, let self else { return }
                guard let saved = self.lastSaved, self.needsBackup(saved.revision, at: destination),
                      let write = self.backupWrite(to: destination, snapshot: saved.snapshot),
                      let request = self.backupTasks[destination] else {
                    self.backupTasks.removeValue(forKey: destination)
                    return
                }
                let revision = saved.revision
                let snapshotDate = saved.snapshot.modifiedAt
                self.backupStatuses[destination] = "Saving backup to folder…"
                let result: Result<ManagedBackupResult, Error> = await withCheckedContinuation { continuation in
                    self.backupQueue.async {
                        continuation.resume(returning: Result {
                            guard !request.isCancelled else { throw CancellationError() }
                            return try write()
                        })
                    }
                }
                // A manual backup or reconnect may already have superseded
                // this operation. Its completion belongs to the old request.
                guard !Task.isCancelled else { return }
                self.backupTasks.removeValue(forKey: destination)
                self.finishBackup(result, to: destination, revision: revision, snapshotDate: snapshotDate,
                                  reportFailure: false)
            }
        }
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
        if pendingCacheWrite != nil {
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
        for destination in BackupDestination.allCases where backupNeedsWrite.contains(destination) && backupFolder(for: destination) != nil {
            backupTasks.removeValue(forKey: destination)?.cancel()
            performBackup(to: destination, reportFailure: false)
        }
        return true
    }

    func emptyTrash() {
        let removed = library.nodes.filter { $0.isTrashed && $0.kind == .sheet }.map(\.id)
        guard mutate({ $0.emptyTrash() }) else { return }
        for pageID in removed { preferences.removeObject(forKey: zoomKey(for: pageID)) }
        sheetID = nil
    }

    func rememberDriveFolder(_ url: URL) { rememberBackupFolder(url, for: .googleDrive) }

    func rememberBackupFolder(_ url: URL, for destination: BackupDestination) {
        let access = BackupFolderAccess(url: url)
        backupTasks.removeValue(forKey: destination)?.cancel()
        verifiedBackupRevision.removeValue(forKey: destination)
        backupAccesses[destination] = access
        if destination == .googleDrive { driveFolder = url; lastBackup = nil }
        else { iCloudFolder = url; lastICloudBackup = nil }
        preferences.removeObject(forKey: destination.lastBackupKey)
        backupSessionOnly.remove(destination)
        backupRetryAfter.removeValue(forKey: destination)
        do {
            preferences.set(try access.bookmark(), forKey: destination.bookmarkKey)
            backupPermissionErrors.removeValue(forKey: destination)
        } catch {
            preferences.removeObject(forKey: destination.bookmarkKey)
            backupSessionOnly.insert(destination)
            backupPermissionErrors[destination] = BackupFolderAccess.diagnostic(error)
            errorMessage = "The \(destination.title) folder is connected for this session. Reconnect it after restarting iNotes. \(error.localizedDescription)"
        }
        if dirty {
            backupNeedsWrite.insert(destination)
            backupStatuses[destination] = "Connected. Automatic backups use your saved changes."
            scheduleBackups()
        } else {
            backupNow(to: destination)
        }
    }

    func disconnectDrive() { disconnectBackup(.googleDrive) }

    func disconnectBackup(_ destination: BackupDestination) {
        backupTasks.removeValue(forKey: destination)?.cancel()
        verifiedBackupRevision.removeValue(forKey: destination)
        backupNeedsWrite.remove(destination)
        backupRetryAfter.removeValue(forKey: destination)
        backupSessionOnly.remove(destination)
        backupPermissionErrors.removeValue(forKey: destination)
        backupAccesses.removeValue(forKey: destination)
        if destination == .googleDrive { driveFolder = nil; lastBackup = nil }
        else { iCloudFolder = nil; lastICloudBackup = nil }
        backupStatuses[destination] = "Not connected"
        preferences.removeObject(forKey: destination.bookmarkKey)
        preferences.removeObject(forKey: destination.lastBackupKey)
    }

    private func restoreBackupFolders() {
        for destination in BackupDestination.allCases {
            guard let bookmark = preferences.data(forKey: destination.bookmarkKey) else { continue }
            do {
                let restored = try BackupFolderAccess.restore(bookmark)
                backupAccesses[destination] = restored.access
                let last = preferences.object(forKey: destination.lastBackupKey) as? Date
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
                    backupNeedsWrite.insert(destination)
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
            page.body = "Welcome to iNotes\n\nA quiet, native home for your notes.\n\n• Organize workbooks into chapters, nested topics, and pages.\n• Type rich text and write over or alongside it with your pen.\n• Use pen, pencil, marker, highlighter, and Text on the same page.\n• Choose dotted, grid, ruled, or blank paper; your choice saves with the page.\n• Find anything with search, or keep a page in Favorites.\n• Auto Save is on by default. In Notebook defaults, turn it off to save changes with Save or ⌘S.\n\nGoogle Drive\nChoose a folder in Google Drive for desktop from the cloud menu. iNotes saves versioned backups there. Import a backup on another device to bring notes across.\n\nKeyboard\n⌘N — New page\n⌘S — Save now\n⌘B / ⌘I — Bold / Italic\n⌘F — Search\n\nMake yourself at home."
            try library.update(page)
        }
    }
}

#if os(macOS)
extension NotesStore {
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
        let store = NotesStore(directory: root.appendingPathComponent("local"), preferences: preferences)
        try store.selectWelcomePageForDiagnostics()
        guard let id = store.selectedSheet?.id else { throw LibraryError.nodeNotFound }
        let reader = LibraryRepository(url: store.libraryURL)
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
        let providerGate = hold(store.backupQueue)
        defer { providerGate.signal() }
        try check(store.flush(), "The pending edit saves before a scheduled folder backup")
        try wait("A scheduled backup leaves the main loop available while its writer is held") {
            store.backupStatus(for: .googleDrive) == "Saving backup to folder…"
        }
        let backedUpDate = store.library.modifiedAt
        store.rename(id, to: "Edited during folder backup")
        try check(store.flush(), "Local saves continue while a provider is busy")
        providerGate.signal()
        try wait("The earlier provider write completes") { store.lastBackup != nil }
        try check(store.lastBackup == backedUpDate && store.backupNeedsWrite.contains(.googleDrive),
                  "The earlier snapshot cannot mark later folder changes backed up")
        try check(store.prepareForQuit() && !store.backupNeedsWrite.contains(.googleDrive),
                  "Quit saves the latest provider revision")
        let backupDir = store.managedBackupDirectory(for: .googleDrive)!
        let archives = try FileManager.default.contentsOfDirectory(at: backupDir, includingPropertiesForKeys: nil)
        let titles = try archives.map { try LibraryArchive.decode(LibraryArchive.read(from: $0)).node(id: id)?.title }
        try check(titles.contains("Still dirty") && titles.contains("Edited during folder backup"),
                  "Provider history contains both complete snapshots")

        let disconnectGate = hold(store.backupQueue)
        defer { disconnectGate.signal() }
        store.lastBackup = nil
        store.rename(id, to: "Disconnected write")
        try check(store.flush(), "A new folder backup can be scheduled")
        try wait("The second backup is pending on the writer") {
            store.backupStatus(for: .googleDrive) == "Saving backup to folder…"
        }
        store.disconnectDrive()
        disconnectGate.signal()
        store.backupQueue.sync {}
        try check(try FileManager.default.contentsOfDirectory(at: backupDir, includingPropertiesForKeys: nil).count == archives.count
                  && store.backupStatus(for: .googleDrive) == "Not connected",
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
        retryStore.rename(id, to: "Manual revision")
        retryStore.saveNow()
        retryStore.writer.queue.sync {}
        var changed = try reader.load()!
        try changed.rename(id: id, title: "External after manual save")
        try reader.save(changed)
        retryStore.setAutoSaveEnabled(false)
        try check(!retryStore.flush() && retryStore.dirty, "A later external edit blocks explicit flush")
        try check(retryStore.showsUnsavedIndicator(for: id), "A failed current flush keeps its page marked despite an older callback for the same revision")
        try check(retryStore.lastSaved?.snapshot.node(id: id)?.title == "Manual revision"
                  && retryStore.backupNeedsWrite.contains(.googleDrive),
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
        let store = NotesStore(directory: directory, preferences: preferences)
        try store.selectWelcomePageForDiagnostics()
        guard let id = store.sheetID else { throw LibraryError.nodeNotFound }
        let reader = LibraryRepository(url: store.libraryURL)
        try check(store.autoSaveEnabled, "Auto Save is enabled for a new preference domain")

        let provider = root.appendingPathComponent("manual-provider", isDirectory: true)
        try FileManager.default.createDirectory(at: provider, withIntermediateDirectories: true)
        store.driveFolder = provider
        store.rename(id, to: "Saved before switching off")
        try check(store.flush() && store.backupTasks[.googleDrive] != nil,
                  "A durable snapshot schedules a backup before the next edit")
        let savedBytes = try LibraryArchive.read(from: store.libraryURL)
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
        try check(try LibraryArchive.read(from: store.libraryURL) == savedBytes,
                  "The canceled debounce and scene callbacks leave the primary archive byte-for-byte intact")
        try wait("The queued provider backs up the previously saved snapshot") { store.lastBackup != nil }
        guard let history = store.managedBackupDirectory(for: .googleDrive) else { throw LibraryError.nodeNotFound }
        let exported = try FileManager.default.contentsOfDirectory(at: history, includingPropertiesForKeys: nil)
        try check(exported.count == 1 && (try LibraryArchive.read(from: exported[0])) == savedBytes,
                  "A provider scheduled before the edit copies only the durable snapshot")
        store.disconnectDrive()
        try check(!store.prepareForQuit() && store.dirty && (try LibraryArchive.read(from: store.libraryURL)) == savedBytes,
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
        let store = NotesStore(directory: root.appendingPathComponent("provider-order-library"), preferences: preferences)
        try store.selectWelcomePageForDiagnostics()
        guard let pageID = store.sheetID else { throw LibraryError.nodeNotFound }
        let folder = root.appendingPathComponent("provider-order-folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func snapshots() throws -> [Data] {
            guard let history = store.managedBackupDirectory(for: .googleDrive) else { throw LibraryError.nodeNotFound }
            let files = try FileManager.default.contentsOfDirectory(at: history, includingPropertiesForKeys: nil)
            return try files.sorted { $0.lastPathComponent < $1.lastPathComponent }.map { try LibraryArchive.read(from: $0) }
        }

        let initial = try LibraryArchive.read(from: store.libraryURL)
        let connectionGate = hold(store.writer.queue)
        defer { connectionGate.signal() }
        store.rename(pageID, to: "Pending when the provider connects")
        let upcoming = try store.archiveData()
        store.saveNow()
        store.rememberBackupFolder(folder, for: .googleDrive)
        defer { store.disconnectDrive() }
        try wait("A newly connected backup folder receives the durable snapshot") { store.lastBackup != nil }
        try check(store.dirty && (try snapshots()) == [initial],
                  "Connecting a provider while Auto Save is on backs up only the existing disk version")
        // Make the ordinary provider interval due without waiting a minute.
        store.lastBackup = nil
        connectionGate.signal()
        try wait("The connected provider follows the completed local save") {
            !store.dirty && store.lastBackup != nil && store.backupTasks[.googleDrive] == nil
        }
        try check(try snapshots() == [initial, upcoming], "The newly durable edit advances the provider's history")

        store.setAutoSaveEnabled(false)
        let gate = hold(store.writer.queue)
        defer { gate.signal() }
        store.rename(pageID, to: "Earlier local Save")
        let local = try store.archiveData()
        store.saveNow()
        store.rename(pageID, to: "Newer Back up now")
        let manualBackup = try store.archiveData()
        store.backupNow(to: .googleDrive)
        let afterBackup = try snapshots()
        try check(afterBackup.last == manualBackup && store.dirty,
                  "Back up now writes the requested newer page without saving it locally")
        gate.signal()
        try wait("The earlier local Save completes after the newer Back up now") { store.savingRequest == nil }
        try check(try LibraryArchive.read(from: store.libraryURL) == local && store.dirty &&
                  !store.backupNeedsWrite.contains(.googleDrive) && store.backupTasks[.googleDrive] == nil,
                  "The older local receipt cannot enqueue an automatic backup over the newer explicit backup")
        try check(try snapshots() == afterBackup, "The newer manual archive remains the latest copy")

        store.lastBackup = nil
        store.rename(pageID, to: "New durable revision after Back up now")
        let newer = try store.archiveData()
        store.saveNow()
        try wait("A newer durable revision still reaches the automatic backup destination") {
            !store.dirty && store.lastBackup != nil && store.backupTasks[.googleDrive] == nil
        }
        try check(try snapshots() == afterBackup + [newer], "The next automatic archive advances the manual backup history")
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
        let store = NotesStore(directory: root.appendingPathComponent("Library"), preferences: preferences)
        store.rememberBackupFolder(google, for: .googleDrive)
        store.rememberBackupFolder(cloud, for: .iCloudDrive)
        try require(store.lastBackup != nil && store.lastICloudBackup != nil, "Both destinations back up immediately after connection")
        try require(preferences.data(forKey: BackupDestination.googleDrive.bookmarkKey) != nil && preferences.data(forKey: BackupDestination.iCloudDrive.bookmarkKey) != nil, "Both folder permissions persist independently: Google \(store.backupPermissionDiagnostic(for: .googleDrive)); iCloud \(store.backupPermissionDiagnostic(for: .iCloudDrive)); \(store.errorMessage ?? "no bookmark error")")
        if BackupFolderAccess.isKnownNonSandboxed {
            let fallback = try BackupFolderAccess(url: google).bookmark(scopedCreator: { _ in throw CocoaError(.fileReadNoPermission) })
            try require(BackupFolderAccess.isOrdinaryBookmark(fallback), "A forced scoped failure uses an explicit ordinary bookmark only outside the sandbox")
            let restoredFallback = try BackupFolderAccess.restore(fallback)
            let proof = restoredFallback.access.url.appendingPathComponent("ordinary-bookmark-proof.txt")
            try Data("fallback access proof".utf8).write(to: proof, options: .atomic)
            try require(try String(contentsOf: proof, encoding: .utf8) == "fallback access proof", "The forced ordinary fallback restores real writable folder access")
        }
        let restored = NotesStore(directory: root.appendingPathComponent("Library"), preferences: preferences)
        try require(restored.driveFolder?.resolvingSymlinksInPath() == google.resolvingSymlinksInPath() && restored.iCloudFolder?.resolvingSymlinksInPath() == cloud.resolvingSymlinksInPath(), "Both folder bookmarks reopen after restarting")
        guard let googleDirectory = store.managedBackupDirectory(for: .googleDrive),
              let cloudDirectory = store.managedBackupDirectory(for: .iCloudDrive) else { throw LibraryError.nodeNotFound }
        try require(restored.managedBackupDirectory(for: .googleDrive)?.resolvingSymlinksInPath() == googleDirectory.resolvingSymlinksInPath(), "Managed history ownership persists after restarting")
        store.backupNow(to: .googleDrive)
        try require(try FileManager.default.contentsOfDirectory(at: googleDirectory, includingPropertiesForKeys: nil).count == 1, "Repeated Back up now skips an identical archive")
        try store.selectWelcomePageForDiagnostics()
        guard let sheet = store.selectedSheet else { throw LibraryError.nodeNotFound }
        store.iCloudFolder = root.appendingPathComponent("Unavailable")
        store.update(sheet.id) { $0.body += "\nAutomatic Google backup survives an unavailable iCloud folder." }
        try require(store.prepareForQuit(), "An unavailable backup destination does not prevent a successful local quit save")
        let googleFiles = try FileManager.default.contentsOfDirectory(at: googleDirectory, includingPropertiesForKeys: nil)
        let cloudFiles = try FileManager.default.contentsOfDirectory(at: cloudDirectory, includingPropertiesForKeys: nil)
        try require(googleFiles.count == 2 && cloudFiles.count == 1, "Google receives the changed backup independently of iCloud failure")
        try require(store.backupStatus(for: .iCloudDrive).contains("retrying"), "A failed target advertises its automatic retry")
        // Filenames may share a timestamp; find the completed archive by content.
        let contents = try googleFiles.map { try LibraryArchive.decode(LibraryArchive.read(from: $0)) }
        try require(contents.contains(where: { $0.node(id: sheet.id)?.body == store.library.node(id: sheet.id)?.body }), "The automatic Google archive includes the latest edits")
        store.iCloudFolder = cloud
        store.backupNow(to: .iCloudDrive)
        try require(store.backupStatus(for: .iCloudDrive).contains("saved to folder"), "A repaired destination can retry without discarding notes")
        for index in 0..<9 {
            store.update(sheet.id) { $0.body = "Rotating backup revision \(index)" }
            store.backupNow(to: .googleDrive)
        }
        let rotated = try FileManager.default.contentsOfDirectory(at: googleDirectory, includingPropertiesForKeys: nil)
        try require(rotated.count == 5, "A burst of same-day edits retains only the five most recent managed archives")
        try require(try rotated.contains { try LibraryArchive.decode(LibraryArchive.read(from: $0)).node(id: sheet.id)?.body == "Rotating backup revision 8" }, "Rotation preserves the newest complete notes")
        try require(try FileManager.default.contentsOfDirectory(at: cloudDirectory, includingPropertiesForKeys: nil).count == 2, "Rotating Google history does not prune iCloud history")
        store.disconnectDrive()
        try require(store.driveFolder == nil && store.iCloudFolder == cloud && preferences.data(forKey: BackupDestination.iCloudDrive.bookmarkKey) != nil, "Disconnecting Google preserves iCloud connection and permission")
        store.disconnectBackup(.iCloudDrive)
        restored.disconnectDrive()
        restored.disconnectBackup(.iCloudDrive)
        return "Backup integration checks passed: independent destinations, bookmarks/ownership on relaunch, duplicate suppression, bounded rotation, latest content, auto-backup on quit, Google fallback, failed-target retry, independent disconnect"
    }
}
#endif
