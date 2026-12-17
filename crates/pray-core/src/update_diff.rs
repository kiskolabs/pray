use crate::package_upstream::escape_display_controls as escape;
use crate::update_preview::PathAction;
use std::fmt::Write;

const LIMIT: usize = 64 * 1024;
type Change<'a> = (&'a PathAction, Option<&'a [u8]>, Option<&'a [u8]>);

pub(crate) fn format_diffs<'a>(changes: impl Iterator<Item = Change<'a>>) -> String {
    let mut output = String::new();
    let mut offsets = Vec::new();
    let mut omitted = 0;
    for change in changes {
        if offsets.len() < 20 {
            if let Some(diff) = file_diff(change, LIMIT - output.len()) {
                if output.len() + diff.len() <= LIMIT {
                    offsets.push(output.len());
                    output.push_str(&diff);
                    continue;
                }
            }
        }
        omitted += 1;
    }
    while omitted > 0 {
        let note = format!("{omitted} file diffs omitted\n");
        if output.len() + note.len() <= LIMIT {
            output.push_str(&note);
            break;
        }
        output.truncate(offsets.pop().unwrap());
        omitted += 1;
    }
    output
}

fn file_diff<'a>((entry, before, after): Change<'a>, budget: usize) -> Option<String> {
    let path = escape(&entry.path);
    let text = |input: Option<&'a [u8]>| {
        std::str::from_utf8(input.unwrap_or_default())
            .ok()
            .filter(|s| !s.contains('\0'))
    };
    let (Some(old), Some(new)) = (text(before), text(after)) else {
        return Some(format!("Binary file {path}: {}\n", entry.action));
    };
    let label = |side: &str, present: bool| {
        if present {
            format!("{side}/{path}")
        } else {
            "/dev/null".into()
        }
    };
    let mut out = format!(
        "--- {}\n+++ {}\n",
        label("a", before.is_some()),
        label("b", after.is_some())
    );
    let mut left = old.split_inclusive('\n').peekable();
    let mut right = new.split_inclusive('\n').peekable();
    let mut start = 0;
    while left.peek().is_some() && left.peek() == right.peek() {
        left.next();
        right.next();
        start += 1;
    }
    let mut left = left.rev().peekable();
    let mut right = right.rev().peekable();
    while left.peek().is_some() && left.peek() == right.peek() {
        left.next();
        right.next();
    }
    let removed = left
        .rev()
        .take(LIMIT + 1)
        .map(str::as_bytes)
        .collect::<Vec<_>>();
    let added = right
        .rev()
        .take(LIMIT + 1)
        .map(str::as_bytes)
        .collect::<Vec<_>>();
    if removed.len() > LIMIT || added.len() > LIMIT {
        return None;
    }
    use crate::package_upstream::diff::{edits, Edit};
    let changes = edits(&removed, &added)
        .filter(|edits| !edits.is_empty())
        .unwrap_or_else(|| {
            vec![Edit {
                base: 0..removed.len(),
                side: 0..added.len(),
            }]
        });
    let range = |r: &std::ops::Range<usize>| {
        format!(
            "{},{}",
            start + r.start + usize::from(!r.is_empty()),
            r.len()
        )
    };
    for edit in changes {
        writeln!(out, "@@ -{} +{} @@", range(&edit.base), range(&edit.side)).ok()?;
        for (sign, lines) in [('-', &removed[edit.base]), ('+', &added[edit.side])] {
            for bytes in lines {
                if bytes.len() + out.len() > budget {
                    return None;
                }
                let line = std::str::from_utf8(bytes).ok()?;
                writeln!(
                    out,
                    "{sign}{}",
                    escape(line.strip_suffix('\n').unwrap_or(line))
                )
                .ok()?;
                if !line.ends_with('\n') {
                    out.push_str("\\ No newline at end of file\n");
                }
            }
        }
    }
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    fn entry(path: &str) -> PathAction {
        PathAction {
            path: path.into(),
            action: "replaced".into(),
            base: None,
            before: None,
            after: None,
            upstream: None,
        }
    }

    #[test]
    fn additions_removals_binary_and_terminal_controls() {
        let item = entry("a\u{1b}");
        let changes: [Change; 3] = [
            (&item, None, Some(b"new\r\nlast")),
            (&item, Some(b"old\n"), None),
            (&item, None, Some(b"\0")),
        ];
        let output = format_diffs(changes.into_iter());
        assert!(output.contains("--- /dev/null\n+++ b/a\\u001b\n@@ -0,0 +1,2 @@\n+new\\u000d\n+last\n\\ No newline at end of file\n"));
        assert!(output.contains("+++ /dev/null\n@@ -1,1 +0,0 @@\n-old\n"));
        assert!(output.contains("Binary file a\\u001b: replaced"));
    }

    #[test]
    fn omits_whole_files_and_keeps_count_inside_budget() {
        let item = entry("a");
        let empty = file_diff((&item, None, Some(b"z\n")), LIMIT).unwrap().len();
        let data = vec![b'x'; LIMIT - empty - 1];
        let mut bytes = data;
        bytes.push(b'\n');
        let output = format_diffs(std::iter::repeat_n(
            (&item, None, Some(bytes.as_slice())),
            2,
        ));
        assert!(output.len() <= LIMIT, "{} bytes", output.len());
        let output = format_diffs(std::iter::repeat_n(
            (&item, None, Some(b"z\n".as_slice())),
            22,
        ));
        assert_eq!(output.matches("--- /dev/null").count(), 20);
        assert!(output.ends_with("2 file diffs omitted\n"));
    }
    #[test]
    fn unchanged_lines_between_edits_do_not_consume_the_display_budget() {
        let entry = entry("a");
        let middle = "x".repeat(LIMIT);
        let old = format!("one\n{middle}\ntwo\n");
        let new = format!("a\n{middle}\nb\n");
        let output = format_diffs(std::iter::once((
            &entry,
            Some(old.as_bytes()),
            Some(new.as_bytes()),
        )));
        assert!(output.contains("-one\n+a\n") && output.contains("-two\n+b\n"));
    }
}
