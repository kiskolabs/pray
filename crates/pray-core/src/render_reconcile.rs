use crate::lockfile::Lockfile;
use crate::render::RenderedTarget;
use crate::render_file::{destination_kind, read_regular_bytes, symlink_error, DestinationKind};
use crate::{PrayError, PrayResult};
use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;

pub(crate) fn checked_content(
    existing: &str,
    rendered: &str,
    retired: &BTreeMap<String, String>,
    display: &str,
    lock: Option<&Lockfile>,
) -> PrayResult<String> {
    if existing == rendered || existing.is_empty() {
        return Ok(rendered.to_owned());
    }
    let Some(lock) = lock.filter(|lock| {
        lock.target
            .iter()
            .any(|target| target.outputs.iter().any(|output| output == display))
    }) else {
        return Err(PrayError::Render(format!(
            "Refusing to replace existing `{display}`. Move it aside and include your notes as a local compose input before retrying."
        )));
    };
    crate::render_conflict::check_spans(existing, rendered, display, lock)?;
    Ok(reconcile_rendered_content(existing, rendered, retired))
}

pub(crate) fn layout_rendered_content(
    path: &Path,
    display: &str,
    rendered: &str,
    retired: &BTreeMap<String, String>,
    lock: Option<&Lockfile>,
) -> PrayResult<String> {
    match destination_kind(path)? {
        DestinationKind::Missing => Ok(rendered.to_string()),
        DestinationKind::Regular => {
            let bytes = read_regular_bytes(path, display)?;
            let existing =
                String::from_utf8(bytes).map_err(|error| PrayError::Render(error.to_string()))?;
            checked_content(&existing, rendered, retired, display, lock)
        }
        DestinationKind::Symlink => Err(symlink_error(display)),
        DestinationKind::Other => Err(PrayError::Render(format!(
            "refusing to write `{display}`; destination is not a regular file"
        ))),
    }
}

pub(crate) fn reconcile_rendered_content(
    existing: &str,
    rendered: &str,
    retired: &BTreeMap<String, String>,
) -> String {
    crate::render_patch::patch_rendered_content_with_retired(existing, rendered, retired)
}

pub(crate) fn retired_span_checksums(
    previous_lockfile: Option<&Lockfile>,
    target: &RenderedTarget,
) -> BTreeMap<String, String> {
    let current_ids: BTreeSet<_> = target
        .managed_spans
        .iter()
        .map(|span| span.id.as_str())
        .collect();
    previous_lockfile
        .into_iter()
        .flat_map(|lockfile| &lockfile.managed_span)
        .filter(|span| {
            span.target == target.path.to_string_lossy() && !current_ids.contains(span.id.as_str())
        })
        .map(|span| (span.id.clone(), span.ideal_checksum.clone()))
        .collect()
}
