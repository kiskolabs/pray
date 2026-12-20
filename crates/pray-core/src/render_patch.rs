use crate::hashing::checksum_managed_span_content;
use std::collections::BTreeMap;

#[derive(Debug, Clone, PartialEq, Eq)]
enum Segment {
    Text(String),
    Managed {
        id: String,
        body: String,
        raw: String,
    },
}

/// Preserve unmarked text from `existing` while replacing managed spans from `fresh`.
///
/// Only an unchanged, retired span is safe to remove. A lock records no
/// checksum for text outside markers.
#[cfg(test)]
pub fn patch_rendered_content(existing: &str, fresh: &str) -> String {
    patch_rendered_content_with_retired(existing, fresh, &BTreeMap::new())
}

pub fn patch_rendered_content_with_retired(
    existing: &str,
    fresh: &str,
    retired: &BTreeMap<String, String>,
) -> String {
    let fresh_segments = split_segments(fresh);
    let fresh_managed: std::collections::BTreeSet<_> = fresh_segments
        .iter()
        .filter_map(|segment| match segment {
            Segment::Managed { id, .. } => Some(id.as_str()),
            Segment::Text(_) => None,
        })
        .collect();
    let original = split_segments(existing);
    let first = original
        .iter()
        .position(|segment| matches!(segment, Segment::Managed { .. }));
    let existing_segments: Vec<Segment> = original
        .into_iter()
        .filter(|segment| match segment {
            Segment::Managed { id, body, .. } if !fresh_managed.contains(id.as_str()) => retired
                .get(id)
                .is_none_or(|expected| checksum_managed_span_content(body) != *expected),
            _ => true,
        })
        .collect();
    let existing_ids: std::collections::BTreeSet<&str> = existing_segments
        .iter()
        .filter_map(|segment| match segment {
            Segment::Managed { id, .. } => Some(id.as_str()),
            Segment::Text(_) => None,
        })
        .collect();
    let mut shared = fresh_segments
        .iter()
        .enumerate()
        .filter_map(|(index, segment)| match segment {
            Segment::Managed { id, .. } if existing_ids.contains(id.as_str()) => Some(index),
            _ => None,
        })
        .peekable();
    if shared.peek().is_none() {
        let fresh = match fresh_segments.first() {
            Some(Segment::Text(header)) if first.is_some() && existing.starts_with(header) => {
                fresh.strip_prefix(header).unwrap_or(fresh)
            }
            _ => fresh,
        };
        return replace_layout(fresh, &existing_segments, first);
    }
    // Existing managed slots anchor local bytes. Fill them in declaration
    // order, including new blocks before the next shared block or footer.
    let last = fresh_segments
        .iter()
        .rposition(|s| matches!(s, Segment::Managed { .. }))
        .unwrap();
    let added = !fresh_managed.is_subset(&existing_ids);
    let mut cursor = 0;
    let mut output = String::new();
    for (index, segment) in existing_segments.iter().enumerate() {
        match segment {
            Segment::Text(text) => output.push_str(text),
            Segment::Managed { id, raw, .. } => {
                if !fresh_managed.contains(id.as_str()) {
                    output.push_str(raw);
                    continue;
                }
                let Some(slot) = shared.next() else {
                    return existing.to_owned();
                };
                let end = if shared.peek().is_none() { last } else { slot };
                if let Segment::Text(text) = &fresh_segments[cursor] {
                    let keep_gap = if cursor == 0 {
                        !added || existing.starts_with(text)
                    } else {
                        !matches!(&existing_segments[index - 1],
                            Segment::Managed { id, .. } if fresh_managed.contains(id.as_str()))
                    };
                    if keep_gap {
                        cursor += 1;
                    }
                }
                for part in &fresh_segments[cursor..=end] {
                    output.push_str(match part {
                        Segment::Text(text) => text,
                        Segment::Managed { raw, .. } => raw,
                    });
                }
                cursor = end + 1;
            }
        }
    }
    output
}

fn replace_layout(fresh: &str, segments: &[Segment], first: Option<usize>) -> String {
    let Some(index) = first else {
        return fresh.to_owned();
    };
    let mut output = String::new();
    for (position, segment) in segments.iter().enumerate() {
        if position == index {
            output.push_str(fresh);
        }
        match segment {
            Segment::Text(text) => output.push_str(text),
            Segment::Managed { raw, .. } => output.push_str(raw),
        }
    }
    if index == segments.len() {
        output.push_str(fresh);
    }
    output
}

fn split_segments(content: &str) -> Vec<Segment> {
    let lines: Vec<&str> = content.split_inclusive('\n').collect();
    let mut segments = Vec::new();
    let mut text = String::new();
    let mut index = 0usize;
    while index < lines.len() {
        if let Some(id) = marker_id(lines[index]) {
            if let Some(close) = find_closing_marker(&lines, index + 1, &id) {
                if !text.is_empty() {
                    segments.push(Segment::Text(std::mem::take(&mut text)));
                }
                segments.push(Segment::Managed {
                    id,
                    body: lines[index + 1..close].concat(),
                    raw: lines[index..=close].concat(),
                });
                index = close + 1;
                continue;
            }
        }
        text.push_str(lines[index]);
        index += 1;
    }
    if !text.is_empty() {
        segments.push(Segment::Text(text));
    }
    segments
}

fn find_closing_marker(lines: &[&str], start: usize, id: &str) -> Option<usize> {
    lines
        .iter()
        .enumerate()
        .skip(start)
        .find_map(|(index, line)| (marker_id(line).as_deref() == Some(id)).then_some(index))
}

fn marker_id(line: &str) -> Option<String> {
    let trimmed = line.trim();
    let remainder = trimmed.strip_prefix("<!-- pray:")?;
    let id = remainder.strip_suffix(" -->")?;
    if id == "0 ignore-comments" {
        return None;
    }
    Some(id.to_string())
}
