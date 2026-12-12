#ifndef INOTES_RETENTION_H
#define INOTES_RETENTION_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    uint64_t metadata_bytes;
    uint32_t first_object;
    uint32_t object_count;
} InotesRetentionRevision;

typedef struct {
    uint32_t revision_index;
    uint8_t is_protected;
} InotesRetentionCandidate;

/*
 * Indices in object_references address object_bytes. Revision ranges partition
 * object_references. Candidates are listed from highest to lowest priority.
 * A protected candidate survives even when it exceeds maximum_bytes.
 *
 * retained (revision_count bytes) and reachable (object_count bytes) receive
 * 0/1 flags on success. The caller owns all buffers. A null pointer is accepted
 * for zero-length buffers. Nonempty buffers must cover their declared length,
 * be aligned, and stay valid for the call. Output buffers must not overlap any
 * other buffer. Return codes are 0 for success, 1 for invalid input and 2 if
 * the planner fails internally. The caller must discard output on failure.
 */
int32_t inotes_retention_plan(
    const InotesRetentionRevision *revisions, size_t revision_count,
    const uint64_t *object_bytes, size_t object_count,
    const uint32_t *object_references, size_t reference_count,
    const InotesRetentionCandidate *candidates, size_t candidate_count,
    uint64_t maximum_bytes, uint8_t *retained, uint8_t *reachable);

#ifdef __cplusplus
}
#endif

#endif
