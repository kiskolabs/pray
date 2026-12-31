use super::{corpus, Budget, PrayError, PrayResult};
use crate::{
    analysis::{limit, MAX_BYTES},
    lockfile::{parse_lockfile, Lockfile, ManagedSpanRecord},
    verify,
};
use serde_json::{json, Value};
use std::path::Path;

pub(super) struct Pair<'a> {
    pub record: &'a ManagedSpanRecord,
    pub lines: [usize; 2],
    pub offsets: [usize; 4],
    pub edited: bool,
}

#[derive(Default)]
pub(super) struct Layout<'a> {
    pub pairs: Vec<Pair<'a>>,
    pub directive: Option<[usize; 2]>,
}

pub(super) fn scan<'a>(
    path: &str,
    text: &str,
    records: impl IntoIterator<Item = &'a ManagedSpanRecord>,
) -> PrayResult<Layout<'a>> {
    if text.lines().count() > 250_000 {
        return Err(limit());
    }
    let lines: Vec<_> = text.lines().collect();
    let mut positions = verify::marker_positions(&lines)
        .ok_or_else(|| PrayError::Verify(verify::marker_error(path).message))?;
    let mut offsets = vec![0];
    for line in text.split_inclusive('\n') {
        offsets.push(offsets.last().unwrap() + line.len());
    }
    let mismatch = || {
        PrayError::Verify(format!(
            "markers in {path} do not match the lock; run pray verify --strict"
        ))
    };
    let mut pairs = Vec::new();
    for record in records {
        let (open, close, checksum) = positions.remove(&record.id).ok_or_else(mismatch)?;
        pairs.push(Pair {
            record,
            lines: [open, close],
            offsets: [
                offsets[open - 1],
                offsets[open],
                offsets[close - 1],
                offsets[close],
            ],
            edited: checksum != record.ideal_checksum,
        });
    }
    if !positions.is_empty() {
        return Err(mismatch());
    }
    pairs.sort_unstable_by_key(|pair| pair.lines[0]);
    let preamble = pairs.first().map_or(lines.len(), |pair| pair.lines[0] - 1);
    let directive = lines[..preamble]
        .iter()
        .position(|line| line.trim() == "<!-- pray:0 ignore-comments -->")
        .map(|i| [offsets[i], offsets[i + 1]]);
    Ok(Layout { pairs, directive })
}

pub(super) struct Base<'a> {
    root: &'a Path,
    budget: Budget,
}

impl<'a> Base<'a> {
    pub fn open(root: &'a Path, lock: &Lockfile) -> PrayResult<Self> {
        let meta = std::fs::symlink_metadata(root)?;
        if !meta.is_dir() || crate::render_path_guard::redirected(&meta) {
            return Err(PrayError::Usage(
                "--base requires a regular directory".into(),
            ));
        }
        let bytes = corpus::read(root, "Prayfile.lock", MAX_BYTES)?;
        let compatible = std::str::from_utf8(&bytes)
            .ok()
            .and_then(|s| parse_lockfile(s).ok())
            .is_some_and(|other| lock.equivalent_to(&other));
        if !compatible {
            return Err(PrayError::Verify(
                "expected a matching Prayfile.lock under --base".into(),
            ));
        }
        Ok(Self {
            root,
            budget: Budget::default(),
        })
    }

    pub fn changes(
        &mut self,
        path: &str,
        text: &str,
        pairs: &[Pair<'_>],
    ) -> PrayResult<Vec<Value>> {
        let bytes = corpus::read(self.root, path, MAX_BYTES - self.budget.bytes)?;
        self.budget.accept(bytes.len())?;
        let old = std::str::from_utf8(&bytes)
            .map_err(|_| PrayError::Integrity(format!("invalid UTF-8 in base {path}")))?;
        let prior = scan(path, old, pairs.iter().map(|p| p.record)).map_err(|err| match err {
            PrayError::Verify(_) => {
                PrayError::Verify(format!("missing or invalid marker pairs in base {path}"))
            }
            other => other,
        })?;
        let mut changed = Vec::new();
        let (mut a, mut b) = (0, 0);
        let mut after = None;
        // Match gaps by both neighbors, including the two file edges.
        for i in 0..=pairs.len() {
            let left = prior.pairs.get(i);
            let right = pairs.get(i);
            let before = right.map(|p| &p.record.id);
            if left.map(|p| &p.record.id) != before {
                return Err(PrayError::Verify(format!(
                    "marker order differs from base in {path}"
                )));
            }
            let end_a = left.map_or(old.len(), |p| p.offsets[0]);
            let end_b = right.map_or(text.len(), |p| p.offsets[0]);
            if old[a..end_a] != text[b..end_b] {
                changed.push(json!({"after":after, "before":before,
                    "base":[a,end_a], "current":[b,end_b]}));
            }
            if let (Some(l), Some(r)) = (left, right) {
                a = l.offsets[3];
                b = r.offsets[3];
                after = before;
            }
        }
        Ok(changed)
    }
}
