#if INOTES_RUST_RETENTION
import INotesRustRetention
#endif

enum VersionRetention {
    struct Candidate {
        let id: String
        let metadataBytes: Int64
        let objects: [String: Int].Keys
        let isProtected: Bool
    }

    struct Membership {
        #if INOTES_RUST_RETENTION
        fileprivate let indices: [String: UInt32]
        fileprivate let flags: [UInt8]

        var count: Int { flags.reduce(0) { $0 + Int($1) } }

        func contains(_ id: String) -> Bool {
            guard let index = indices[id] else { return false }
            return flags[Int(index)] == 1
        }
        #else
        fileprivate let ids: Set<String>

        var count: Int { ids.count }

        func contains(_ id: String) -> Bool { ids.contains(id) }
        #endif
    }

    static func plan(_ candidates: [Candidate], maximumBytes: Int64, objectSize: (String) -> Int64) throws
        -> (retained: Membership, reachable: Membership) {
        #if INOTES_RUST_RETENTION
        var revisions: [InotesRetentionRevision] = []
        var revisionIndices: [String: UInt32] = [:]
        var objectIndices: [String: UInt32] = [:]
        var objectBytes: [UInt64] = []
        var references: [UInt32] = []
        var priority: [InotesRetentionCandidate] = []
        for candidate in candidates {
            let revisionIndex: UInt32
            if let known = revisionIndices[candidate.id] {
                revisionIndex = known
            } else {
                guard let index = UInt32(exactly: revisions.count),
                      let firstObject = UInt32(exactly: references.count),
                      let objectCount = UInt32(exactly: candidate.objects.count) else {
                    throw VersionStoreError.inspectionLimit
                }
                for id in candidate.objects {
                    if let index = objectIndices[id] {
                        references.append(index)
                    } else {
                        guard let index = UInt32(exactly: objectBytes.count) else {
                            throw VersionStoreError.inspectionLimit
                        }
                        objectBytes.append(UInt64(objectSize(id)))
                        objectIndices[id] = index
                        references.append(index)
                    }
                }
                revisions.append(.init(metadata_bytes: UInt64(candidate.metadataBytes),
                                       first_object: firstObject, object_count: objectCount))
                revisionIndices[candidate.id] = index
                revisionIndex = index
            }
            priority.append(.init(revision_index: revisionIndex, is_protected: candidate.isProtected ? 1 : 0))
        }

        var retained = [UInt8](repeating: 0, count: revisions.count)
        var reachable = [UInt8](repeating: 0, count: objectBytes.count)
        guard inotes_retention_plan(revisions, revisions.count, objectBytes, objectBytes.count,
                                    references, references.count, priority, priority.count, UInt64(maximumBytes),
                                    &retained, &reachable) == 0 else {
            throw VersionStoreError.inspectionLimit
        }
        return (Membership(indices: revisionIndices, flags: retained),
                Membership(indices: objectIndices, flags: reachable))
        #else
        var retained = Set<String>()
        var reachable = Set<String>()
        var remaining = UInt64(maximumBytes)
        for candidate in candidates where !retained.contains(candidate.id) {
            let cost = candidate.objects.reduce(UInt64(candidate.metadataBytes)) { total, id in
                guard !reachable.contains(id) else { return total }
                let added = total.addingReportingOverflow(UInt64(objectSize(id)))
                return added.overflow ? .max : added.partialValue
            }
            guard candidate.isProtected || cost <= remaining else { continue }
            retained.insert(candidate.id)
            reachable.formUnion(candidate.objects)
            remaining -= min(remaining, cost)
        }
        return (Membership(ids: retained), Membership(ids: reachable))
        #endif
    }
}
