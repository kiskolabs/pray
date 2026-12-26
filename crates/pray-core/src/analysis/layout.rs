use super::{corpus, limit, Budget, Document};
use crate::{hashing::sha256_prefixed, lockfile::ManagedSpanRecord, verify, PrayError, PrayResult};
use serde_json::{json, Value};
use std::{collections::BTreeMap, path::Path};

/// Compare installed byte ranges with a projection that omits managed marker lines.
pub fn layout(
    root: &Path,
    manifest: &Path,
    lock: &Path,
    budget: Option<usize>,
) -> PrayResult<Value> {
    let data = corpus::load(root, manifest, lock, &mut Budget::default())?;
    let mut spans = BTreeMap::new();
    for span in &data.lock.managed_span {
        let path = corpus::normalize(&span.target)?;
        spans.entry(path).or_insert_with(Vec::new).push(span);
    }
    let mut documents = Vec::new();
    for doc in data.docs {
        let records = spans.remove(&doc.path).unwrap_or_default();
        documents.push(measure(&doc, records, budget)?);
    }
    Ok(json!({"schema":"pray.layout/1", "budget_bytes":budget,
        "documents":documents,"skipped":data.skipped}))
}

fn fit(start: usize, end: usize, budget: Option<usize>) -> Option<&'static str> {
    budget.map(|n| {
        if end <= n {
            "complete"
        } else if start >= n {
            "outside"
        } else {
            "partial"
        }
    })
}

fn measure(
    doc: &Document,
    records: Vec<&ManagedSpanRecord>,
    budget: Option<usize>,
) -> PrayResult<Value> {
    let mut fragments = Vec::new();
    let mut marker_bytes = 0;
    let mut directive = None;
    let mut directive_bytes = 0;
    let text = &doc.text;
    if doc.compose {
        // Bound line indexes independently of file size on newline-heavy input.
        if text.lines().count() > 250_000 {
            return Err(limit());
        }
        let lines: Vec<_> = text.lines().collect();
        let mut positions = verify::marker_positions(&lines)
            .ok_or_else(|| PrayError::Verify(verify::marker_error(&doc.path).message))?;
        let mut offsets = vec![0];
        for line in text.split_inclusive('\n') {
            offsets.push(offsets.last().unwrap() + line.len());
        }
        let mismatch = || {
            PrayError::Verify(format!(
                "markers in {} do not match the lock; run pray verify",
                doc.path
            ))
        };
        let mut ordered = Vec::new();
        for span in records {
            let (open, close, checksum) = positions.remove(&span.id).ok_or_else(mismatch)?;
            ordered.push((open, close, checksum, span));
        }
        if !positions.is_empty() {
            return Err(mismatch());
        }
        ordered.sort_unstable_by_key(|row| row.0);
        let preamble = ordered.first().map_or(lines.len(), |row| row.0 - 1);
        if let Some(i) = lines[..preamble]
            .iter()
            .position(|line| line.trim() == "<!-- pray:0 ignore-comments -->")
        {
            directive = Some([offsets[i], offsets[i + 1]]);
        }
        directive_bytes = directive.map_or(0, |[a, b]| b - a);
        for (open, close, checksum, span) in ordered {
            let (a, b, c, d) = (
                offsets[open - 1],
                offsets[open],
                offsets[close - 1],
                offsets[close],
            );
            let reader_start = a - marker_bytes - directive_bytes;
            let reader_end = reader_start + (c - b);
            marker_bytes += (b - a) + (d - c);
            fragments.push(json!({
                "id":span.id, "package":span.package,"export":span.export,
                "span":[a,d],"body":[b,c],"reader_body":[reader_start,reader_end],
                "edited":checksum != span.ideal_checksum,
                "moved":open != span.open_line || close != span.close_line,
                "fit":fit(b,c,budget),"reader_fit":fit(reader_start,reader_end,budget)
            }));
        }
    }
    let reader_bytes = text.len() - marker_bytes - directive_bytes;
    Ok(
        json!({"path":doc.path,"hash":sha256_prefixed(text.as_bytes()),"bytes":text.len(),
        "marker_bytes":marker_bytes,"directive":directive,"directive_bytes":directive_bytes,"reader_bytes":reader_bytes,
        "fits":budget.map(|n| text.len()<=n),"reader_fits":budget.map(|n| reader_bytes<=n),
        "fragments":fragments}),
    )
}
