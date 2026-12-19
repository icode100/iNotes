import SwiftUI
import NotesCore
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

@main
struct iNotesApp: App {
    @StateObject private var store: NotesStore
    @StateObject private var inputDevice = InputDeviceMonitor()
    @AppStorage("appearance") private var appearance = "system"
    #if os(macOS)
    @StateObject private var updater = AppUpdater()
    @StateObject private var toolShortcutMonitor = ToolShortcutMonitor()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    #endif
    @Environment(\.scenePhase) private var phase

    init() {
        #if os(macOS)
        if CommandLine.arguments.contains("--smoke-test") {
            do {
                let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-check-\(UUID())")
                defer { try? FileManager.default.removeItem(at: temporary) }
                if CommandLine.arguments.contains("--storage-test") {
                    for shared in [true, false] {
                        try autoreleasepool {
                            try StoreDiagnostics.checkLargeWorkbook(in: temporary.appendingPathComponent(shared ? "shared" : "distinct"),
                                                                   shared: shared)
                        }
                    }
                    exit(0)
                }
                if CommandLine.arguments.contains("--markdown-test") {
                    let fonts = try autoreleasepool { try PageTextFormatting.checkFontFamilies() }
                    print("\(fonts) native font family checks passed")
                    let typing = try autoreleasepool { try NotesTextView.checkMarkdownTyping() }
                    print("\(typing) native Markdown typing checks passed")
                    let presentation = try autoreleasepool { try MarkdownDiagnostics.run() }
                    print("\(presentation) native Markdown presentation checks passed")
                    exit(0)
                }
                #if INOTES_STORAGE_QA
                if CommandLine.arguments.contains("--verify-storage-qa-copy") {
                    try StoreDiagnostics.verifyStorageQACopy()
                    exit(0)
                }
                #endif
                if CommandLine.arguments.contains("--workspace-cache-test") {
                    print(try WorkspaceDiagnostics.runWorkspaceCacheChecks())
                    exit(0)
                }
                if CommandLine.arguments.contains("--workbook-window-test") {
                    print(try WorkspaceDiagnostics.runWorkbookWindowChecks())
                    exit(0)
                }
                if CommandLine.arguments.contains("--dock-window-test") {
                    print(try WorkspaceDiagnostics.runDockWindowChecks())
                    exit(0)
                }
                if CommandLine.arguments.contains("--floating-toolbar-test") {
                    print("\(try FloatingToolbarDiagnostics.run()) native floating toolbar checks passed")
                    exit(0)
                }
                if CommandLine.arguments.contains("--paper-cursor-test") {
                    print("\(try EditorDiagnostics.runFloatingPaperCursorChecks()) native paper cursor checks passed")
                    exit(0)
                }
                if CommandLine.arguments.contains("--reorder-pointer-test") {
                    print(try WorkspaceDiagnostics.runReorderPointerChecks())
                    exit(0)
                }
                if CommandLine.arguments.contains("--reorder-benchmark") {
                    for inkHeavy in [false, true] {
                        print(try StoreDiagnostics.measureReordering(in: temporary, inkHeavy: inkHeavy))
                    }
                    exit(0)
                }
                if CommandLine.arguments.contains("--pen-history-benchmark") {
                    print(try EditorDiagnostics.measurePenWithHistory())
                    exit(0)
                }
                let repository = LibraryRepository(url: temporary.appendingPathComponent("Library.json"))
                var library = NoteLibrary()
                let root = try library.create(kind: .workbook, title: "Smoke test", parentID: nil)
                let chapter = try library.create(kind: .chapter, title: "Chapter", parentID: root)
                let page = try library.create(kind: .sheet, title: "Native ARM64", parentID: chapter)
                try library.rename(id: page, title: "Saved and reloaded")
                try repository.save(library)
                guard let loaded = try repository.load(), loaded.nodes.count == 3 else { throw CocoaError(.fileReadCorruptFile) }
                let decoded = try LibraryArchive.decode(LibraryArchive.encode(loaded))
                guard decoded.nodes.count == 3 else { throw CocoaError(.fileReadCorruptFile) }
                if CommandLine.arguments.contains("--diagram-test") {
                    print("\(try DiagramDiagnostics.run()) native diagram checks passed")
                }
                if CommandLine.arguments.contains("--workspace-test") {
                    print(try WorkspaceDiagnostics.run())
                } else if CommandLine.arguments.contains("--editor-test") {
                    print(try EditorDiagnostics.run())
                    try NotesStore.verifyScheduledWrites()
                    print("Scheduled save checks passed (latest edits, explicit flush, provider ordering, disconnect and external changes).")
                    print(try EquationDiagnostics.run())
                    print(try ToolShortcutDiagnostics.run())
                    print(try RuledTextDiagnostics.run())
                    print(try WorkspaceDiagnostics.run())
                    print(try autoreleasepool { try WorkspaceDiagnostics.runReorderPointerChecks() })
                    print(try autoreleasepool { try WorkspaceDiagnostics.runWorkspaceCacheChecks() })
                }
                print(try StoreDiagnostics.run())
                print(try StoreDiagnostics.runSheetNumberingChecks())
                print(try StoreDiagnostics.runPageTemplateChecks())
                print(try StoreDiagnostics.runHierarchyChecks())
                print(try BackupDiagnostics.run())
                print("iNotes self-check passed: hierarchy, atomic save, reload, archive round-trip; \(ProcessInfo.processInfo.operatingSystemVersionString)")
                if CommandLine.arguments.contains("--editor-test") || CommandLine.arguments.contains("--export-test") {
                    Task { @MainActor in
                        do {
                            print(try await NotebookExportDiagnostics.run())
                            exit(0)
                        } catch {
                            fputs("Notebook export checks failed: \(error)\n", stderr)
                            exit(1)
                        }
                    }
                    RunLoop.main.run()
                    throw CocoaError(.userCancelled)
                }
                exit(0)
            } catch { fputs("iNotes self-check failed: \(error)\n", stderr); exit(1) }
        }
        #endif
        _store = StateObject(wrappedValue: NotesStore())
    }

    var body: some Scene {
        WindowGroup("iNotes", id: WorkbookWindow.sceneID, for: UUID.self) { $workbookID in
            WorkbookWindow(workbookID: $workbookID)
                .environmentObject(store).environmentObject(inputDevice)
                .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
                #if os(macOS)
                .frame(minWidth: 880, minHeight: 580)
                .background { WorkbookWindowConfiguration(delegate: delegate).frame(width: 0, height: 0) }
                .onAppear {
                    _ = toolShortcutMonitor
                    delegate.store = store
                    updater.prepareForInstallation = { [weak store = store] in
                        guard let store else { return false }
                        guard !NSApp.windows.contains(where: { ($0.firstResponder as? NSTextView)?.hasMarkedText() == true }) else {
                            return false
                        }
                        let checkManualSave = !store.autoSaveEnabled && store.hasUnsavedChanges
                        if checkManualSave, !store.prepareForQuit() { return false }
                        // Ending an active tag edit can publish a new revision.
                        guard NSApp.keyWindow?.makeFirstResponder(nil) != false else { return false }
                        if checkManualSave { return !store.hasUnsavedChanges }
                        return store.prepareForQuit()
                    }
                }
                #endif
                .onOpenURL { url in
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    do { store.importArchive(try LibraryArchive.read(from: url), selectInLegacyWorkspace: false) }
                    catch { store.errorMessage = error.localizedDescription }
                }
        }
        #if os(macOS)
        .defaultSize(width: 1220, height: 800)
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        #endif
        .commands {
            CommandGroup(replacing: .saveItem) {
                // A shortcut immediately after typing can precede a native
                // menu refresh. The store skips clean and repeated requests.
                Button("Save", action: store.saveNow).keyboardShortcut("s", modifiers: .command)
                AutoSaveToggle(store: store)
            }
            #if os(macOS)
            NotesCommands(store: store, updater: updater)
            #endif
            FloatingPageCommands()
        }
        .onChange(of: phase) { _, value in
            if value != .active { store.handleSceneDeactivation(background: value == .background) }
        }
    }
}

