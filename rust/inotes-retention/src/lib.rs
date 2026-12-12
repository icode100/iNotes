//! Disk-independent selection and shared-byte accounting for iNotes history.
#![deny(unsafe_op_in_unsafe_fn)]

use std::{panic, ptr, slice};

const MAX_REVISIONS: usize = 256;
const MAX_REFERENCES: usize = 2_500_000;
const MAX_OBJECTS: usize = MAX_REFERENCES;
const MAX_CANDIDATES: usize = MAX_REVISIONS * 3;

#[repr(C)]
#[derive(Clone, Copy)]
pub struct InotesRetentionRevision {
    pub metadata_bytes: u64,
    pub first_object: u32,
    pub object_count: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct InotesRetentionCandidate {
    pub revision_index: u32,
    pub is_protected: u8,
}

#[derive(Debug, PartialEq, Eq)]
pub struct RetentionPlan {
    /// One 0/1 flag per revision, in input order.
    pub retained: Vec<u8>,
    /// One 0/1 flag per stored or referenced object, in input order.
    pub reachable: Vec<u8>,
}

#[derive(Debug, PartialEq, Eq)]
pub struct InvalidRetentionInput;

/// Select candidates in the supplied order, charging an object once across
/// all retained revisions. Calendar rules and file verification belong to the
/// caller. This function has no file access and cannot remove anything.
pub fn plan(
    revisions: &[InotesRetentionRevision],
    object_bytes: &[u64],
    object_references: &[u32],
    candidates: &[InotesRetentionCandidate],
    maximum_bytes: u64,
) -> Result<RetentionPlan, InvalidRetentionInput> {
    validate_lengths(
        revisions.len(),
        object_bytes.len(),
        object_references.len(),
        candidates.len(),
    )?;
    let mut offset = 0_usize;
    for revision in revisions {
        if revision.first_object as usize != offset {
            return Err(InvalidRetentionInput);
        }
        offset = offset.checked_add(revision.object_count as usize).ok_or(InvalidRetentionInput)?;
        if offset > object_references.len() {
            return Err(InvalidRetentionInput);
        }
    }
    if offset != object_references.len()
        || object_references
            .iter()
            .any(|&index| index as usize >= object_bytes.len())
        || candidates.iter().any(|candidate| {
            candidate.revision_index as usize >= revisions.len() || candidate.is_protected > 1
        })
    {
        return Err(InvalidRetentionInput);
    }

    let mut retained = vec![0; revisions.len()];
    let mut reachable = vec![0; object_bytes.len()];
    let mut remaining = maximum_bytes;
    // An attempt number lets repeated object references count only once, even
    // when an earlier candidate exceeded budget and left those objects unused.
    let mut seen_in_attempt = vec![0_u16; object_bytes.len()];
    for (attempt, candidate) in candidates.iter().enumerate() {
        let index = candidate.revision_index as usize;
        if retained[index] == 1 {
            continue;
        }
        let revision = revisions[index];
        let first = revision.first_object as usize;
        let references = &object_references[first..first + revision.object_count as usize];
        let mut cost = revision.metadata_bytes as u128;
        let marker = (attempt + 1) as u16;
        for &reference in references {
            let object = reference as usize;
            if reachable[object] == 0 && seen_in_attempt[object] != marker {
                seen_in_attempt[object] = marker;
                cost += object_bytes[object] as u128;
            }
        }
        if cost > remaining as u128 && candidate.is_protected == 0 {
            continue;
        }
        retained[index] = 1;
        remaining -= cost.min(remaining as u128) as u64;
        for &reference in references {
            reachable[reference as usize] = 1;
        }
    }
    Ok(RetentionPlan { retained, reachable })
}

fn validate_lengths(
    revisions: usize,
    objects: usize,
    references: usize,
    candidates: usize,
) -> Result<(), InvalidRetentionInput> {
    if revisions > MAX_REVISIONS
        || objects > MAX_OBJECTS
        || references > MAX_REFERENCES
        || candidates > MAX_CANDIDATES
    {
        return Err(InvalidRetentionInput);
    }
    Ok(())
}

fn valid_buffer<T>(ptr: *const T, len: usize) -> bool {
    len == 0 || (!ptr.is_null() && ptr.is_aligned())
}

// Safety: a nonempty buffer must be live, aligned and readable through len.
unsafe fn read_buffer<'a, T>(ptr: *const T, len: usize) -> &'a [T] {
    if len == 0 {
        &[]
    } else {
        unsafe { slice::from_raw_parts(ptr, len) }
    }
}

/// # Safety
/// All pointer arguments follow the buffer contract in inotes_retention.h.
#[no_mangle]
pub unsafe extern "C" fn inotes_retention_plan(
    revisions: *const InotesRetentionRevision,
    revision_count: usize,
    object_bytes: *const u64,
    object_count: usize,
    object_references: *const u32,
    reference_count: usize,
    candidates: *const InotesRetentionCandidate,
    candidate_count: usize,
    maximum_bytes: u64,
    retained: *mut u8,
    reachable: *mut u8,
) -> i32 {
    if validate_lengths(revision_count, object_count, reference_count, candidate_count).is_err()
        || !valid_buffer(revisions, revision_count)
        || !valid_buffer(object_bytes, object_count)
        || !valid_buffer(object_references, reference_count)
        || !valid_buffer(candidates, candidate_count)
        || !valid_buffer(retained, revision_count)
        || !valid_buffer(reachable, object_count)
    {
        return 1;
    }
    let planned = panic::catch_unwind(|| unsafe {
        plan(
            read_buffer(revisions, revision_count),
            read_buffer(object_bytes, object_count),
            read_buffer(object_references, reference_count),
            read_buffer(candidates, candidate_count),
            maximum_bytes,
        )
    });
    let plan = match planned {
        Ok(Ok(plan)) => plan,
        Ok(Err(InvalidRetentionInput)) => return 1,
        Err(_) => return 2,
    };
    if revision_count != 0 {
        unsafe { ptr::copy_nonoverlapping(plan.retained.as_ptr(), retained, revision_count) };
    }
    if object_count != 0 {
        unsafe { ptr::copy_nonoverlapping(plan.reachable.as_ptr(), reachable, object_count) };
    }
    0
}

#[cfg(test)]
mod tests {
    use super::*;

