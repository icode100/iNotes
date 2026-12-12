import Foundation

/// In-memory search of folder names and explicitly tagged pages.
public struct NotebookSearchIndex: Sendable {
    private var entries: [UUID: Entry] = [:]

    public init(nodes: [NoteNode] = []) {
        for node in nodes { update(node) }
    }

    public mutating func update(_ node: NoteNode) {
        let fields = node.kind == .sheet ? node.tags : [node.title]
        guard entries[node.id]?.fields != fields else { return }
        if fields.allSatisfy(\.isEmpty) {
            remove(node.id)
        } else {
            entries[node.id] = Entry(fields: fields)
        }
    }

    public mutating func remove(_ id: UUID) {
        entries.removeValue(forKey: id)
    }

    /// Every nonempty query word must match a name or a tag on the same item.
    /// An empty query has no search results. Browsing and ordering belong to callers.
    public func matchingIDs(_ query: String, within scope: Set<UUID>? = nil) -> Set<UUID> {
        let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return [] }
        let required = tokens.reduce(into: BloomMask()) { mask, token in
            if let trigrams = BloomMask(fields: CollectionOfOne(token)) {
                mask.low |= trigrams.low
                mask.high |= trigrams.high
            }
        }
        var matches: Set<UUID> = []
        if let scope, scope.count < entries.count {
            for id in scope where entries[id]?.matches(tokens, requiring: required) == true {
                matches.insert(id)
            }
        } else {
            for (id, entry) in entries where (scope?.contains(id) ?? true) && entry.matches(tokens, requiring: required) {
                matches.insert(id)
            }
        }
        return matches
    }

    private struct Entry: Sendable {
        let fields: [String]
        let trigrams: BloomMask?

        init(fields: [String]) {
            self.fields = fields
            self.trigrams = BloomMask(fields: fields)
        }

        func matches(_ tokens: [String], requiring required: BloomMask) -> Bool {
            if let trigrams, !trigrams.includes(required) { return false }
            return tokens.allSatisfy { token in
                fields.contains { field in
                    field.range(of: token, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                }
            }
        }
    }

    private struct BloomMask: Sendable {
        var low: UInt64 = 0
        var high: UInt64 = 0

        init() {}

        /// Short inputs need no bits. For Unicode, control characters, or oversized
        /// tag lists, defer to Foundation so the filter cannot discard a real match.
        init?(fields: some Sequence<String>) {
            var remaining = 4096
            for field in fields {
                var gram: UInt32 = 0
                var length = 0
                for byte in field.utf8 {
                    guard (32...126).contains(byte), remaining > 0 else { return nil }
                    remaining -= 1
                    length += 1
                    let folded = (65...90).contains(byte) ? byte + 32 : byte
                    gram = ((gram << 8) | UInt32(folded)) & 0x00ff_ffff
                    if length >= 3 { insert(gram) }
                }
            }
        }

        private mutating func insert(_ gram: UInt32) {
            // Mix the three bytes before selecting one bit in each word.
            var hash = (gram ^ (gram >> 16)) &* 0x045d_9f3b
            hash = (hash ^ (hash >> 16)) &* 0x045d_9f3b
            hash ^= hash >> 16
            low |= UInt64(1) << (hash & 63)
            high |= UInt64(1) << ((hash >> 6) & 63)
        }

        func includes(_ other: BloomMask) -> Bool {
            (low & other.low) == other.low && (high & other.high) == other.high
        }
    }
}
