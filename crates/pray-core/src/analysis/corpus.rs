use super::{limit, metrics, Budget, Document, Settings, MAX_BYTES};
use crate::{
    lockfile::{parse_lockfile, Lockfile},
    manifest::parse_manifest,
    paths::validate_destination_path,
    render_file::{destination_kind, read_regular_bytes, DestinationKind},
    PrayError, PrayResult,
};
use serde_json::{json, Value};
use std::{collections::BTreeMap, fs, path::Path};

pub(super) fn read(root: &Path, path: &str, remaining: usize) -> PrayResult<Vec<u8>> {
    let file = crate::render_path_guard::destination(root, path)?;
    if !matches!(destination_kind(&file)?, DestinationKind::Regular) {
        return Err(PrayError::Integrity(format!(
            "expected a regular file: {path}"
        )));
    }
    if fs::metadata(&file)?.len() > remaining as u64 {
        return Err(limit());
    }
    let bytes = read_regular_bytes(&file, path)?;
    if bytes.len() > remaining {
        return Err(limit());
    }
    Ok(bytes)
}
pub(super) fn normalize(path: &str) -> PrayResult<String> {
    Ok(validate_destination_path(path)?.as_str().to_string())
}

pub(super) fn workspace(
    root: &Path,
    manifest: &Path,
    lock: &Path,
    s: &Settings,
    budget: &mut Budget,
    result: &mut Value,
) -> PrayResult<()> {
    let data = load(root, manifest, lock, budget)?;
    result["environment"] = json!(data.lock.environment);
    result["reports"] = json!([metrics::report(
        "applied",
        data.docs,
        data.skipped,
        s,
        budget
    )?]);
    Ok(())
}

pub(super) struct Workspace {
    pub lock: Lockfile,
    pub docs: Vec<Document>,
    pub skipped: Vec<String>,
}

pub(super) fn load(
    root: &Path,
    manifest: &Path,
    lock: &Path,
    budget: &mut Budget,
) -> PrayResult<Workspace> {
    if !lock.exists() {
        return Err(PrayError::Verify(
            "run pray install before analyzing a workspace".into(),
        ));
    }
    let control = |file: &Path| {
        let path = file
            .strip_prefix(root)
            .ok()
            .and_then(Path::to_str)
            .ok_or_else(|| {
                PrayError::Usage("analysis requires project files under --path".into())
            })?;
        String::from_utf8(read(root, path, MAX_BYTES)?)
            .map_err(|_| PrayError::Integrity(format!("invalid UTF-8 in {path}")))
    };
    let lock = parse_lockfile(&control(lock)?)?;
    let manifest = parse_manifest(&control(manifest)?)?;
    let outputs = manifest
        .targets
        .iter()
        .flat_map(|t| &t.outputs)
        .map(|p| normalize(p))
        .collect::<PrayResult<std::collections::BTreeSet<_>>>()?;
    let trees = manifest
        .targets
        .iter()
        .flat_map(|t| t.skills.iter().map(move |p| normalize(p).map(|p| (t, p))))
        .collect::<PrayResult<Vec<_>>>()?;
    let mut paths = BTreeMap::new();
    let stale = || {
        PrayError::Verify("locked destination outside Prayfile selection; run pray install".into())
    };
    for name in lock.target.iter().flat_map(|t| &t.outputs) {
        let path = normalize(name)?;
        if !outputs.contains(&path) {
            return Err(stale());
        }
        paths.insert(path, true);
    }
    for file in &lock.provisioned {
        let path = normalize(&file.path)?;
        let declared = manifest
            .packages
            .iter()
            .find(|p| p.name == file.package)
            .ok_or_else(stale)?;
        let exact = declared.file.as_deref().map(normalize).transpose()?;
        if exact.as_ref() != Some(&path)
            && !trees.iter().any(|(target, p)| {
                crate::destination::package_bound_to_tree(declared, target)
                    && path
                        .strip_prefix(p)
                        .is_some_and(|tail| tail.starts_with('/'))
            })
        {
            return Err(stale());
        }
        paths.entry(path).or_insert(false);
    }
    let mut docs = vec![];
    let mut skipped = vec![];
    for (path, compose) in paths {
        let bytes = read(root, &path, MAX_BYTES - budget.bytes)?;
        budget.accept(bytes.len())?;
        match String::from_utf8(bytes) {
            Ok(text) => docs.push(Document {
                path,
                export: None,
                compose,
                text,
            }),
            Err(_) => skipped.push(path),
        }
    }
    Ok(Workspace {
        lock,
        docs,
        skipped,
    })
}
