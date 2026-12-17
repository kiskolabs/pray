use super::ContentConflict;
use std::fmt::Write as _;

pub(super) const MAX_REPORT_ENTRIES: usize = 20;
const MAX_REPORT_BYTES: usize = 8 * 1024;
const MAX_EXCERPT_BYTES: usize = 160;

pub(super) fn quote_excerpt(bytes: &[u8]) -> String {
    let end =
        bytes
            .get(..MAX_EXCERPT_BYTES)
            .map_or(bytes.len(), |prefix| match std::str::from_utf8(prefix) {
                Ok(_) => prefix.len(),
                Err(error) => error.valid_up_to(),
            });
    let text = std::str::from_utf8(&bytes[..end]).expect("validated merge text");
    let mut quoted = serde_json::to_string(text).expect("string serializes");
    quoted = escape_display_controls(&quoted);
    if end < bytes.len() {
        quoted.push_str("...");
    }
    quoted
}

pub(crate) fn escape_display_controls(text: &str) -> String {
    let mut escaped = String::new();
    for character in text.chars() {
        if character.is_control()
            || matches!(character, '\u{2028}'..='\u{202e}' | '\u{2066}'..='\u{2069}')
        {
            write!(escaped, "\\u{:04x}", u32::from(character)).expect("write to string");
        } else {
            escaped.push(character);
        }
    }
    escaped
}

pub(crate) fn describe_conflicts(conflicts: &[ContentConflict]) -> String {
    format_entries(conflicts.iter().map(ContentConflict::describe), "conflicts")
}

pub fn format_fork_paths(paths: &[String], kind: &str) -> String {
    format_entries(paths.iter().map(|path| escape_display_controls(path)), kind)
}

pub(super) fn format_entries(entries: impl ExactSizeIterator<Item = String>, kind: &str) -> String {
    let count = entries.len();
    let mut shown = 0;
    let mut output = String::new();
    for entry in entries.take(MAX_REPORT_ENTRIES) {
        let separator = if shown == 0 { "" } else { ", " };
        if output.len() + separator.len() + entry.len() > MAX_REPORT_BYTES {
            break;
        }
        output.push_str(separator);
        output.push_str(&entry);
        shown += 1;
    }
    if shown < count {
        if shown > 0 {
            output.push_str(", ");
        }
        write!(output, "{} additional {kind} omitted", count - shown).expect("write to string");
    }
    output
}