struct WorkbookWindow: View {
    static let sceneID = "workbooks"

    @EnvironmentObject private var store: NotesStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    #if os(macOS)
    @Environment(\.dismissWindow) private var dismissWindow
    @StateObject private var chooserWindow = WorkbookChooserWindow()
    #endif
    @Binding var workbookID: UUID?

    var body: some View {
        if let workbookID, canOpenWorkbook(workbookID) {
            ContentView(workbookID: workbookID, showWorkbooks: showCatalog)
                .id(workbookID)
        } else {
            WorkbookCatalog(open: openWorkbook)
                #if os(macOS)
                .background { WorkbookChooserWindowProbe(owner: chooserWindow).frame(width: 0, height: 0) }
                #endif
        }
    }

    private func canOpenWorkbook(_ id: UUID) -> Bool {
        guard let workbook = store.library.node(id: id) else { return false }
        return workbook.kind == .workbook && workbook.parentID == nil && !workbook.isTrashed
    }

    private func openWorkbook(_ id: UUID) {
        guard canOpenWorkbook(id) else { return }
        if supportsMultipleWindows {
            openWindow(id: Self.sceneID, value: id)
            #if os(macOS)
            if !chooserWindow.close() { dismissWindow() }
            #endif
        } else {
            workbookID = id
        }
    }

    private func showCatalog() {
        if supportsMultipleWindows { openWindow(id: Self.sceneID) }
        else { workbookID = nil }
    }
}

#if os(macOS)
@MainActor
private final class WorkbookChooserWindow: NSObject, ObservableObject {
    weak var window: NSWindow?

    func close() -> Bool {
        guard let window else { return false }
        if window.attachedSheet != nil {
            // A picker can open a new workbook from its attached Name sheet.
            // Wait for AppKit to detach that sheet before closing its parent.
            let center = NotificationCenter.default
            center.removeObserver(self, name: NSWindow.didEndSheetNotification, object: window)
            center.addObserver(self, selector: #selector(sheetEnded(_:)), name: NSWindow.didEndSheetNotification, object: window)
        } else {
            window.performClose(nil)
        }
        return true
    }

    @objc private func sheetEnded(_ notification: Notification) {
        guard let source = notification.object as? NSWindow, source === window else { return }
        NotificationCenter.default.removeObserver(self, name: NSWindow.didEndSheetNotification, object: source)
        DispatchQueue.main.async { [weak self, weak source] in
            guard let self, let source, self.window === source else { return }
            _ = self.close()
        }
    }
}

private struct WorkbookChooserWindowProbe: NSViewRepresentable {
    let owner: WorkbookChooserWindow

    final class ProbeView: NSView {
        weak var owner: WorkbookChooserWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            owner?.window = window
        }
    }

    func makeNSView(context: Context) -> ProbeView {
        let probe = ProbeView()
        probe.owner = owner
        return probe
    }

    func updateNSView(_ view: ProbeView, context: Context) {}
}
#endif

private struct WorkbookCatalog: View {
    @EnvironmentObject private var store: NotesStore
    @Environment(\.colorScheme) private var colorScheme
    #if os(macOS)
    @Environment(\.workspaceDiagnosticControls) private var diagnosticControls
    #endif
    @AppStorage("workspaceTheme") private var theme = "classic"
    @ViewState private var nameRequest: NameRequest?
    @ViewState private var search = ""
    @ViewState private var showTrash = false
    @ViewState private var showImporter = false
    @ViewState private var showRecovery = false
    @ViewState private var showWorkbookRecovery = false
    @ViewState private var historyWorkbook: NoteNode?
    @FocusState private var searchFocused: Bool
    let open: (UUID) -> Void

    private var hasSearchQuery: Bool { !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var workbooks: [NoteNode] {
        if hasSearchQuery {
            return store.navigationSearch(search, filter: showTrash ? .trash : .all, kind: .workbook)
        }
        return store.library.children(of: nil, includingTrash: showTrash).filter {
            $0.kind == .workbook && $0.isTrashed == showTrash
        }
    }

    var body: some View {
        let workbooks = workbooks
        return VStack(spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: showTrash ? "trash" : "books.vertical")
                    .font(.system(size: 29, weight: .medium))
                    .foregroundStyle(.tint).accessibilityHidden(true)
                Text(showTrash ? "Deleted workbooks" : "Workbooks")
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                #if INOTES_STORAGE_QA
                Text("QA copy").font(.caption.bold()).foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())
                    .help("This separate copy does not sync with your installed iNotes app.")
                #endif
                Spacer()
                Button {
                    showTrash.toggle()
                    search = ""
                } label: {
                    Label(showTrash ? "Workbooks" : "Deleted workbooks", systemImage: showTrash ? "books.vertical" : "trash")
                        .labelStyle(.iconOnly)
                }
                .help(showTrash ? "Return to workbooks" : "Show deleted workbooks")
                .controlSize(.large)
                Button(action: newWorkbook) { Label("New workbook", systemImage: "plus") }
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
            }

            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Find a workbook", text: $search)
                    .textFieldStyle(.plain).focused($searchFocused)
                    .accessibilityIdentifier("workbook-catalog-search")
                    #if os(macOS)
                    .background {
                        if let diagnosticControls {
                            WorkspaceDiagnosticControlProbe(controls: diagnosticControls, identifier: "workbook-catalog-search",
                                                            value: search, setText: { search = $0 })
                        }
                    }
                    #endif
                if !search.isEmpty {
                    Button { search = "" } label: { Label("Clear search", systemImage: "xmark.circle.fill").labelStyle(.iconOnly) }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .padding(13).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))

            if workbooks.isEmpty {
                ContentUnavailableView(hasSearchQuery ? "No matching workbooks" : showTrash ? "No deleted workbooks" : "No workbooks",
                                       systemImage: hasSearchQuery ? "magnifyingglass" : showTrash ? "trash" : "books.vertical")
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(workbooks) { workbook in
                            WorkbookCatalogRow(workbook: workbook, unsaved: store.showsUnsavedIndicator(for: workbook.id),
                                               choose: { open(workbook.id) }, restore: { store.restore(workbook.id) },
                                               history: { historyWorkbook = workbook })
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: .infinity)
            }

            HStack {
                Button("Import library archive…", systemImage: "square.and.arrow.down") { showImporter = true }
                Button("Recover Workbook…", systemImage: "clock.arrow.circlepath") { showWorkbookRecovery = true }
                Spacer()
                if store.recoveryAvailable {
                    Button("Recover previous local version…") { showRecovery = true }
                }
            }
        }
        .padding(24)
        .frame(maxWidth: 750, maxHeight: .infinity)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { WorkspaceScenery() }
        .tint(WorkspaceTheme(preferenceValue: theme).accent(isDark: colorScheme == .dark))
        .sheet(item: $nameRequest) { request in
            NameDialog(request: request) { title in
                if let id = store.create(.workbook, title: title, parent: nil, selectInLegacyWorkspace: false) { open(id) }
            }
        }
        .sheet(item: $historyWorkbook) { workbook in
            WorkbookHistoryView(store: store, workbookID: workbook.id, pageID: nil)
        }
        .sheet(isPresented: $showWorkbookRecovery) { WorkbookRecoveryCatalog(store: store) }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.iNotesArchive, .json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                store.importArchive(try LibraryArchive.read(from: url), selectInLegacyWorkspace: false)
            } catch {
                if (error as NSError).code != NSUserCancelledError { store.errorMessage = error.localizedDescription }
            }
        }
        .confirmationDialog("Restore the previous local version?", isPresented: $showRecovery, titleVisibility: .visible) {
            Button("Restore Previous Version") { store.recoverPreviousVersion() }
        } message: { Text("The damaged library will be preserved before the previous version is restored.") }
        .alert("iNotes needs your attention", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
        .focusedSceneValue(\.workbookWindowCommands,
                           WorkbookWindowCommands(createWorkbook: newWorkbook, focusSearch: { searchFocused = true }))
    }

    private func newWorkbook() { nameRequest = NameRequest(kind: .workbook) }
}

