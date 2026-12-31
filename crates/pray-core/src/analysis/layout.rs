mod regions;

use super::{corpus, Budget, Document};
use crate::{
    hashing::{sha256_prefixed, LOCAL_EMBED_PACKAGE},
    PrayError, PrayResult,
};
use regions::{Base, Layout};
use serde_json::{json, Value};
use std::{collections::BTreeMap, path::Path};

/// Compare installed byte ranges with a projection that omits managed marker lines.
pub fn layout(
    root: &Path,
    manifest: &Path,
    lock: &Path,
    budget: Option<usize>,
) -> PrayResult<Value> {
    layout_with_base(root, manifest, lock, budget, None)
}

/// Optionally compare bytes outside intact pairs with an explicit directory.
pub fn layout_with_base(
    root: &Path,
    manifest: &Path,
    lock: &Path,
    budget: Option<usize>,
    base: Option<&Path>,
) -> PrayResult<Value> {
    let data = corpus::load(root, manifest, lock, &mut Budget::default())?;
    let mut spans = BTreeMap::new();
    for span in &data.lock.managed_span {
        let path = corpus::normalize(&span.target)?;
        spans.entry(path).or_insert_with(Vec::new).push(span);
    }
    // Validate every current pair before consulting optional history.
    let mut layouts = Vec::new();
    for doc in &data.docs {
        let layout = if doc.compose {
            let records = spans.remove(&doc.path).unwrap_or_default();
            regions::scan(&doc.path, &doc.text, records)?
        } else {
            Layout::default()
        };
        layouts.push((doc, layout));
    }
    if let Some(path) = spans.keys().next() {
        return Err(PrayError::Verify(format!(
            "cannot inspect locked markers in {path}"
        )));
    }
    let mut base = base.map(|path| Base::open(path, &data.lock)).transpose()?;
    let mut documents = Vec::new();
    for (doc, layout) in layouts {
        let changes = match &mut base {
            Some(base) if !layout.pairs.is_empty() => {
                Some(base.changes(&doc.path, &doc.text, &layout.pairs)?)
            }
            _ => None,
        };
        documents.push(measure(doc, layout, budget, changes));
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
    layout: Layout<'_>,
    budget: Option<usize>,
    changes: Option<Vec<Value>>,
) -> Value {
    let mut fragments = Vec::new();
    let mut marker_bytes = 0;
    let directive = layout.directive;
    let directive_bytes = directive.map_or(0, |[a, b]| b - a);
    let text = &doc.text;
    for pair in layout.pairs {
        let span = pair.record;
        let [a, b, c, d] = pair.offsets;
        let reader_start = a - marker_bytes - directive_bytes;
        let reader_end = reader_start + (c - b);
        marker_bytes += (b - a) + (d - c);
        let locked = [span.open_line, span.close_line];
        let moved = pair.lines != locked;
        let action = if pair.edited {
            "reconcile_body"
        } else if moved {
            "review_position"
        } else {
            "keep"
        };
        let edit_at = if span.package == LOCAL_EMBED_PACKAGE {
            span.export.clone()
        } else {
            format!("{}::{}", span.package, span.export)
        };
        fragments.push(json!({
            "id":span.id, "package":span.package,"export":span.export,
            "span":[a,d],"body":[b,c],"reader_body":[reader_start,reader_end],
            "current_lines":pair.lines,"locked_lines":locked,
            "edited":pair.edited,"moved":moved,"action":action,"edit_at":edit_at,
            "fit":fit(b,c,budget),"reader_fit":fit(reader_start,reader_end,budget)
        }));
    }
    let reader_bytes = text.len() - marker_bytes - directive_bytes;
    json!({"path":doc.path,"hash":sha256_prefixed(text.as_bytes()),"bytes":text.len(),
        "marker_bytes":marker_bytes,"directive":directive,"directive_bytes":directive_bytes,"reader_bytes":reader_bytes,
        "fits":budget.map(|n| text.len()<=n),"reader_fits":budget.map(|n| reader_bytes<=n),
        "history":if changes.is_some() {"compared"} else {"unavailable"},
        "project_regions":changes,"fragments":fragments})
}
