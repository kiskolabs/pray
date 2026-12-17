use crate::hashing::sha256_hex;
use crate::package_upstream::MergedContent;
use crate::source_path::{read_declared_file, DeclaredRead};
use crate::update_preview::PathAction;
use crate::{PrayError, PrayResult};
use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};
use std::sync::Arc;

pub(super) type Files = BTreeMap<String, Vec<u8>>;

#[derive(Debug, Clone)]
pub(crate) struct ForkChanges {
    pub(super) actions: Vec<PathAction>,
    pub(super) edits: BTreeMap<String, ForkEdit>,
    pub(super) spec_path: PathBuf,
    pub(super) previous_spec: String,
    pub(super) next_spec: String,
    pub(super) line_merged: Vec<String>,
}

#[derive(Debug, Clone)]
pub(super) struct ForkEdit {
    pub before: Option<Vec<u8>>,
    pub after: Option<Arc<[u8]>>,
}

impl ForkChanges {
    pub(crate) fn file(&self, path: &str) -> Option<Arc<[u8]>> {
        self.edits.get(path)?.after.clone()
    }

    pub(super) fn new(
        spec_file: (&Path, &str),
        next_spec: String,
        base: &Files,
        upstream: &Files,
        mut local: Files,
        merged: &MergedContent,
    ) -> Self {
        let paths: BTreeSet<_> = base
            .keys()
            .chain(upstream.keys())
            .chain(local.keys())
            .cloned()
            .collect();
        let mut edits = BTreeMap::new();
        let mut actions = Vec::with_capacity(paths.len());
        let hash = |bytes: &Vec<u8>| sha256_hex(bytes);
        for path in paths {
            let before = local.remove(&path);
            let after = merged.files.get(&path);
            let action = if before.as_ref() == after {
                "kept"
            } else if after.is_none() {
                "deleted"
            } else if merged.line_merged.binary_search(&path).is_ok() {
                "line-merged"
            } else {
                "replaced"
            };
            actions.push(PathAction {
                path: path.clone(),
                action: action.into(),
                base: base.get(&path).map(hash),
                upstream: upstream.get(&path).map(hash),
                before: before.as_ref().map(hash),
                after: after.map(hash),
            });
            if action != "kept" {
                edits.insert(
                    path,
                    ForkEdit {
                        before,
                        after: after.map(|bytes| Arc::from(bytes.as_slice())),
                    },
                );
            }
        }
        Self {
            actions,
            edits,
            spec_path: spec_file.0.to_owned(),
            previous_spec: spec_file.1.to_owned(),
            next_spec,
            line_merged: merged.line_merged.clone(),
        }
    }

    pub(super) fn keep_local(&mut self, files: &Files) {
        self.actions.extend(files.iter().map(|(path, bytes)| {
            let digest = sha256_hex(bytes);
            PathAction {
                path: path.clone(),
                action: "kept".into(),
                base: None,
                upstream: None,
                before: Some(digest.clone()),
                after: Some(digest),
            }
        }));
    }

    pub(super) fn verify(&self, root: &Path, applied: bool) -> PrayResult<()> {
        for entry in &self.actions {
            let current = match read_declared_file(root, &entry.path, "fork file")? {
                DeclaredRead::Missing => None,
                DeclaredRead::Bytes(bytes) => Some(sha256_hex(&bytes)),
            };
            let expected = if applied { &entry.after } else { &entry.before };
            if &current != expected {
                return Err(PrayError::Integrity(
                    "fork changed during update. Run the preview again.".into(),
                ));
            }
        }
        Ok(())
    }
}