private struct WorkbookCatalogRow: View {
    let workbook: NoteNode
    let unsaved: Bool
    let choose: () -> Void
    let restore: () -> Void
    let history: () -> Void
    @ViewState private var hovered = false

    var body: some View {
        Group {
            if workbook.isTrashed {
                HStack(spacing: 12) {
                    title
                    Button("Restore", action: restore)
                    Button(action: history) { Label("Version History", systemImage: "clock.arrow.circlepath").labelStyle(.iconOnly) }
                        .help("Show Version History for \(workbook.title)")
                }.padding(.horizontal, 14).padding(.vertical, 11)
            } else {
                Button(action: choose) {
                    HStack(spacing: 12) {
                        title
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary).accessibilityHidden(true)
                    }.padding(.horizontal, 14).padding(.vertical, 11).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(unsaved ? "Unsaved changes" : "")
                .contextMenu { Button("Version History…", action: history) }
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13))
        .overlay {
            RoundedRectangle(cornerRadius: 13)
                .strokeBorder(hovered ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .onHover { inside in hovered = inside }
    }

    private var title: some View {
        HStack(spacing: 12) {
            Image(systemName: "book.closed.fill")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 35, height: 35)
                .background(.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            Text(workbook.title).font(.headline).lineLimit(2)
            if unsaved { UnsavedDot(nodeID: workbook.id, location: "workbook-chooser") }
            Spacer(minLength: 6)
        }
    }
}

#if os(macOS)
private struct WorkbookWindowConfiguration: NSViewRepresentable {
    let delegate: AppDelegate

    final class WindowProbe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.isRestorable = false
            window?.tabbingMode = .disallowed
        }
    }

    func makeNSView(context: Context) -> WindowProbe {
        let openWindow = context.environment.openWindow
        // Store the scene action on the app delegate so it also works after
        // the last window closes.
        delegate.openWorkbooksWindow = { openWindow(id: WorkbookWindow.sceneID) }
        return WindowProbe()
    }
    func updateNSView(_ nsView: WindowProbe, context: Context) {}
}
#endif

#if os(macOS)
@MainActor
enum StoreDiagnostics {
    /// Paste through the native controller using a private pasteboard. Only
    /// synthetic notes in a fresh directory may be edited by this fixture.
    static func checkLargeWorkbook(in directory: URL, shared: Bool) throws {
        _ = NSApplication.shared
        let suite = "io.inotes.storage-test.\(UUID())"
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        prefs.set(false, forKey: "autoSaveEnabled")
        let store = NotesStore(directory: directory, preferences: prefs)
        try store.selectWelcomePageForDiagnostics()
        guard let id = store.sheetID, let root = store.library.roots.first?.id,
              let original = store.library.node(id: id) else { throw LibraryError.nodeNotFound }
        let payloadBytes = 8 * 1_024 * 1_024
        let blob = Data(repeating: 11, count: payloadBytes)
        let files = (0..<(shared ? 6 : 9)).map { index in
            NoteAttachment(filename: "sample-\(index).bin",
                           data: shared ? blob : Data(repeating: UInt8(index), count: payloadBytes))
        }
        guard store.update(id, { $0.attachments = files }), store.flush() else {
            throw LibraryError.invalidData("The large workbook did not save.")
        }
        let page = UnifiedMacPageView(frame: NSRect(origin: .zero, size: InkExport.paperSize))
        let controller = MacPageSelectionController()
        controller.history.groupsByEvent = false
        controller.page = page
        page.selectionController = controller
        page.selectionView.controller = controller
        page.inkView.isInputEnabled = true
        controller.load(original.pageContent)
        controller.onValidate = { store.validatePageChange(id, content: $0) }
        controller.onCommit = { value in store.update(id) { $0.pageContent = value } }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==")!
        let start = ProcessInfo.processInfo.systemUptime
        guard board.setData(png, forType: .png), controller.pasteImage(from: board),
              let pasted = store.library.node(id: id), pasted.images.count == 1,
              pasted.strokes == original.strokes, pasted.attachments == files else {
            throw LibraryError.invalidData("Native paste failed beyond the old size limit.")
        }
        let pasteMS = (ProcessInfo.processInfo.systemUptime - start) * 1_000
        controller.history.undo()
        guard store.library.node(id: id)?.pageContent == original.pageContent else {
            throw LibraryError.invalidData("Image paste undo lost content.")
        }
        controller.history.redo()
        let saveStart = ProcessInfo.processInfo.systemUptime
        guard store.library.node(id: id)?.pageContent == pasted.pageContent,
              store.update(id, { $0.strokes.append(InkStroke(points: [InkPoint(x: 25, y: 30)])) }),
              store.flush(), !store.hasUnsavedChanges else { throw LibraryError.invalidData("Redo or ink commit failed.") }
        let saveMS = (ProcessInfo.processInfo.systemUptime - saveStart) * 1_000
        let archive = try store.archiveData()
        let reopened = NotesStore(directory: directory, preferences: prefs)
        let expected = Int64(payloadBytes * (shared ? 1 : files.count))
        guard archive.count > 64 * 1_024 * 1_024, reopened.library == store.library,
              try reopened.archiveData() == archive, try LibraryArchive.decode(archive).node(id: id)?.pageContent == store.library.node(id: id)?.pageContent,
              let size = reopened.storageUsage.workbooks.first(where: { $0.id == root })?.bytes,
              size >= expected, size < expected + 1_024 * 1_024 else { throw LibraryError.invalidData("Large save readback failed.") }
        let history = WorkbookHistory(destination: directory, ownerID: UUID())
        _ = try history.record(library: reopened.library)
        guard let revision = try history.revisions(for: root).first,
              try history.restore(revision.id, of: root).node(id: id) == reopened.library.node(id: id) else {
            throw LibraryError.invalidData("Large workbook history did not restore.")
        }
        print("Large workbook passed native PNG paste, undo, redo, handwriting, Save, reopen, export and history restore. Portable bytes \(archive.count), workbook bytes \(size).")
        print(String(format: "Synthetic paste %.3f ms, ink update and synchronous save %.3f ms.", pasteMS, saveMS))
    }

