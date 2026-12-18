import Foundation

struct VersionSnapshot: Codable {
    let formatVersion: Int
    let modifiedAt: Date
    let nodes: [String]
    let templates: [String]

    init(library: NoteLibrary, write: (Data) throws -> String,
         writeNode: (Data) throws -> String) throws {
        let encoder = Self.encoder()
        formatVersion = library.formatVersion
        modifiedAt = library.modifiedAt
        nodes = try library.nodes.map { node in
            var metadata = node
            metadata.pageContent = PageContent()
            metadata.attachments = []
            let page = try VersionPage(content: node.pageContent, attachments: node.attachments,
                                       encoder: encoder, write: write)
            return try writeNode(encoder.encode(VersionNode(metadata: metadata, page: page)))
        }
        templates = try library.savedPageTemplates.map { template in
            let page = try VersionPage(content: template.content, attachments: template.attachments,
                                       encoder: encoder, write: write)
            let metadata = VersionTemplate(id: template.id, name: template.name, paper: template.paperStyle,
                                           guide: template.pageTemplate, pattern: template.templateLinePattern, page: page)
            return try write(encoder.encode(metadata))
        }
    }

    static func nodeContentMatches(_ bytes: Data, previous: Data, decoder: JSONDecoder) throws -> Bool {
        let candidate = try decoder.decode(VersionNode.self, from: bytes)
        let saved = try decoder.decode(VersionNode.self, from: previous)
        var metadata = candidate.metadata
        metadata.updatedAt = saved.metadata.updatedAt
        // A text change can preserve Swift string equality while changing its Unicode bytes.
        let encoder = Self.encoder()
        return try encoder.encode(VersionNode(metadata: metadata, page: candidate.page)) == encoder.encode(saved)
    }

    func restore(read: (String) throws -> Data) throws -> NoteLibrary {
        guard nodes.count + templates.count <= 50_000, modifiedAt.timeIntervalSinceReferenceDate.isFinite,
              Set(nodes).count == nodes.count, Set(templates).count == templates.count else {
            throw VersionStoreError.invalidRevision
        }
        let decoder = JSONDecoder()
        // Binary payloads and ink groups can be referenced by many pages or
        // templates. Decode each once, keeping copy-on-write storage shared.
        // Node metadata is unique and can be released as each page is built.
        var assets: [String: Data] = [:]
        var ink: [String: [InkStroke]] = [:]
        func readAsset(_ hash: String) throws -> Data {
            if let cached = assets[hash] { return cached }
            let data = try read(hash)
            assets[hash] = data
            return data
        }
        func readInk(_ hash: String) throws -> [InkStroke] {
            if let cached = ink[hash] { return cached }
            let group = try decoder.decode([InkStroke].self, from: read(hash))
            guard !group.isEmpty, group.count <= VersionPage.strokesPerGroup else {
                throw VersionStoreError.invalidRevision
            }
            ink[hash] = group
            return group
        }
        let restoredNodes = try nodes.map { reference in
            let version = try decoder.decode(VersionNode.self, from: read(reference))
            var node = version.metadata
            (node.pageContent, node.attachments) = try version.page.restore(read: readAsset, readInk: readInk)
            return node
        }
        let restoredTemplates = try templates.map { reference in
            let version = try decoder.decode(VersionTemplate.self, from: read(reference))
            var page = NoteNode(kind: .sheet, title: "", paperStyle: version.paper,
                                pageTemplate: version.guide, templateLinePattern: version.pattern)
            (page.pageContent, page.attachments) = try version.page.restore(read: readAsset, readInk: readInk)
            var template = SavedPageTemplate(page: page, name: version.name)
            template.id = version.id
            return template
        }
        return NoteLibrary(versionStoreNodes: restoredNodes, templates: restoredTemplates,
                           modifiedAt: modifiedAt, formatVersion: formatVersion)
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        // Native Date's reference interval avoids a second milliseconds conversion
        // after decoding the durable archive.
        return encoder
    }
}

private struct VersionNode: Codable {
    let metadata: NoteNode
    let page: VersionPage
}

private struct VersionTemplate: Codable {
    let id: UUID
    let name: String
    let paper: PaperStyle
    let guide: PageTemplate
    let pattern: LinePattern
    let page: VersionPage
}

private struct VersionPage: Codable {
    static let strokesPerGroup = 64

    struct Image: Codable {
        var metadata: PageImage
        let pixels: String
    }

    struct Attachment: Codable {
        var metadata: NoteAttachment
        let bytes: String
    }

    var content: PageContent
    let images: [Image]
    let attachments: [Attachment]
    let richText: String?
    let nativeInk: String?
    let inkGroups: [String]

    init(content original: PageContent, attachments files: [NoteAttachment],
         encoder: JSONEncoder, write: (Data) throws -> String) throws {
        content = original
        content.images = []
        content.rtfData = nil
        content.pencilKitData = nil
        content.strokes = []
        images = try original.images.map { image in
            var metadata = image
            metadata.imageData = Data()
            return Image(metadata: metadata, pixels: try write(image.imageData))
        }
        attachments = try files.map { file in
            var metadata = file
            metadata.data = Data()
            return Attachment(metadata: metadata, bytes: try write(file.data))
        }
        richText = try original.rtfData.map(write)
        nativeInk = try original.pencilKitData.map(write)

        // Tail appends replace at most one small group. A single unusually long
        // stroke occupies its own object, subject to the page's point limit.
        var groups: [String] = []
        var first = 0
        var points = 0
        for (index, stroke) in original.strokes.enumerated() {
            if index > first, (index - first == Self.strokesPerGroup || points + stroke.points.count > 8_192) {
                groups.append(try write(encoder.encode(Array(original.strokes[first..<index]))))
                first = index
                points = 0
            }
            points += stroke.points.count
        }
        if first < original.strokes.count {
            groups.append(try write(encoder.encode(Array(original.strokes[first...]))))
        }
        inkGroups = groups
    }

    func restore(read: (String) throws -> Data, readInk: (String) throws -> [InkStroke]) throws -> (PageContent, [NoteAttachment]) {
        guard images.count <= PageImageLimits.maximumImagesPerPage,
              inkGroups.count <= InkGeometryLimits.maximumStrokeCount else { throw VersionStoreError.invalidRevision }
        var restored = content
        restored.images = try images.map { image in
            var value = image.metadata
            value.imageData = try read(image.pixels)
            return value
        }
        restored.rtfData = try richText.map(read)
        restored.pencilKitData = try nativeInk.map(read)
        restored.strokes = []
        var remainingPoints = InkGeometryLimits.maximumPointCount
        for reference in inkGroups {
            let group = try readInk(reference)
            guard restored.strokes.count + group.count <= InkGeometryLimits.maximumStrokeCount else {
                throw LibraryError.tooLarge
            }
            for stroke in group {
                guard stroke.points.count <= remainingPoints else { throw LibraryError.tooLarge }
                remainingPoints -= stroke.points.count
            }
            restored.strokes.append(contentsOf: group)
        }
        let restoredAttachments = try attachments.map { file in
            var value = file.metadata
            value.data = try read(file.bytes)
            return value
        }
        return (restored, restoredAttachments)
    }
}
