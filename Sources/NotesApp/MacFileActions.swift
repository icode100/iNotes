#if os(macOS)
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import NotesCore

private struct NotebookExportActionKey: EnvironmentKey {
    static let defaultValue: (UUID, GroupedExportPlan.Format) -> Void = { _, _ in }
}

private extension EnvironmentValues {
    var exportNotebook: (UUID, GroupedExportPlan.Format) -> Void {
        get { self[NotebookExportActionKey.self] }
        set { self[NotebookExportActionKey.self] = newValue }
    }
}

struct NotebookExportButtons: View {
    let folder: NoteNode
    @Environment(\.exportNotebook) private var export

    var body: some View {
        if folder.kind == .workbook {
            Button("Export workbook as single PDF…") { export(folder.id, .pdf) }
            Button("Export workbook as PDF bundle (ZIP)…") { export(folder.id, .zip) }
        } else {
            let kind = folder.kind == .chapter ? "chapter" : "topic"
            Button("Export \(kind) as PDF…") { export(folder.id, .pdf) }
            Button("Export \(kind) as PDF bundle (ZIP)…") { export(folder.id, .zip) }
        }
    }
}

/// The workspace owns the save panel and the operation so moving between
/// pages or closing a context menu cannot abandon an export.
struct NotebookExportPresenter: ViewModifier {
    @EnvironmentObject private var store: NotesStore
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("workspaceTheme") private var scenery = "classic"
    @AppStorage("pageColorScheme") private var paper = "system"
    @ViewState private var task: Task<Void, Never>?
    @ViewState private var progress: GroupedPageExport.Progress?

    func body(content: Content) -> some View {
        content.environment(\.exportNotebook, start)
            .sheet(isPresented: Binding(get: { progress != nil }, set: { _ in })) {
                if let progress {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(progress.completedPages == progress.totalPages ? "Saving export…" : "Exporting pages").font(.headline)
                        ProgressView(value: Double(progress.completedPages), total: Double(max(1, progress.totalPages)))
                        if progress.completedPages > 0 && progress.completedPages < progress.totalPages {
                            Text(progress.currentTitle).lineLimit(1).foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("\(progress.completedPages) of \(progress.totalPages) pages").monospacedDigit()
                            Spacer()
                            Button("Cancel") { task?.cancel() }.keyboardShortcut(.cancelAction)
                        }
                    }.padding(22).frame(width: 340).interactiveDismissDisabled()
                }
            }
            .onDisappear { task?.cancel() }
    }

    private func start(_ folderID: UUID, _ format: GroupedExportPlan.Format) {
        guard task == nil else { return }
        let library = store.library
        do {
            let plan = try GroupedExportPlan.make(library: library, rootID: folderID, format: format)
            let panel = NSSavePanel()
            panel.title = format == .zip ? "Save PDF bundle" : "Save notebook PDF"
            panel.allowedContentTypes = [format == .zip ? .zip : .pdf]
            panel.nameFieldStringValue = plan.suggestedFilename
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let destination = panel.url else { return }
            let theme = (PageColorScheme(rawValue: paper) ?? .system).resolved(isDark: colorScheme == .dark, scenery: scenery)
            progress = .init(completedPages: 0, totalPages: plan.outputPageCount, currentTitle: plan.suggestedFilename)
            task = Task { @MainActor in
                defer { progress = nil; task = nil }
                do {
                    _ = try await GroupedPageExport.write(plan: plan, library: library, to: destination, theme: theme,
                                                          shouldCancel: { Task.isCancelled }, progress: { progress = $0 })
                } catch is CancellationError {
                    return
                } catch {
                    store.errorMessage = error.localizedDescription
                }
            }
        } catch { store.errorMessage = error.localizedDescription }
    }
}

@MainActor
enum MacFileActions {
    static func chooseDriveFolder(_ store: NotesStore) {
        chooseBackupFolder(store, destination: .googleDrive)
    }

