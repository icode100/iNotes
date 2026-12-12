import Foundation

@main
struct VersionStoreLinkCheck {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let owner = UUID()
        let policy = BackupRetentionPolicy(recentCount: 4, dailyDays: 0, monthlyMonths: 0, maximumBytes: 20_000)
        let store = VersionStore(destination: root, ownerID: owner, policy: policy)
        var library = NoteLibrary()
        let workbook = try library.create(kind: .workbook, title: "Workbook")
        let chapter = try library.create(kind: .chapter, title: "Chapter", parentID: workbook)
        let page = try library.create(kind: .sheet, title: "First draft", parentID: chapter)

        guard var node = library.node(id: page) else { throw VersionStoreError.invalidRevision }
        let shared = Data(repeating: 23, count: 10_000)
        node.attachments = [NoteAttachment(filename: "Shared.bin", data: shared)]
        try library.update(node)
        let first = try store.save(archive: LibraryArchive.encode(library))

        try library.rename(id: page, title: "Second draft")
        let second = try store.save(archive: LibraryArchive.encode(library))
        let before = try store.revisions()
        guard before.map(\.id) == [second.revisionID, first.revisionID] else {
            throw VersionStoreError.invalidRevision
        }

        guard var heavier = library.node(id: page) else { throw VersionStoreError.invalidRevision }
        heavier.attachments.append(NoteAttachment(filename: "New.bin", data: Data(repeating: 97, count: 10_000)))
        try library.update(heavier)
        let third = try store.save(archive: LibraryArchive.encode(library))
        let history = try store.revisions()
        guard history.map(\.id) == [third.revisionID, second.revisionID],
              history.allSatisfy(\.isAvailable),
              try store.restore(second.revisionID).node(id: page)?.title == "Second draft",
              try store.restore(third.revisionID).node(id: page)?.attachments.map(\.data) == heavier.attachments.map(\.data) else {
            throw VersionStoreError.invalidRevision
        }
        print("Rust-linked VersionStore retained two recoverable revisions and kept their shared attachment.")
    }
}
