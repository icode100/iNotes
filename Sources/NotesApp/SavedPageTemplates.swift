import SwiftUI
import NotesCore

enum PageTemplateRequest: Hashable, Identifiable {
    case save(pageID: UUID)
    case manage(workbookID: UUID?)
    var id: Self { self }
}

private struct PageTemplateRequestKey: EnvironmentKey {
    static let defaultValue: (PageTemplateRequest) -> Void = { _ in }
}

extension EnvironmentValues {
    var showPageTemplates: (PageTemplateRequest) -> Void {
        get { self[PageTemplateRequestKey.self] }
        set { self[PageTemplateRequestKey.self] = newValue }
    }
}

struct NewPageTemplateButtons: View {
    @EnvironmentObject private var store: NotesStore
    @Environment(\.workbookWorkspace) private var workspace
    let parentID: UUID

    var body: some View {
        Button("Empty page") { create(.blank) }
        ForEach(store.library.savedPageTemplates) { template in
            Button(template.name) {
                create(.saved(template.id))
            }
        }
    }

    private func create(_ choice: NewPageTemplateChoice) {
        if let workspace { workspace.addPage(parentID, choice) }
        else { store.create(.sheet, parent: parentID, usingTemplate: choice) }
    }
}

struct SavePageTemplateSheet: View {
    @EnvironmentObject private var store: NotesStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    @ViewState private var name: String
    @ViewState private var saveError: String?
    let pageID: UUID

    init(pageID: UUID, suggestedName: String) {
        self.pageID = pageID
        _name = ViewState(initialValue: suggestedName)
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !trimmed.isEmpty && trimmed.count <= 256 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Save page as template").font(.title2.bold())
            Text("New pages will start with a copy of this page’s content, attachments, and paper.")
                .font(.callout).foregroundStyle(.secondary)
            TextField("Template name", text: $name).textFieldStyle(.roundedBorder)
                .focused($nameFocused).onSubmit(save)
            if let saveError { Text(saveError).font(.callout).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save template", action: save).keyboardShortcut(.defaultAction).disabled(!canSave)
            }
        }.padding(24).frame(idealWidth: 410)
            .onAppear { nameFocused = true }
    }

    private func save() {
        guard canSave else { return }
        if store.savePageTemplate(from: pageID, name: trimmed) {
            dismiss()
        } else {
            saveError = store.errorMessage
            store.errorMessage = nil
        }
    }
}

struct SavedPageTemplatesSheet: View {
    @EnvironmentObject private var store: NotesStore
    @Environment(\.dismiss) private var dismiss
    @ViewState private var deletion: SavedPageTemplate?
    @ViewState private var editError: String?
    let workbookID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Saved page templates").font(.title2.bold())
            if let workbookID, let workbook = store.library.node(id: workbookID), !workbook.isTrashed {
                Text(workbook.title).font(.headline)
                Picker("Default for new pages", selection: Binding(get: { workbook.defaultPageTemplateID },
                    set: { selected in edit { store.setDefaultPageTemplate(selected, for: workbookID) } })) {
                    Text("Use Notebook defaults").tag(nil as UUID?)
                    ForEach(store.library.savedPageTemplates) { template in
                        Text(template.name).tag(Optional(template.id))
                    }
                }.pickerStyle(.menu)
            }
            if store.library.savedPageTemplates.isEmpty {
                ContentUnavailableView("No saved templates", systemImage: "doc.on.doc",
                    description: Text("Open a page and choose Save page as template from its page menu."))
            } else {
                List(store.library.savedPageTemplates) { template in
                    HStack {
                        Text(template.name)
                        Spacer()
                        Button(role: .destructive) { deletion = template } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).accessibilityLabel("Delete template " + template.name)
                    }
                }.accessibilityLabel("Saved templates")
            }
            if let editError { Text(editError).font(.callout).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(idealWidth: 440, minHeight: 300, idealHeight: 380)
            .confirmationDialog("Delete this template?", isPresented: Binding(get: { deletion != nil },
                set: { if !$0 { deletion = nil } }), titleVisibility: .visible, presenting: deletion) { template in
                    Button("Delete template", role: .destructive) { edit { store.removePageTemplate(template.id) } }
                    Button("Cancel", role: .cancel) {}
                } message: { template in
                    Text("Workbooks using “\(template.name)” will return to Notebook defaults. Pages already created keep their content.")
                }
    }

    private func edit(_ change: () -> Void) {
        change()
        editError = store.errorMessage
        if editError != nil { store.errorMessage = nil }
    }
}
