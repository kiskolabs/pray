use super::{corpus::read, limit, metrics, Budget, Document, Settings, MAX_BYTES, MAX_FILES};
use crate::{
    input_render,
    manifest::Manifest,
    package_spec::{parse_package_spec, PackageExport, PackageSpec},
    substitute::expand,
    PrayError, PrayResult,
};
use serde_json::{json, Value};
use std::{collections::BTreeMap, path::Path};

fn includes(export: &PackageExport, path: &str) -> bool {
    if !matches!(export.kind.as_str(), "skill" | "folder") {
        return export.path == path;
    }
    let Some(relative) = path
        .strip_prefix(export.path.trim_end_matches('/'))
        .and_then(|s| s.strip_prefix('/'))
    else {
        return false;
    };
    (export.only.is_empty() || export.only.iter().any(|p| p == relative))
        && !export.except.iter().any(|p| p == relative)
}

fn filled(
    text: &str,
    m: &Manifest,
    spec: &PackageSpec,
    export: &str,
    path: &str,
    remaining: usize,
) -> PrayResult<String> {
    let mut values = BTreeMap::new();
    let mut bytes = 0;
    expand(text, |key| {
        if !values.contains_key(key) {
            let value = input_render::substitute(
                &format!("((pray:{key}))"),
                m,
                Some(spec),
                export,
                Path::new(path),
            )?;
            values.insert(key.to_string(), value);
        }
        let value = &values[key];
        bytes += value.len();
        if bytes > remaining {
            return Err(limit());
        }
        Ok(value.clone())
    })
}

pub(super) fn analyze(
    root: &Path,
    path: &str,
    s: &Settings,
    budget: &mut Budget,
    result: &mut Value,
) -> PrayResult<()> {
    let raw = read(root, path, MAX_BYTES)?;
    let spec = parse_package_spec(
        std::str::from_utf8(&raw)
            .map_err(|_| PrayError::Integrity("invalid prayspec encoding".into()))?,
    )?;
    spec.validate_relative_paths()?;
    if spec.files.len() > MAX_FILES || spec.exports.len() > MAX_FILES {
        return Err(limit());
    }
    let base = root
        .join(super::corpus::normalize(path)?)
        .parent()
        .unwrap()
        .to_path_buf();
    let mut remaining = MAX_BYTES;
    let mut files = BTreeMap::new();
    for file in &spec.files {
        let bytes = read(&base, file, remaining)?;
        remaining -= bytes.len();
        files.insert(file.clone(), bytes);
    }
    input_render::scan(&spec, &files)?;
    let mut reports = vec![];
    for index in 0..s.cases.len().max(1) {
        let case = s.cases.get(index);
        let mut m = Manifest::default();
        if let Some(c) = case {
            if c.exports.iter().any(|e| !spec.exports.contains_key(e))
                || spec
                    .inputs
                    .as_ref()
                    .is_some_and(|inputs| c.binds.keys().any(|k| !inputs.contains_key(k)))
            {
                return Err(PrayError::Usage(format!(
                    "unknown export or input in case {}",
                    c.name
                )));
            }
            m.symbols = c.binds.clone();
        }
        let mut docs = vec![];
        let mut skipped = vec![];
        for (export, entry) in &spec.exports {
            if case.is_some_and(|c| !c.exports.is_empty() && !c.exports.contains(export)) {
                continue;
            }
            let mut found = false;
            for (file, bytes) in &files {
                if !includes(entry, file) {
                    continue;
                }
                found = true;
                let Ok(source) = std::str::from_utf8(bytes) else {
                    budget.accept(bytes.len())?;
                    skipped.push(file.clone());
                    continue;
                };
                let text = if case.is_some() {
                    filled(source, &m, &spec, export, file, MAX_BYTES - budget.bytes)?
                } else {
                    source.to_string()
                };
                budget.accept(text.len())?;
                docs.push(Document {
                    path: file.clone(),
                    export: Some(export.clone()),
                    compose: false,
                    text,
                });
            }
            if !found && !matches!(entry.kind.as_str(), "skill" | "folder") {
                return Err(PrayError::Integrity(format!("missing export {export}")));
            }
        }
        reports.push(metrics::report(
            case.map_or("source", |c| c.name.as_str()),
            docs,
            skipped,
            s,
            budget,
        )?);
    }
    result["package"] = json!(spec.name);
    result["reports"] = Value::Array(reports);
    Ok(())
}