    fn revision(metadata_bytes: u64, first_object: u32, object_count: u32) -> InotesRetentionRevision {
        InotesRetentionRevision { metadata_bytes, first_object, object_count }
    }

    fn candidate(revision_index: u32, protected: bool) -> InotesRetentionCandidate {
        InotesRetentionCandidate { revision_index, is_protected: u8::from(protected) }
    }

    #[test]
    fn charges_shared_objects_once_and_accepts_later_points_that_fit() {
        let revisions = [
            revision(8, 0, 1),
            revision(8, 1, 2),
            revision(8, 3, 2),
            revision(8, 5, 2),
        ];
        let plan = plan(
            &revisions, &[60, 1, 500, 2], &[0, 0, 1, 0, 2, 0, 3],
            &[candidate(0, true), candidate(1, true), candidate(2, false), candidate(3, false)], 88,
        ).unwrap();
        assert_eq!(plan.retained, [1, 1, 0, 1]);
        assert_eq!(plan.reachable, [1, 1, 0, 1]);
    }

    #[test]
    fn reservations_are_idempotent_and_protected_points_can_exceed_the_budget() {
        let revisions = [revision(20, 0, 2), revision(1, 2, 1), revision(0, 3, 1)];
        let plan = plan(
            &revisions, &[100, 100], &[0, 0, 1, 0],
            &[candidate(0, true), candidate(0, false), candidate(1, false), candidate(2, false)], 0,
        ).unwrap();
        assert_eq!(plan.retained, [1, 0, 1]);
        assert_eq!(plan.reachable, [1, 0]);
        let exact = super::plan(&revisions, &[100, 100], &[0, 0, 1, 0], &[candidate(0, false)], 120).unwrap();
        assert_eq!(exact.retained, [1, 0, 0]);
    }

    #[test]
    fn rejects_invalid_ranges_indices_flags_and_counts() {
        let revisions = [revision(1, 0, 1)];
        assert!(plan(&revisions, &[1], &[1], &[candidate(0, true)], 100).is_err());
        assert!(plan(&revisions, &[1], &[0], &[candidate(1, true)], 100).is_err());
        assert!(plan(&[revision(1, 1, 1)], &[1], &[0], &[], 100).is_err());
        assert!(plan(&revisions, &[1], &[0, 0], &[], 100).is_err());
        let malformed = InotesRetentionCandidate { revision_index: 0, is_protected: 2 };
        assert!(plan(&revisions, &[1], &[0], &[malformed], 100).is_err());
        assert!(validate_lengths(MAX_REVISIONS + 1, 0, 0, 0).is_err());
    }

    #[test]
    fn aggregate_cost_does_not_wrap_or_admit_an_oversized_revision() {
        let revisions = [revision(1, 0, 2)];
        let plan = plan(&revisions, &[u64::MAX, u64::MAX], &[0, 1], &[candidate(0, false)], u64::MAX).unwrap();
        assert_eq!(plan.retained, [0]);
        assert_eq!(plan.reachable, [0, 0]);
    }

    #[test]
    fn ffi_accepts_empty_buffers_and_leaves_outputs_untouched_on_error() {
        let status = unsafe {
            inotes_retention_plan(ptr::null(), 0, ptr::null(), 0, ptr::null(), 0, ptr::null(), 0,
                                  0, ptr::null_mut(), ptr::null_mut())
        };
        assert_eq!(status, 0);
        let revision = revision(1, 0, 1);
        let mut retained = 19;
        let mut reachable = 23;
        let status = unsafe {
            inotes_retention_plan(&revision, 1, &3, 1, &4, 1, &candidate(0, true), 1,
                                  10, &mut retained, &mut reachable)
        };
        assert_eq!(status, 1);
        assert_eq!((retained, reachable), (19, 23));
    }
}