    #if INOTES_STORAGE_QA
    /// Verify the independently seeded QA copy before handing it off. No
    /// test edits, production paths or provider writes are performed here.
    static func verifyStorageQACopy() throws {
        guard let base = NotesCacheDirectory.libraryOverride else { throw LibraryError.nodeNotFound }
        let url = base.appendingPathComponent("Library.json")
        let legacy = try LibraryArchive.read(from: url)
        let original = try LibraryArchive.decode(legacy)
        let owner = try BoundedFileReader.read(from: base.appendingPathComponent("QAHistoryOwner"), maximumBytes: 36)
        guard let id = UUID(uuidString: String(decoding: owner, as: UTF8.self)) else { throw LibraryError.nodeNotFound }
        let live = WorkbookRepository(url: url)
        guard try live.load() == original, let reopened = try WorkbookRepository(url: url).load(),
              try LibraryArchive.encode(reopened) == LibraryArchive.encode(original),
              try LibraryArchive.read(from: url) == legacy else { throw VersionStoreError.invalidRevision }
        let history = WorkbookHistory(destination: base, ownerID: id)
        var available = 0
        for book in try history.savedWorkbooks() {
            for entry in try history.revisions(for: book.id) {
                guard entry.isAvailable else { throw VersionStoreError.invalidRevision }
                _ = try autoreleasepool { try history.restore(entry.id, of: book.id) }
                available += 1
            }
        }
        print("Verified QA migration and reopen. Workbooks \(live.liveBytesByWorkbook.count), original bytes \(legacy.count), live bytes \(live.liveBytes), history bytes \(try history.managedBytes()), restored versions \(available).")
    }
    #endif

    /// Time the same store transaction as an accepted drop. Setup, validation of
    /// the result, file I/O and UI rendering are outside the measured intervals.
    static func measureReordering(in temporary: URL, inkHeavy: Bool) throws -> String {
        let directory = temporary.appendingPathComponent(inkHeavy ? "Ink" : "Text")
        let suite = "io.inotes.reorder-benchmark.\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.set(false, forKey: "autoSaveEnabled")
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let workbook = NoteNode(kind: .workbook, title: "Fixture", createdAt: date, updatedAt: date)
        let chapterCount = inkHeavy ? 8 : 3
        let pageCount = inkHeavy ? 12 : 4
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==")!
        var nodes = [workbook]
        for c in 0..<chapterCount {
            let chapter = NoteNode(parentID: workbook.id, kind: .chapter, title: "Chapter \(c)",
                                   createdAt: date, updatedAt: date, order: c, lastSheetNumber: pageCount)
            nodes.append(chapter)
            for p in 0..<pageCount {
                var page = NoteNode(parentID: chapter.id, kind: .sheet, title: "Page \(p)", body: "Sample notes",
                                    createdAt: date, updatedAt: date, order: p, sheetNumber: p + 1)
                if inkHeavy {
                    page.strokes = (0..<24).map { line in
                        let points = (0..<64).map { i in
                            InkPoint(x: Double(i) * 1.75, y: Double(line * 12 + i % 5), pressure: 0.75)
                        }
                        return InkStroke(points: points)
                    }
                    page.images = [PageImage(imageData: png)]
                }
                nodes.append(page)
            }
        }
        let library = NoteLibrary(nodes: nodes, modifiedAt: date, formatVersion: inkHeavy ? 3 : 2)
        let initial = try LibraryArchive.encode(library)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("Library.json")
        try initial.write(to: url)
        let store = NotesStore(directory: directory, preferences: preferences)
        let chapters = library.children(of: workbook.id).map(\.id)
        let pages = library.children(of: chapters[0]).map(\.id)
        let selected = pages[1]
        store.chooseFolder(chapters[0])
        store.sheetID = selected
        func measure(_ source: UUID, parent: UUID, target: UUID, after: Bool) throws -> Double {
            let start = DispatchTime.now().uptimeNanoseconds
            let accepted = store.reorderSibling(source, in: parent, relativeTo: target, after: after)
            let elapsed = DispatchTime.now().uptimeNanoseconds - start
            guard accepted else { throw LibraryError.invalidData("Reorder benchmark rejected a sibling drop.") }
            return Double(elapsed) / 1_000_000
        }
        func timings(_ siblings: [UUID], parent: UUID) throws -> ([Double], [Double]) {
            let source = siblings[siblings.count - 1]
            var moves: [Double] = [], redundant: [Double] = []
            for i in 0..<22 {
                let after = i % 2 == 1
                let target = after ? siblings[siblings.count - 2] : siblings[0]
                let move = try measure(source, parent: parent, target: target, after: after)
                let expected = after ? siblings : [source] + siblings.dropLast()
                guard store.library.children(of: parent).map(\.id) == expected else {
                    throw LibraryError.invalidData("A measured drop produced the wrong order.")
                }
                let unchanged = store.library.modifiedAt
                let noop = try measure(source, parent: parent, target: target, after: after)
                guard store.library.modifiedAt == unchanged else { throw LibraryError.invalidData("Redundant drop changed the library.") }
                if i >= 2 { moves.append(move); redundant.append(noop) }
            }
            return (moves, redundant)
        }
        let (page, samePage) = try timings(pages, parent: chapters[0])
        let (chapter, sameChapter) = try timings(chapters, parent: workbook.id)
        let expected = try store.archiveData()
        guard store.sheetID == selected, store.hasUnsavedChanges, try Data(contentsOf: url) == initial,
              store.flush(), try store.savedArchiveForDiagnostics() == expected else {
            throw LibraryError.invalidData("Reordering failed to preserve selection or the saved snapshot.")
        }
        let reopened = try LibraryArchive.decode(expected)
        guard reopened.children(of: workbook.id).map(\.id) == chapters,
              reopened.children(of: chapters[0]).map(\.id) == pages,
              nodes.filter({ $0.kind == .sheet }).allSatisfy({ reopened.node(id: $0.id)?.pageContent == $0.pageContent })
        else { throw LibraryError.invalidData("Reopened pages differed from the fixture.") }
        func summary(_ samples: [Double]) -> String {
            let sorted = samples.sorted()
            return String(format: "%.3f/%.3f/%.3f", (sorted[9] + sorted[10]) / 2, sorted[18], sorted[19])
        }
        return "Reorder benchmark \(initial.count) bytes, \(chapterCount) chapters × \(pageCount) pages. " +
            "20 samples, median/p95/max (ms): page \(summary(page)), chapter \(summary(chapter)), " +
            "unchanged page \(summary(samePage)), unchanged chapter \(summary(sameChapter))."
    }