    static func chooseBackupFolder(_ store: NotesStore, destination: BackupDestination) {
        let panel = NSOpenPanel()
        panel.title = "Auto-save to \(destination.title)"
        panel.message = "Choose a folder inside \(destination.title) in Finder. iNotes saves workbook history there and the provider handles uploading. To transfer notes to another device, export a portable library backup."
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Connect Folder"
        if panel.runModal() == .OK, let url = panel.url { store.rememberBackupFolder(url, for: destination) }
    }

    static func save(_ data: Data, title: String, type: UTType, store: NotesStore) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do { try data.write(to: url, options: .atomic) }
            catch { store.errorMessage = error.localizedDescription }
        }
    }

    static func exportLibrary(_ store: NotesStore) {
        do { save(try store.archiveData(), title: "iNotes Backup.inotes", type: .iNotesArchive, store: store) }
        catch { store.errorMessage = error.localizedDescription }
    }

    static func importLibrary(_ store: NotesStore) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.iNotesArchive, .json]
        panel.allowsMultipleSelection = false
        panel.message = "Import adds a separate copy of the backup. Your existing notes are kept."
        if panel.runModal() == .OK, let url = panel.url {
            do { store.importArchive(try LibraryArchive.read(from: url), selectInLegacyWorkspace: false) }
            catch { store.errorMessage = error.localizedDescription }
        }
    }

    static func exportRichText(_ sheet: NoteNode, store: NotesStore) {
        do { save(try richTextData(sheet), title: sheet.displayTitle + ".rtf", type: .rtf, store: store) }
        catch { store.errorMessage = error.localizedDescription }
    }

    static func richTextData(_ sheet: NoteNode) throws -> Data {
        let result = NSMutableAttributedString(string: "")
        func append(_ text: String, rtf: Data? = nil, equation: Bool = false) {
            guard !text.isEmpty else { return }
            if result.length > 0 { result.append(NSAttributedString(string: "\n\n")) }
            if let rtf, let attributed = NSAttributedString(rtf: rtf, documentAttributes: nil), attributed.string == text {
                result.append(attributed)
            } else {
                result.append(NSAttributedString(string: text, attributes: [
                    .font: equation ? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular) : NSFont.systemFont(ofSize: 14)
                ]))
            }
        }
        append(sheet.body, rtf: sheet.richTextRTF)
        for box in sheet.textBoxes.sorted(by: { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }) { append(box.text, rtf: box.rtfData) }
        for equation in sheet.equations.sorted(by: { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }) {
            append("$$\n\(equation.latex)\n$$", equation: true)
        }
        for diagram in sheet.diagrams.sorted(by: { $0.y == $1.y ? $0.x < $1.x : $0.y < $1.y }) {
            append(diagram.plainText)
        }
        return try result.data(from: NSRange(location: 0, length: result.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    static func exportPagePNG(_ sheet: NoteNode, paper: InkPaper, theme: PageTheme = .light, store: NotesStore) {
        guard let data = UnifiedPageExport.png(text: sheet.body, rtfData: sheet.richTextRTF, strokes: sheet.strokes, paper: paper, theme: theme,
                                              pageTemplate: sheet.pageTemplate, templateLinePattern: sheet.templateLinePattern, textBoxes: sheet.textBoxes, equations: sheet.equations, images: sheet.images, diagrams: sheet.diagrams) else {
            store.errorMessage = "This page is too large for PNG export. Export PDF instead."
            return
        }
        save(data, title: sheet.displayTitle + ".png", type: .png, store: store)
    }

    static func exportPDF(_ sheet: NoteNode, theme: PageTheme = .light, store: NotesStore) {
        let data = UnifiedPageExport.pdf(text: sheet.body, rtfData: sheet.richTextRTF,
                                         strokes: sheet.strokes,
                                         paper: InkPaper(rawValue: sheet.paperStyle.rawValue) ?? .dotted, theme: theme,
                                         pageTemplate: sheet.pageTemplate, templateLinePattern: sheet.templateLinePattern, textBoxes: sheet.textBoxes, equations: sheet.equations, images: sheet.images, diagrams: sheet.diagrams)
        save(data, title: sheet.displayTitle + ".pdf", type: .pdf, store: store)
    }

}


struct NotesCommands: Commands {
    @ObservedObject var store: NotesStore
    @ObservedObject var updater: AppUpdater
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.workbookWindowCommands) private var workspaceCommands
    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { NativeUndoActions.undo() }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(NativeUndoActions.manager?.canUndo != true)
            Button("Redo") { NativeUndoActions.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(NativeUndoActions.manager?.canRedo != true)
        }
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { updater.checkForUpdates() }
                .disabled(updater.isConfigured && !updater.canCheckForUpdates)
        }
        CommandGroup(replacing: .newItem) {
            Button("New Page") { workspaceCommands?.addPage?() }
                .keyboardShortcut("n")
                .disabled(workspaceCommands?.addPage == nil)
            Button("Workbooks…") { openWindow(id: WorkbookWindow.sceneID) }
                .keyboardShortcut("o", modifiers: .command)
            if let createWorkbook = workspaceCommands?.createWorkbook {
                Button("New Workbook…", action: createWorkbook).keyboardShortcut("n", modifiers: [.command, .shift])
            }
        }
        CommandGroup(after: .newItem) {
            Divider()
            Button("Export Library Backup…") { MacFileActions.exportLibrary(store) }.keyboardShortcut("e", modifiers: [.command, .shift])
            Button("Import Library Backup…") { MacFileActions.importLibrary(store) }
            Divider()
            Button("Show Library in Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.indexURL.deletingLastPathComponent()]) }
        }
        CommandGroup(after: .textEditing) {
            Divider()
            Button("Search") { workspaceCommands?.focusSearch?() }
                .keyboardShortcut("f")
                .disabled(workspaceCommands?.focusSearch == nil)
        }
        CommandGroup(after: .sidebar) {
            Divider()
            Button("Zoom In") { PageZoomActions.perform(.zoomIn) }
                .keyboardShortcut("+", modifiers: .command)
            Button("Zoom Out") { PageZoomActions.perform(.zoomOut) }
                .keyboardShortcut("-", modifiers: .command)
            Button("Fit Page") { PageZoomActions.fit(.fitPage) }
            Button("Fit Page Width") { PageZoomActions.fit(.fitWidth) }
        }
        CommandMenu("Format") {
            Button("Bold") { RichTextEditor.perform(.bold) }.keyboardShortcut("b")
            Button("Italic") { RichTextEditor.perform(.italic) }.keyboardShortcut("i")
            Button("Underline") { RichTextEditor.perform(.underline) }.keyboardShortcut("u")
            Divider()
            Button("Heading") { RichTextEditor.perform(.heading) }
            Button("Body Text") { RichTextEditor.perform(.body) }
            Button("Bullet List") { RichTextEditor.perform(.bullet) }
            Button("Checklist") { RichTextEditor.perform(.checklist) }
        }
        CommandMenu("Tools") {
            ForEach(ToolShortcuts.all) { shortcut in
                Button(shortcut.title) { ToolShortcuts.activate(shortcut.tool) }
                    .keyboardShortcut(shortcut.keyEquivalent, modifiers: shortcut.modifiers)
            }
        }
    }
}

/// SwiftUI's default scene manager is separate from the native page's shared
/// text/ink history. Edit commands must follow the actual first responder.
@MainActor
enum NativeUndoActions {
    static var manager: UndoManager? {
        NSApp.keyWindow?.firstResponder?.undoManager ?? NSApp.keyWindow?.undoManager
    }
    static func undo() { if let manager, manager.canUndo { manager.undo() } }
    static func redo() { if let manager, manager.canRedo { manager.redo() } }
}
#endif
