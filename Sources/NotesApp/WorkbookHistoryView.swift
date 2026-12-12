import SwiftUI
import NotesCore

struct WorkbookHistoryView: View {
    @ObservedObject var store: NotesStore
    let workbookID: UUID
    let pageID: UUID?
    let archivedTitle: String?

    init(store: NotesStore, workbookID: UUID, pageID: UUID?, initialLocation: BackupDestination? = nil,
         archivedTitle: String? = nil) {
        self.store = store
        self.workbookID = workbookID
        self.pageID = pageID
        self.archivedTitle = archivedTitle
        _destination = ViewState(initialValue: initialLocation)
    }

    @Environment(\.dismiss) private var dismiss
    @ViewState private var destination: BackupDestination?
    @ViewState private var entries: [VersionStoreRevision] = []
    @ViewState private var usage: VersionStoreUsage?
    @ViewState private var revision: VersionStoreRevision?
    @ViewState private var snapshot: NoteLibrary?
    @ViewState private var previewID: UUID?
    @ViewState private var loading = true
    @ViewState private var previewLoading = false
    @ViewState private var issue: String?
    @ViewState private var copyNotice: String?
    @ViewState private var refresh = 0

    private var workbookTitle: String { store.library.node(id: workbookID)?.displayTitle ?? archivedTitle ?? "Workbook" }
    private var canCheckpoint: Bool { destination == nil && store.library.node(id: workbookID) != nil }
    private var pages: [NoteNode] { snapshot?.nodes.filter { $0.kind == .sheet && !$0.isTrashed } ?? [] }
    private var page: NoteNode? { previewID.flatMap { snapshot?.node(id: $0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Version History").font(.title2.weight(.semibold))
                    Text(workbookTitle).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            HStack(spacing: 12) {
                Picker("History location", selection: $destination) {
                    Text("On this device").tag(nil as BackupDestination?)
                    ForEach(BackupDestination.allCases, id: \.self) { provider in
                        if store.backupFolder(for: provider) != nil { Text(provider.title).tag(Optional(provider)) }
                    }
                }.labelsHidden()
                if let usage {
                    let available = entries.filter(\.isAvailable).count
                    Text("\(available) available · \(ByteCountFormatter.string(fromByteCount: usage.bytes, countStyle: .file))")
                        .foregroundStyle(.secondary)
                        .help("The 500 MiB target is shared by this library’s workbooks at each destination.")
                }
                Spacer()
                Button {
                    if canCheckpoint {
                        Task {
                            loading = true
                            await store.checkpointWorkbook(workbookID)
                            refresh &+= 1
                        }
                    } else {
                        refresh &+= 1
                    }
                } label: {
                    Label(canCheckpoint ? "Save Version Now" : "Check Again",
                          systemImage: canCheckpoint ? "clock.badge.checkmark" : "arrow.clockwise")
                }
                .disabled(loading)
            }
            if let issue {
                Text(issue).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
            HStack(spacing: 12) {
                versionList
                    .frame(minWidth: 190, idealWidth: 235, maxWidth: 265)
                preview
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let copyNotice { Text(copyNotice).font(.callout).foregroundStyle(.secondary) }
        }
        .padding(20)
        #if os(macOS)
        .frame(minWidth: 730, idealWidth: 850, minHeight: 480, idealHeight: 570)
        #endif
        .task(id: ListRequest(destination: destination, generation: refresh)) { await loadList() }
        .task(id: revision) { await loadPreview() }
    }

    private var versionList: some View {
        Group {
            if loading {
                ProgressView("Checking versions…")
            } else if entries.isEmpty {
                ContentUnavailableView("No versions yet", systemImage: "clock",
                    description: Text(destination == nil
                        ? "Saved changes are checked for new versions every two minutes."
                        : "Versions appear when iNotes verifies a backup in this folder."))
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(periods, id: \.0) { title, versions in
                            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                .padding(.top, 8)
                            ForEach(versions, id: \.id) { entry in
                                Button {
                                    revision = entry
                                    copyNotice = nil
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: entry.isAvailable ? "clock" : "exclamationmark.icloud")
                                            .foregroundStyle(.secondary)
                                        VStack(alignment: .leading, spacing: 2) {
                                            if let date = entry.savedAt { Text(date.formatted(date: .abbreviated, time: .shortened)) }
                                            else { Text("Damaged version record") }
                                            if !entry.isAvailable {
                                                Text("Unavailable").font(.caption).foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(8)
                                    .background(revision?.id == entry.id ? Color.accentColor.opacity(0.15) : .clear,
                                                in: RoundedRectangle(cornerRadius: 9))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(revision?.id == entry.id ? .isSelected : [])
                            }
                        }
                    }
                    .padding(.vertical, 5)
                }
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity)
        .background(.quaternary.opacity(0.38), in: RoundedRectangle(cornerRadius: 14))
    }

    private var periods: [(String, [VersionStoreRevision])] {
        var utc = Calendar(identifier: .iso8601)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let today = utc.startOfDay(for: Date())
        let dailyStart = utc.date(byAdding: .day, value: -10, to: today) ?? today
        return [
            ("Recent", entries.filter { $0.savedAt.map { $0 >= today } == true }),
            ("Daily", entries.filter { $0.savedAt.map { $0 < today && $0 >= dailyStart } == true }),
            ("Monthly and older", entries.filter { $0.savedAt.map { $0 < dailyStart } == true }),
            ("Unavailable records", entries.filter { $0.savedAt == nil })
        ].filter { !$0.1.isEmpty }
    }

    @ViewBuilder
    private var preview: some View {
        if previewLoading {
            ProgressView("Opening version…")
        } else if let snapshot {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Label("\(pages.count) pages in this version", systemImage: "book.closed")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if pages.count > 1 {
                        Picker("Preview page", selection: $previewID) {
                            ForEach(pages) { node in Text(node.displayTitle).tag(Optional(node.id)) }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 230)
                    }
                }
                if let page {
                    Text(snapshot.path(to: page.id).dropLast().map(\.displayTitle).joined(separator: " / "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if let current = store.library.node(id: page.id), current.updatedAt != page.updatedAt {
                        Text("This page has changed since this version.").font(.caption).foregroundStyle(.secondary)
                    }
                    historicalPage(page)
                        .id(page.id)
                } else {
                    ContentUnavailableView("No pages to preview", systemImage: "doc")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                HStack {
                    if let page, store.library.node(id: workbookID)?.isTrashed == false {
                        Button("Restore Page as Copy") { makeCopy(from: snapshot, page: page.id) }
                    }
                    Spacer()
                    Button("Restore Workbook as Copy") { makeCopy(from: snapshot, page: nil) }
                        .buttonStyle(.borderedProminent)
                }
            }
        } else if revision?.isAvailable == false {
            ContentUnavailableView("Version unavailable", systemImage: "exclamationmark.icloud",
                description: Text("Some files are missing or damaged. Check the folder again or choose an earlier version."))
        } else {
            ContentUnavailableView("Choose a version", systemImage: "book.pages")
        }
    }

    private func historicalPage(_ page: NoteNode) -> some View {
        UnifiedPageEditor(text: .constant(page.body), rtfData: .constant(page.richTextRTF),
                          strokes: .constant(page.strokes), pencilKitData: .constant(page.pencilKitData),
                          textBoxes: .constant(page.textBoxes), equations: .constant(page.equations),
                          images: .constant(page.images), diagrams: .constant(page.diagrams), tool: .text,
                          paper: InkPaper(rawValue: page.paperStyle.rawValue) ?? .blank,
                          pageTemplate: page.pageTemplate, templateLinePattern: page.templateLinePattern)
            .disabled(true)
            .background(.background, in: RoundedRectangle(cornerRadius: 12))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityLabel(page.displayTitle)
    }

    private func makeCopy(from snapshot: NoteLibrary, page: UUID?) {
        guard store.restoreHistoryCopy(snapshot, workbook: workbookID, page: page) != nil else {
            issue = store.errorMessage ?? "The version could not be restored."
            return
        }
        copyNotice = page == nil ? "Workbook copy added to your library." : "Page copy added to this workbook."
    }

    private struct ListRequest: Equatable {
        let destination: BackupDestination?
        let generation: Int
    }

    private func loadList() async {
        loading = true
        issue = nil
        copyNotice = nil
        revision = nil
        snapshot = nil
        do {
            let result = try await store.historySummary(workbook: workbookID, destination: destination)
            guard !Task.isCancelled else { return }
            entries = result.entries
            usage = result.usage
            revision = result.entries.first(where: \.isAvailable) ?? result.entries.first
        } catch {
            guard !Task.isCancelled else { return }
            entries = []
            usage = nil
            issue = error.localizedDescription
        }
        loading = false
    }

    private func loadPreview() async {
        previewLoading = false
        snapshot = nil
        previewID = nil
        guard let revision, revision.isAvailable else { return }
        previewLoading = true
        do {
            let result = try await store.loadHistoryRevision(revision.id, workbook: workbookID, destination: destination)
            guard !Task.isCancelled else { return }
            snapshot = result
            previewID = pageID.flatMap { id in pages.first { $0.id == id }?.id } ?? pages.first?.id
        } catch {
            guard !Task.isCancelled else { return }
            issue = error.localizedDescription
        }
        previewLoading = false
    }
}

struct WorkbookRecoveryCatalog: View {
    @ObservedObject var store: NotesStore
    @Environment(\.dismiss) private var dismiss
    @ViewState private var destination: BackupDestination?
    @ViewState private var workbooks: [WorkbookHistory.SavedWorkbook] = []
    @ViewState private var selected: WorkbookHistory.SavedWorkbook?
    @ViewState private var loading = true
    @ViewState private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recover Workbook").font(.title2.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker("History location", selection: $destination) {
                Text("On this device").tag(nil as BackupDestination?)
                ForEach(BackupDestination.allCases, id: \.self) { provider in
                    if store.backupFolder(for: provider) != nil { Text(provider.title).tag(Optional(provider)) }
                }
            }
            if loading {
                ProgressView("Looking for workbook history…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error {
                ContentUnavailableView("Couldn’t read history", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
            } else if workbooks.isEmpty {
                ContentUnavailableView("No workbook history", systemImage: "clock",
                                       description: Text("Choose a destination with saved versions to recover a workbook."))
            } else {
                List(workbooks) { workbook in
                    Button {
                        selected = workbook
                    } label: {
                        HStack {
                            Image(systemName: "book.closed")
                            Text(workbook.title ?? store.library.node(id: workbook.id)?.displayTitle ?? "Saved workbook")
                            Spacer()
                            Text(workbook.lastVersion.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(20)
        #if os(macOS)
        .frame(minWidth: 500, minHeight: 390)
        #endif
        .task(id: destination) {
            loading = true
            error = nil
            do {
                let results = try await store.recoverableWorkbooks(in: destination)
                guard !Task.isCancelled else { return }
                workbooks = results
            } catch {
                guard !Task.isCancelled else { return }
                self.error = error.localizedDescription
            }
            loading = false
        }
        .sheet(item: $selected) { workbook in
            WorkbookHistoryView(store: store, workbookID: workbook.id, pageID: nil,
                                initialLocation: destination, archivedTitle: workbook.title)
        }
    }
}
