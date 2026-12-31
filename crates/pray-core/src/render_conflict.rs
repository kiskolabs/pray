use crate::lockfile::Lockfile;
use crate::{PrayError, PrayResult};

pub(crate) fn check_spans(
    existing: &str,
    rendered: &str,
    display: &str,
    lock: &Lockfile,
) -> PrayResult<()> {
    let scan = |text: &str| {
        crate::verify::marker_positions(&text.lines().collect::<Vec<_>>())
            .ok_or_else(|| PrayError::Render(crate::verify::marker_error(display).message))
    };
    let markers = scan(existing)?;
    let mut spans = lock
        .managed_span
        .iter()
        .filter(|span| span.target == display)
        .peekable();
    if spans.peek().is_some() && !spans.clone().any(|span| markers.contains_key(&span.id)) {
        return Err(PrayError::Render(format!(
            "Refusing to replace `{display}`: no locked marker pairs remain. Save a copy outside the project and reconcile local edits before restoring the markers."
        )));
    }
    let mut fresh = scan(rendered)?;
    for span in spans {
        let (Some((_, _, checksum)), Some((_, _, ideal))) =
            (markers.get(&span.id), fresh.remove(&span.id))
        else {
            continue;
        };
        if checksum != &span.ideal_checksum && checksum != &ideal {
            return Err(PrayError::Render(format!(
                "conflict: managed span `{}` in `{}` differs from lock and from fresh render (`{}::{}`).\n\
                 The output is stale. Restore the managed block or move the file aside to preserve your changes, then run `pray plan`.",
                span.id, display, span.package, span.export
            )));
        }
    }
    for (id, (_, _, ideal)) in fresh {
        if markers
            .get(&id)
            .is_some_and(|(_, _, current)| current != &ideal)
        {
            return Err(PrayError::Render(format!(
                "Refusing to overwrite untracked block `{id}` in `{display}`. Move the block aside to preserve your changes."
            )));
        }
    }
    Ok(())
}