    static func runPageTemplateChecks() throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-templates-\(UUID())")
        let suite = "io.inotes.template-diagnostics.\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            preferences.removePersistentDomain(forName: suite)
        }
        let store = NotesStore(directory: directory, preferences: preferences)
        try store.selectWelcomePageForDiagnostics()
        guard let source = store.selectedSheet else { throw LibraryError.nodeNotFound }
        var defaults = store.notebookDefaults
        defaults.paper = .grid
        defaults.template = .centerDivider
        store.saveNotebookDefaults(defaults)
        guard store.update(source.id, { page in
            page.body = "Weekly agenda"
            page.paperStyle = .ruled
            page.pageTemplate = .leftMargin
            page.templateLinePattern = .dashed
        }), store.savePageTemplate(from: source.id, name: "Meeting"),
              let template = store.library.savedPageTemplates.first else { throw LibraryError.invalidData("Template capture failed.") }
        store.update(source.id) { $0.body = "Updated source" }
        store.create(.workbook, title: "Meetings", parent: nil)
        guard let workbook = store.folderID else { throw LibraryError.nodeNotFound }
        store.setDefaultPageTemplate(template.id, for: workbook)
        store.create(.chapter, title: "Chapter", parent: workbook)
        guard let chapter = store.folderID else { throw LibraryError.nodeNotFound }
        store.create(.topic, title: "Team", parent: chapter)
        guard let topic = store.folderID else { throw LibraryError.nodeNotFound }
        store.create(.sheet, parent: topic)
        guard let copy = store.selectedSheet, copy.id != source.id, copy.title.isEmpty,
              copy.body == "Weekly agenda", copy.paperStyle == .ruled, copy.pageTemplate == .leftMargin,
              copy.templateLinePattern == .dashed, copy.parentID == topic, copy.sheetNumber == 1,
              store.library.node(id: source.id)?.body == "Updated source" else {
            throw LibraryError.invalidData("New pages must copy the workbook template and its paper.")
        }
        store.create(.sheet, parent: topic, usingTemplate: .blank)
        guard let blank = store.selectedSheet, blank.body.isEmpty, blank.paperStyle == .grid,
              blank.pageTemplate == .centerDivider, blank.sheetNumber == 2 else {
            throw LibraryError.invalidData("The empty-page action must use the device’s starting paper.")
        }
        store.setDefaultPageTemplate(nil, for: workbook)
        store.create(.sheet, parent: chapter, usingTemplate: .saved(template.id))
        guard let explicit = store.selectedSheet, explicit.id != copy.id, explicit.pageContent == copy.pageContent,
              explicit.paperStyle == copy.paperStyle, store.flush() else {
            throw LibraryError.invalidData("An explicit template must work without a workbook default.")
        }
        let reopened = NotesStore(directory: directory, preferences: preferences)
        guard let reopenedExplicit = reopened.library.node(id: explicit.id), let reopenedCopy = reopened.library.node(id: copy.id),
              reopenedExplicit.pageContent == explicit.pageContent, reopenedCopy.pageContent == copy.pageContent,
              reopened.library.savedPageTemplates.first?.content == copy.pageContent else {
            throw LibraryError.invalidData("Reopening must preserve the template and its independent pages.")
        }
        reopened.setDefaultPageTemplate(template.id, for: workbook)
        reopened.removePageTemplate(template.id)
        reopened.create(.sheet, parent: topic)
        guard reopened.errorMessage == nil, reopened.library.savedPageTemplates.isEmpty,
              reopened.library.node(id: workbook)?.defaultPageTemplateID == nil,
              reopened.selectedSheet?.pageTemplate == defaults.template, reopened.selectedSheet?.body.isEmpty == true,
              reopened.library.node(id: explicit.id) == reopenedExplicit, reopened.library.node(id: copy.id) == reopenedCopy else {
            throw LibraryError.invalidData("Removing a saved template must preserve existing pages and reset affected defaults.")
        }
        let before = reopened.library, selected = reopened.sheetID
        reopened.create(.sheet, parent: topic, usingTemplate: .saved(template.id))
        guard reopened.errorMessage != nil, reopened.library == before, reopened.sheetID == selected, reopened.flush() else {
            throw LibraryError.invalidData("An unavailable template must preserve the library and selection.")
        }
        return "Page template store checks passed, including workbook defaults, explicit and empty pages, reopen and deletion."
    }

    /// Exercise numbering and native-list move offsets without creating a UI window.
    static func runSheetNumberingChecks() throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-numbering-check-\(UUID())")
        let suite = "io.inotes.numbering-diagnostics.\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            preferences.removePersistentDomain(forName: suite)
        }
        var checks = 0
        func require(_ condition: @autoclosure () -> Bool, _ reason: String) throws {
            guard condition() else {
                throw NSError(domain: "iNotes.NumberingDiagnostics", code: 1, userInfo: [NSLocalizedDescriptionKey: reason])
            }
            checks += 1
        }
        let store = NotesStore(directory: directory, preferences: preferences)
        guard let workbook = store.library.roots.first?.id else { throw LibraryError.nodeNotFound }
        func createSheet(in parent: UUID) throws -> UUID {
            store.create(.sheet, parent: parent)
            guard store.errorMessage == nil, let id = store.sheetID,
                  store.library.node(id: id)?.parentID == parent else { throw LibraryError.nodeNotFound }
            return id
        }
        func checkSequence(_ ids: [UUID], in parent: UUID) throws {
            let sheets = store.library.children(of: parent).filter { $0.kind == .sheet }
            try require(sheets.map(\.id) == ids, "Sheet order follows the requested page positions")
            try require(sheets.compactMap(\.sheetNumber) == Array(1...ids.count), "Active page numbers remain contiguous")
        }
        func rejectMove(_ offsets: IndexSet, to destination: Int, _ reason: String) throws {
            let before = store.library
            let selection = store.sheetID, folder = store.folderID
            try require(!store.reorderSheets(fromOffsets: offsets, toOffset: destination), reason)
            try require(store.library == before && store.sheetID == selection && store.folderID == folder,
                        "Rejected reordering preserves notes and navigation")
        }

        store.create(.chapter, title: "Page numbering", parent: workbook)
        guard let chapter = store.folderID else { throw LibraryError.nodeNotFound }
        let first = try createSheet(in: chapter)
        let second = try createSheet(in: chapter)
        let third = try createSheet(in: chapter)
        try require([first, second, third].allSatisfy { store.library.node(id: $0)?.title == "" },
                    "New sheets store empty titles without substituting their page-number labels")
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==")!
        store.update(first) {
            $0.pageContent = PageContent(text: "Keep these notes — नमस्ते",
                strokes: [InkStroke(points: [InkPoint(x: 30, y: 40), InkPoint(x: 80, y: 60)])],
                textBoxes: [PageTextBox(x: 50, y: 70, text: "Caption")],
                equations: [NoteEquation(latex: "x^2")],
                images: [PageImage(x: 40, y: 50, width: 100, height: 100, imageData: png)])
        }
        store.rename(third, to: "A named page")
        guard let original = store.library.node(id: first) else { throw LibraryError.nodeNotFound }
        store.sheetID = first
        let titleEditOrder = store.library.nodes.map(\.id)
        let titleEditNumbers = store.library.children(of: chapter).compactMap(\.sheetNumber)
        for title in ["Physics", "Physics notes — café 日本語 नमस्ते", ""] {
            store.rename(first, to: title)
            guard let renamed = store.library.node(id: first) else { throw LibraryError.nodeNotFound }
            try require(store.errorMessage == nil && renamed.title == title,
                        "Consecutive title edits and clearing update the stored sheet name")
            try require(renamed.id == original.id && renamed.createdAt == original.createdAt
                        && renamed.pageContent == original.pageContent && renamed.order == original.order
                        && renamed.sheetNumber == original.sheetNumber && renamed.parentID == original.parentID
                        && store.library.nodes.map(\.id) == titleEditOrder
                        && store.library.children(of: chapter).compactMap(\.sheetNumber) == titleEditNumbers
                        && store.sheetID == first && store.folderID == chapter,
                        "Live title edits preserve page identity, creation metadata, complete content, numbering, order and selection")
            try require(store.flush() && store.errorMessage == nil, "Each live title edit saves successfully")
            let titleReload = NotesStore(directory: directory, preferences: preferences)
            guard let savedTitle = titleReload.library.node(id: first) else { throw LibraryError.nodeNotFound }
            try require(titleReload.errorMessage == nil && savedTitle.title == title
                        && savedTitle.id == original.id
                        && abs(savedTitle.createdAt.timeIntervalSince1970 - original.createdAt.timeIntervalSince1970) < 0.001
                        && savedTitle.pageContent == original.pageContent && savedTitle.order == original.order
                        && savedTitle.sheetNumber == original.sheetNumber && savedTitle.parentID == original.parentID
                        && titleReload.library.nodes.map(\.id) == titleEditOrder
                        && titleReload.library.children(of: chapter).compactMap(\.sheetNumber) == titleEditNumbers,
                        "Saved Unicode titles and blank titles reopen with page content, identity, metadata and numbering intact")
        }
        store.trash(second)
        try checkSequence([first, third], in: chapter)
        try require(store.library.node(id: second)?.isTrashed == true, "Deleted page remains recoverable in Trash")
        let appended = try createSheet(in: chapter)
        try checkSequence([first, third, appended], in: chapter)
        store.sheetID = first
        try require(store.reorderSheets(fromOffsets: IndexSet(integer: 2), toOffset: 1), "Page 3 can move between pages 1 and 2")
        try checkSequence([first, appended, third], in: chapter)
        try require(store.reorderSheets(fromOffsets: IndexSet(integer: 1), toOffset: 3), "A page can move downward to the end")
        try checkSequence([first, third, appended], in: chapter)
        try require(store.reorderSheets(fromOffsets: IndexSet(integer: 0), toOffset: 3), "The first page can move to the end")
        try checkSequence([third, appended, first], in: chapter)
        try require(store.reorderSheets(fromOffsets: IndexSet(integer: 2), toOffset: 0), "The final page can move to the start")
        try checkSequence([first, third, appended], in: chapter)
        try require(store.sheetID == first && store.folderID == chapter, "Reordering retains the selected editor identity")
        try require(store.library.node(id: first)?.pageContent == original.pageContent
                    && store.library.node(id: first)?.createdAt == original.createdAt
                    && store.library.node(id: third)?.title == "A named page",
                    "Reordering preserves text, ink, objects, image bytes, creation dates and titles")
        for id in [first, third, appended] { store.trash(id) }
        let restarted = try createSheet(in: chapter)
        try checkSequence([restarted], in: chapter)
        try require(store.library.node(id: first)?.pageContent == original.pageContent, "Restarting at Sheet 1 keeps deleted page content")

        store.create(.chapter, title: "Mixed siblings", parent: workbook)
        guard let mixed = store.folderID else { throw LibraryError.nodeNotFound }
        let mixedFirst = try createSheet(in: mixed)
        store.create(.topic, title: "Nested topic", parent: mixed)
        guard let topic = store.folderID else { throw LibraryError.nodeNotFound }
        let retained = try createSheet(in: mixed)
        let mixedSecond = try createSheet(in: mixed)
        let mixedThird = try createSheet(in: mixed)
        store.trash(retained)
        store.chooseFolder(mixed)
        store.sheetID = mixedSecond
        try require(store.reorderSheets(fromOffsets: IndexSet(integer: 2), toOffset: 1), "Visible offsets account for hidden folder and Trash siblings")
        try checkSequence([mixedFirst, mixedThird, mixedSecond], in: mixed)
        try require(store.library.children(of: mixed, includingTrash: true).map(\.id)
                    == [mixedFirst, topic, retained, mixedThird, mixedSecond], "Full sibling insertion keeps the folder and Trash positions")
        try require(store.reorderSheets(fromOffsets: IndexSet(integer: 0), toOffset: 3), "End insertion accounts for full sibling positions")
        try checkSequence([mixedThird, mixedSecond, mixedFirst], in: mixed)
        try require(store.sheetID == mixedSecond, "Mixed-sibling moves preserve selection")
        try rejectMove(IndexSet([0, 1]), to: 3, "Multiple-sheet drag is rejected")
        try rejectMove(IndexSet(integer: 99), to: 0, "Invalid source offset is rejected")
        try rejectMove(IndexSet(integer: 0), to: -1, "Negative destination is rejected")
        try rejectMove(IndexSet(integer: 0), to: 99, "Invalid destination offset is rejected")
        store.search = "Caption"
        try rejectMove(IndexSet(integer: 0), to: 1, "Search results cannot reorder a visible subset")
        store.search = ""
        store.filter = .favorites
        try rejectMove(IndexSet(integer: 0), to: 1, "Favorites cannot reorder a visible subset")
        store.filter = .trash
        try rejectMove(IndexSet(integer: 0), to: 1, "Trash cannot reorder active pages")
        store.filter = .all
        let nested = try createSheet(in: topic)
        store.chooseFolder(mixed)
        store.sheetID = mixedSecond
        let displayed = store.visibleSheets
        guard let source = displayed.firstIndex(where: { $0.id == mixedFirst }),
              let destination = displayed.firstIndex(where: { $0.id == nested }) else { throw LibraryError.nodeNotFound }
        try rejectMove(IndexSet(integer: source), to: destination, "Cross-parent drag in a descendant-inclusive list is rejected")

        let book = NoteNode(kind: .workbook, title: "Other workbook")
        let laterNode = NoteNode(parentID: book.id, kind: .chapter, title: "Other chapter")
        let earlierNode = NoteNode(parentID: book.id, kind: .chapter, title: "Earlier chapter",
                                   createdAt: laterNode.createdAt.addingTimeInterval(-60))
        store.importArchive(try LibraryArchive.encode(NoteLibrary(nodes: [book, laterNode, earlierNode])))
        guard let otherWorkbook = store.folderID,
              let otherChapter = store.children(otherWorkbook).first(where: { $0.title == laterNode.title })?.id,
              let earlier = store.children(otherWorkbook).first(where: { $0.title == earlierNode.title })?.id else {
            throw LibraryError.nodeNotFound
        }
        try require(store.children(otherWorkbook).map(\.id) == [earlier, otherChapter],
                    "Chapters with tied saved order appear in canonical order in the sidebar")
        try require(store.reorderSibling(otherChapter, in: otherWorkbook, relativeTo: earlier, after: false)
                    && store.children(otherWorkbook).map(\.id) == [otherChapter, earlier],
                    "A drop reorders the chapters from those displayed positions")
        store.chooseFolder(mixed)
        store.sheetID = mixedSecond
        store.setAutoSaveEnabled(false)
        try require(store.flush(), "Manual-save baseline is on disk")
        let baseline = store.library
        let savedBeforeDrag = try store.savedArchiveForDiagnostics()
        for (id, parent, target) in [(mixed, workbook, otherChapter), (mixed, otherWorkbook, chapter),
                                    (mixedFirst, mixed, nested), (retained, mixed, mixedFirst),
                                    (mixedFirst, mixed, retained), (mixedFirst, mixed, topic),
                                    (topic, mixed, topic), (mixedFirst, mixed, UUID())] {
            try require(!store.reorderSibling(id, in: parent, relativeTo: target, after: false),
                        "Drag rejects cross-parent, stale, hidden and unsupported items")
        }
        store.search = "Other"
        try require(!store.reorderSibling(mixed, in: workbook, relativeTo: chapter, after: false),
                    "A search started during a drag invalidates the drop")
        store.search = ""
        try require(store.reorderSibling(mixed, in: workbook, relativeTo: mixed, after: true)
                    && store.reorderSibling(mixedSecond, in: mixed, relativeTo: mixedThird, after: true),
                    "Self and already-adjacent drops are successful no-ops")
        try require(store.library == baseline && !store.hasUnsavedChanges,
                    "Rejected and redundant drops preserve the exact library and clean state")

        try require(store.reorderSibling(chapter, in: workbook, relativeTo: mixed, after: true),
                    "A chapter can drop after a sibling in its workbook")
        try require(store.library.children(of: workbook).map(\.id).suffix(2).elementsEqual([mixed, chapter])
                    && store.library.descendants(of: mixed) == baseline.descendants(of: mixed)
                    && store.library.descendants(of: chapter) == baseline.descendants(of: chapter)
                    && store.library.children(of: otherWorkbook) == baseline.children(of: otherWorkbook),
                    "Chapter order changes independently of both subtrees and the other workbook")
        try require(store.showsUnsavedIndicator(for: chapter) && store.showsUnsavedIndicator(for: workbook)
                    && !store.showsUnsavedIndicator(for: mixedSecond),
                    "Moving a chapter marks its order and workbook without dirtying page content")
        try require(store.reorderSibling(mixedFirst, in: mixed, relativeTo: mixedThird, after: false),
                    "A page can drop before a sibling in its chapter")
        try checkSequence([mixedFirst, mixedThird, mixedSecond], in: mixed)
        try require(store.showsUnsavedIndicator(for: mixedFirst) && store.showsUnsavedIndicator(for: mixed)
                    && store.folderID == mixed && store.sheetID == mixedSecond,
                    "A page drop tracks unsaved order and preserves the open editor")
        let diskAfterDrag = try store.savedArchiveForDiagnostics()
        try require(diskAfterDrag == savedBeforeDrag, "Manual-only reordering defers disk writes until Save")
        let archive = try store.archiveData()
        try require(store.flush() && store.errorMessage == nil, "Numbering and reordering save successfully")
        let saved = try store.savedArchiveForDiagnostics()
        try require(saved == archive, "Persistence writes the exact validated archive bytes")
        let reopened = NotesStore(directory: directory, preferences: preferences)
        try require(reopened.errorMessage == nil
                    && reopened.library.children(of: workbook).map(\.id) == store.library.children(of: workbook).map(\.id)
                    && reopened.library.children(of: mixed).filter { $0.kind == .sheet }.map(\.id) == [mixedFirst, mixedThird, mixedSecond]
                    && reopened.library.node(id: mixedFirst)?.sheetNumber == 1
                    && reopened.library.node(id: first)?.pageContent == original.pageContent,
                    "Reopening preserves page positions, numbering and retained image-bearing notes")
        return "Sheet numbering/store checks passed: \(checks), including blank/Unicode live titles, delete/reset, native move offsets, page and chapter drops, manual-save indicators, mixed siblings, rejection, selection/content preservation and exact save/reopen"
    }

    /// Exercise the real import-to-navigation path using a disposable library.
    static func runHierarchyChecks() throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-hierarchy-check-\(UUID())")
        let suite = "io.inotes.hierarchy-diagnostics.\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            preferences.removePersistentDomain(forName: suite)
        }
        func require(_ condition: @autoclosure () -> Bool, _ reason: String) throws {
            if !condition() { throw NSError(domain: "iNotes.HierarchyDiagnostics", code: 1, userInfo: [NSLocalizedDescriptionKey: reason]) }
        }
        let store = NotesStore(directory: directory, preferences: preferences)
        try store.selectWelcomePageForDiagnostics()
        guard let original = store.selectedSheet, let originalParent = original.parentID else { throw LibraryError.nodeNotFound }
        store.update(original.id) { $0.body = "outside-needle" }
        try require(store.flush(), "Initial legitimate note saves")
        let priorNodes = store.library.nodes
        let folders = (0..<127).map { _ in UUID() }
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        var sheets = (1...49_000).map { number in
            NoteNode(parentID: folders.last!, kind: .sheet, title: "", createdAt: date,
                     updatedAt: date, order: number, sheetNumber: number)
        }
        sheets[0].body = "inside-needle"
        sheets[0].isFavorite = true
        sheets[0].strokes = [InkStroke(points: [InkPoint(x: 10, y: 20)], width: 0.8)]
        let ancestors = folders.enumerated().map { index, id in
            NoteNode(id: id, parentID: index == 0 ? nil : folders[index - 1],
                     kind: index == 0 ? .workbook : index == 1 ? .chapter : .topic,
                     title: "Folder", createdAt: date, updatedAt: date,
                     lastSheetNumber: index == 126 ? sheets.count : 0)
        }
        let archive = try LibraryArchive.encode(NoteLibrary(nodes: sheets + ancestors))
        let start = ProcessInfo.processInfo.systemUptime
        store.importArchive(archive)
        let importedIn = ProcessInfo.processInfo.systemUptime - start
        try require(store.errorMessage == nil, "Near-limit archive imports successfully")
        guard let root = store.folderID, let selected = store.selectedSheet else { throw LibraryError.nodeNotFound }
        let queryStart = ProcessInfo.processInfo.systemUptime
        let visible = store.visibleSheets
        let queryIn = ProcessInfo.processInfo.systemUptime - queryStart
        try require(queryIn < 5, "Near-limit folder selection remains bounded")
        try require(visible.count == sheets.count && visible.first?.sheetNumber == 1 && visible.last?.sheetNumber == 49_000, "Untitled sheets keep their sequence and ordering")
        try require(selected.title.isEmpty && selected.body == sheets[0].body && selected.strokes == sheets[0].strokes, "Import preserves title, text and ink")
        let previousIDs = Set(priorNodes.map(\.id))
        try require(store.library.nodes.filter { previousIDs.contains($0.id) } == priorNodes, "Import leaves previous notes unchanged")
        store.search = "outside-needle"
        try require(store.visibleSheets.map(\.id) == [original.id], "Search still spans folders")
        store.search = ""; store.filter = .favorites; store.folderID = originalParent
        try require(store.visibleSheets.map(\.id) == [selected.id], "Favorites still ignores the folder filter")
        store.trash(selected.id); store.filter = .trash
        try require(store.visibleSheets.map(\.id) == [selected.id], "Trash still ignores the folder filter")
        store.restore(selected.id)
        store.move(selected.id, to: originalParent)
        store.chooseFolder(root)
        try require(store.visibleSheets.count == sheets.count - 1, "Moving a sheet updates subtree membership immediately")
        try require(store.flush(), "Near-limit imported library saves")
        return "Hierarchy security checks passed: 49,127-node leaf-first import \(String(format: "%.3f", importedIn))s; folder query \(String(format: "%.3f", queryIn))s; original notes, untitled numbering, text/ink, search, Favorites, Trash and moves preserved"
    }

    static func run() throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("iNotes-store-check-\(UUID())")
        let suite = "io.inotes.diagnostics.\(UUID())"
        let preferences = UserDefaults(suiteName: suite)!
        defer {
            try? FileManager.default.removeItem(at: directory)
            preferences.removePersistentDomain(forName: suite)
        }
        func require(_ condition: @autoclosure () -> Bool, _ reason: String) throws {
            if !condition() { throw NSError(domain: "iNotes.StoreDiagnostics", code: 1, userInfo: [NSLocalizedDescriptionKey: reason]) }
        }
        let updateSettings: [String: Any] = [
            "SUFeedURL": "https://github.com/icode100/iNotes/releases/latest/download/appcast.xml",
            "SUPublicEDKey": Data(repeating: 7, count: 32).base64EncodedString(),
            "SUVerifyUpdateBeforeExtraction": true,
            "SURequireSignedFeed": true,
            "SUSignedFeedFailureExpirationInterval": 0
        ]
        try require(AppUpdater.configuration(in: updateSettings).valid, "Signed HTTPS release configuration is accepted")
        for rejectedFeed in ["http://example.com/appcast.xml", "file:///tmp/appcast.xml", "https://user:secret@example.com/feed", "https://example.com/feed#fragment", "https://example.com:bad/feed", "https://example.com:65536/feed", "https://example.com:0/feed"] {
            var invalid = updateSettings
            invalid["SUFeedURL"] = rejectedFeed
            try require(!AppUpdater.configuration(in: invalid).valid, "Unsafe update feed is rejected")
        }
        var unsignedUpdates = updateSettings
        unsignedUpdates["SUVerifyUpdateBeforeExtraction"] = false
        try require(!AppUpdater.configuration(in: unsignedUpdates).valid, "Unsigned archive updates are rejected")
        unsignedUpdates = updateSettings
        unsignedUpdates["SURequireSignedFeed"] = false
        try require(!AppUpdater.configuration(in: unsignedUpdates).valid, "Unsigned update feeds are rejected")
        for expiry in [nil, 20 * 24 * 60 * 60, -1, "invalid"] as [Any?] {
            var invalid = updateSettings
            invalid["SUSignedFeedFailureExpirationInterval"] = expiry
            try require(!AppUpdater.configuration(in: invalid).valid, "Unsigned-feed fallback must stay disabled")
        }
        var invalidKey = updateSettings
        invalidKey["SUPublicEDKey"] = Data(repeating: 7, count: 31).base64EncodedString()
        try require(!AppUpdater.configuration(in: invalidKey).valid, "Invalid public-key length is rejected")
        try require(!AppUpdater.configuration(in: [:]).valid, "An unconfigured updater remains dormant")
        let store = NotesStore(directory: directory, preferences: preferences)
        try require(store.errorMessage == nil && !store.dirty, "New library must save successfully")
        try store.selectWelcomePageForDiagnostics()
        guard let sheet = store.selectedSheet else { throw CocoaError(.fileReadCorruptFile) }
        store.update(sheet.id) {
            $0.body = "Integration test: नमस्ते 👋 café"; $0.tags = ["integration"]; $0.isFavorite = true
            $0.paperStyle = .grid
            $0.strokes = [InkStroke(points: [InkPoint(x: 40, y: 90, pressure: 0.7), InkPoint(x: 100, y: 120, pressure: 0.4)], style: .pencil)]
        }
        try require(store.dirty, "Editing marks library dirty")
        try require(store.flush(), "Store flush saves the working copy")
        let reopened = NotesStore(directory: directory, preferences: preferences)
        try require(reopened.library.node(id: sheet.id)?.body == "Integration test: नमस्ते 👋 café", "Reopen preserves Unicode notes")
        try require(reopened.library.node(id: sheet.id)?.paperStyle == .grid && reopened.library.node(id: sheet.id)?.strokes.first?.style == .pencil, "Paper and handwriting style persist on the same typed sheet")
        let previousBody = store.library.node(id: sheet.id)?.body
        store.update(sheet.id) {
            $0.body = "Rejected transaction"
            $0.images = (0...PageImageLimits.maximumImagesPerPage).map { _ in PageImage(imageData: Data()) }
        }
        try require(store.library.node(id: sheet.id)?.body == previousBody && store.errorMessage != nil, "Oversized edits are rejected without losing saved or exportable content")
        store.errorMessage = nil
        let workbook = store.library.roots.first!.id
        store.create(.chapter, title: "Empty chapter", parent: workbook)
        try require(store.folderID != nil && store.sheetID == nil, "New empty chapter clears the unrelated editor selection")
        let before = store.library.nodes.count
        store.importArchive(try store.archiveData())
        try require(store.library.nodes.count == before * 2, "Import adds independent notebooks")
        try require(store.flush(), "Imported notebooks save")
        let drive = directory.appendingPathComponent("Drive", isDirectory: true)
        try FileManager.default.createDirectory(at: drive, withIntermediateDirectories: true)
        store.driveFolder = drive
        store.backupNow(to: .googleDrive, workbookID: workbook)
        try NotesStore.waitForHistoryDiagnostics { store.completedHistoryDiagnostics(.googleDrive) }
        try require(store.errorMessage == nil && store.lastBackup != nil, "Workbook backup writes successfully: \(store.errorMessage ?? "")")
        guard let history = store.historyDiagnostics(.googleDrive) else { throw LibraryError.nodeNotFound }
        let revisions = try history.revisions(for: workbook)
        try require(revisions.count == 1, "First checkpoint produces one workbook revision")
        let backup = try history.restore(revisions[0].id, of: workbook)
        try require(backup.nodes.count == before, "Workbook backup contains its complete subtree with no sibling workbook")
        store.update(sheet.id) { $0.body += "\nLast edit before quit" }
        try require(store.prepareForQuit(), "Normal quit flushes local changes")
        let afterQuit = try LibraryArchive.decode(store.savedArchiveForDiagnostics())
        try require(afterQuit.node(id: sheet.id)?.body.hasSuffix("Last edit before quit") == true,
            "Normal quit preserves edits without waiting for a folder write")
        store.disconnectDrive()
        let savedLibrary = directory.appendingPathComponent("SavedLibrary.json")
        try FileManager.default.moveItem(at: store.indexURL, to: savedLibrary)
        try FileManager.default.createDirectory(at: store.indexURL, withIntermediateDirectories: false)
        store.update(sheet.id) { $0.body += "\nKeep this edit when update restart is postponed" }
        try require(!store.prepareForQuit() && store.dirty, "A failed local save postpones quit/update without discarding edits")
        try FileManager.default.removeItem(at: store.indexURL)
        try FileManager.default.moveItem(at: savedLibrary, to: store.indexURL)
        try require(store.prepareForQuit() && !store.dirty, "A postponed quit/update can retry after storage is repaired")
        let retried = NotesStore(directory: directory, preferences: preferences)
        try require(retried.library.node(id: sheet.id)?.body.hasSuffix("Keep this edit when update restart is postponed") == true, "Retry preserves the latest edit on disk")
        return "Store and updater checks passed: autosave, reopen, import, Drive-folder backup, quit flush, failed-save restart protection/retry, and 16 signed-update configuration checks"
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: NotesStore?
    var openWorkbooksWindow: (() -> Void)?
    private var handlingQuit = false

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let item = NSMenuItem(title: "New Window", action: #selector(openWindowFromDock(_:)), keyEquivalent: "")
        item.target = self
        item.isEnabled = openWorkbooksWindow != nil
        menu.addItem(item)
        return menu
    }

    @objc private func openWindowFromDock(_ sender: NSMenuItem) {
        openWorkbooksWindow?()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store else { return .terminateNow }
        guard !handlingQuit else { return .terminateCancel }
        handlingQuit = true
        defer { handlingQuit = false }
        if store.prepareForQuit() { return .terminateNow }
        if !store.autoSaveEnabled && store.hasUnsavedChanges {
            let alert = NSAlert()
            alert.messageText = "Save your changes before quitting iNotes?"
            alert.informativeText = "Auto Save is off. Discarding changes keeps the last saved version of your library."
            alert.addButton(withTitle: "Save and Quit")
            alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
            alert.addButton(withTitle: "Discard and Quit").hasDestructiveAction = true
            switch alert.runModal() {
            case .alertFirstButtonReturn:
                if store.prepareForQuit(saveUnsaved: true) { return .terminateNow }
            case .alertThirdButtonReturn:
                return .terminateNow
            default:
                return .terminateCancel
            }
        }
        let alert = NSAlert()
        alert.messageText = "Your latest changes could not be saved"
        alert.informativeText = "Keep iNotes open and export a backup from the File menu before quitting."
        alert.addButton(withTitle: "Keep iNotes Open")
        alert.addButton(withTitle: "Quit Without Saving")
        return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }
}
#endif
