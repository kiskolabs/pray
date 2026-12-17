#[path = "package_upstream_diff.rs"]
pub(crate) mod diff;

use super::report::quote_excerpt;
use diff::Edit;
use std::ops::Range;

pub(super) fn merge_text(
    base: &[u8],
    upstream: &[u8],
    local: &[u8],
    report_conflict: bool,
) -> Result<Vec<u8>, String> {
    let (base, upstream, local) = (Text::new(base)?, Text::new(upstream)?, Text::new(local)?);
    let edits = |side: &[&[u8]]| {
        diff::edits(&base.lines, side)
            .ok_or_else(|| "text merge exceeded its edit budget".to_string())
    };
    let upstream_edits = edits(&upstream.lines)?;
    let local_edits = edits(&local.lines)?;
    let mut upstream_edits = upstream_edits.iter().peekable();
    let mut local_edits = local_edits.iter().peekable();
    let mut merged = Vec::new();
    let mut cursor = 0;
    while let (Some(&upstream_edit), Some(&local_edit)) =
        (upstream_edits.peek(), local_edits.peek())
    {
        if upstream_edit.base == local_edit.base
            && upstream.lines[upstream_edit.side.clone()] == local.lines[local_edit.side.clone()]
        {
            append(&mut merged, &base, &upstream, upstream_edit, &mut cursor);
            upstream_edits.next();
            local_edits.next();
        } else if overlaps(&upstream_edit.base, &local_edit.base) {
            if !report_conflict {
                return Err(String::new());
            }
            let base_range = union(&upstream_edit.base, &local_edit.base);
            return Err(format!(
                "base lines {}, upstream lines {}, local lines {}; base: {}, upstream: {}, local: {}",
                describe(&base_range),
                describe(&upstream_edit.side),
                describe(&local_edit.side),
                quote_excerpt(base.span(base_range)),
                quote_excerpt(upstream.span(upstream_edit.side.clone())),
                quote_excerpt(local.span(local_edit.side.clone())),
            ));
        } else if order(&upstream_edit.base) < order(&local_edit.base) {
            append(&mut merged, &base, &upstream, upstream_edit, &mut cursor);
            upstream_edits.next();
        } else {
            append(&mut merged, &base, &local, local_edit, &mut cursor);
            local_edits.next();
        }
    }
    for (side, remaining) in [(&upstream, upstream_edits), (&local, local_edits)] {
        for edit in remaining {
            append(&mut merged, &base, side, edit, &mut cursor);
        }
    }
    merged.extend_from_slice(base.span(cursor..base.lines.len()));
    Ok(merged)
}

struct Text<'a> {
    bytes: &'a [u8],
    lines: Vec<&'a [u8]>,
}

impl<'a> Text<'a> {
    fn new(bytes: &'a [u8]) -> Result<Self, String> {
        std::str::from_utf8(bytes).map_err(|_| String::new())?;
        if bytes.contains(&0) {
            return Err(String::new());
        }
        Ok(Self {
            bytes,
            lines: bytes.split_inclusive(|&byte| byte == b'\n').collect(),
        })
    }

    fn span(&self, range: Range<usize>) -> &[u8] {
        &self.bytes[self.line_start(range.start)..self.line_start(range.end)]
    }

    fn line_start(&self, index: usize) -> usize {
        if index == self.lines.len() {
            return self.bytes.len();
        }
        // Every line borrows from the same buffer, so its address gives its byte offset.
        self.lines[index].as_ptr().addr() - self.bytes.as_ptr().addr()
    }
}

fn append(output: &mut Vec<u8>, base: &Text, side: &Text, edit: &Edit, cursor: &mut usize) {
    output.extend_from_slice(base.span(*cursor..edit.base.start));
    output.extend_from_slice(side.span(edit.side.clone()));
    *cursor = edit.base.end;
}

fn overlaps(first: &Range<usize>, second: &Range<usize>) -> bool {
    (first.is_empty() && first == second) || (first.start < second.end && second.start < first.end)
}

fn order(range: &Range<usize>) -> (usize, usize) {
    (range.start, range.end)
}

fn union(first: &Range<usize>, second: &Range<usize>) -> Range<usize> {
    first.start.min(second.start)..first.end.max(second.end)
}

fn describe(range: &Range<usize>) -> String {
    let first = range.start + 1;
    match range.len() {
        0 => format!("before {first}"),
        1 => first.to_string(),
        _ => format!("{first}-{}", range.end),
    }
}
