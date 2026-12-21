use crate::{
    manifest::Manifest, package_spec::PackageSpec, resolve::ResolvedProject, substitute::expand,
    PrayError, PrayResult,
};
use serde_json::Value;
use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;

pub(crate) fn scan(spec: &PackageSpec, files: &BTreeMap<String, Vec<u8>>) -> PrayResult<()> {
    if spec.types.is_none() && spec.inputs.is_none() {
        return Ok(());
    }
    for (name, export) in &spec.exports {
        let mut found = BTreeSet::new();
        let mut check = |bytes: &[u8]| -> PrayResult<()> {
            if let Ok(text) = std::str::from_utf8(bytes) {
                expand(text, |key| {
                    found.insert(key.to_owned());
                    Ok(String::new())
                })
                .map_err(|e| PrayError::Render(format!("{} export {name}: {e}", spec.name)))?;
            }
            Ok(())
        };
        if matches!(export.kind.as_str(), "skill" | "folder") {
            let prefix = format!("{}/", export.path.trim_end_matches('/'));
            for (file, bytes) in files
                .range(prefix.clone()..)
                .take_while(|(path, _)| path.starts_with(&prefix))
            {
                let rel = &file[prefix.len()..];
                if (export.only.is_empty() || export.only.iter().any(|s| s == rel))
                    && !export.except.iter().any(|s| s == rel)
                {
                    check(bytes)?;
                }
            }
        } else {
            check(files.get(&export.path).ok_or_else(|| {
                PrayError::Integrity(format!("{} missing export {name}", spec.name))
            })?)?;
        }
        let declared = export.inputs.iter().flatten().cloned().collect();
        if let Some(key) = found.symmetric_difference(&declared).next() {
            return Err(PrayError::Render(format!(
                "{} export {name} {} input list differs from body at {key}",
                spec.name, export.path
            )));
        }
    }
    Ok(())
}

fn winner<'a>(
    m: &'a Manifest,
    spec: &'a PackageSpec,
    export: &str,
    key: &str,
) -> Option<(&'static str, &'a Value)> {
    let name = &spec.name;
    let input = spec.inputs.as_ref()?.get(key)?;
    m.export_binds
        .get(name)
        .and_then(|b| b.get(export))
        .and_then(|b| b.get(key))
        .map(|v| ("export", v))
        .or_else(|| m.prayer_binds.get(name)?.get(key).map(|v| ("prayer", v)))
        .or_else(|| m.symbols.get(key).map(|v| ("project", v)))
        .or_else(|| input.get("default").map(|v| ("default", v)))
}

pub(crate) fn substitute(
    text: &str,
    m: &Manifest,
    package: Option<&PackageSpec>,
    export: &str,
    dest: &Path,
) -> PrayResult<String> {
    let output = dest.to_string_lossy();
    let name = package.map_or("local", |p| p.name.as_str());
    expand(text, |key| {
        if let Some(spec) = package.filter(|p| p.types.is_some() || p.inputs.is_some()) {
            if !spec
                .exports
                .get(export)
                .and_then(|e| e.inputs.as_ref())
                .is_some_and(|keys| keys.iter().any(|k| k == key))
            {
                return Err(PrayError::Render(format!("undeclared input {key}")));
            }
            let ty = spec
                .inputs
                .as_ref()
                .and_then(|m| m.get(key))
                .and_then(|d| d["type"].as_str())
                .unwrap_or("String");
            let (_, value) = winner(m, spec, export, key)
                .ok_or_else(|| PrayError::Render(format!("missing input {key}, expected {ty}")))?;
            return crate::inputs::render(spec, ty, value)
                .ok_or_else(|| PrayError::Render(format!("input {key} expected {ty}")));
        }
        if m.symbols_policy.as_deref() == Some("strict") {
            return Err(PrayError::Render(format!(
                "input {key} requires spec.inputs"
            )));
        }
        let local = package
            .is_none()
            .then(|| m.local_binds.get(output.as_ref())?.get(export)?.get(key))
            .flatten();
        local
            .or_else(|| m.symbols.get(key))
            .and_then(Value::as_str)
            .map(str::to_owned)
            .ok_or_else(|| {
                PrayError::Render(format!("unknown pray symbol `{key}` or expected String"))
            })
    })
    .map_err(|e| PrayError::Render(format!("{name} export {export} dest {output}: {e}")))
}

pub fn input_plan(
    project: &ResolvedProject,
    rendered: &[crate::render::RenderedTarget],
) -> PrayResult<Vec<String>> {
    let m = &project.manifest;
    let mut lines = BTreeSet::new();
    for span in rendered
        .iter()
        .flat_map(|target| &target.managed_spans)
        .filter(|s| s.package == crate::hashing::LOCAL_EMBED_PACKAGE)
    {
        if let Some(local) = project
            .local_files
            .iter()
            .find(|l| l.manifest_path == span.export)
        {
            expand(&local.content, |key| {
                let scope = if m
                    .local_binds
                    .get(&span.target)
                    .and_then(|b| b.get(&span.export))
                    .is_some_and(|b| b.contains_key(key))
                {
                    "local"
                } else {
                    "project"
                };
                lines.insert(format!(
                    "input {} {} {key} ({scope})",
                    span.export, span.target
                ));
                Ok(String::new())
            })?;
        }
    }
    let packages: BTreeMap<_, _> = project
        .packages
        .iter()
        .map(|p| (p.spec.name.as_str(), p))
        .collect();
    let package = |name: &str| {
        packages
            .get(name)
            .copied()
            .ok_or_else(|| PrayError::Render(format!("missing package {name}")))
    };
    let mut report = |spec: &PackageSpec, export: &str, text: &str| -> PrayResult<()> {
        expand(text, |key| {
            let scope = winner(m, spec, export, key).map_or("project", |(scope, _)| scope);
            lines.insert(format!("input {} {export} {key} ({scope})", spec.name));
            Ok(String::new())
        })?;
        Ok(())
    };
    for span in rendered
        .iter()
        .flat_map(|t| &t.managed_spans)
        .filter(|s| s.package != crate::hashing::LOCAL_EMBED_PACKAGE)
    {
        let p = package(&span.package)?;
        if let Some(body) = p.export_bodies.get(&span.export) {
            report(&p.spec, &span.export, body)?;
        }
    }
    for file in crate::render::planned_provisioned_files(project)? {
        if let Ok(text) = std::str::from_utf8(&file.source_bytes()?) {
            report(&package(&file.package)?.spec, &file.export, text)?;
        }
    }
    Ok(lines.into_iter().collect())
}

pub(crate) fn check_extras(project: &ResolvedProject) -> PrayResult<()> {
    let m = &project.manifest;
    let extra = |owner: &str, key: &str| -> PrayResult<()> {
        let message = format!("unknown input {key} for {owner}");
        if m.symbols_policy.as_deref() == Some("strict") {
            return Err(PrayError::Render(message));
        }
        eprintln!("warning: {message}");
        Ok(())
    };
    for p in &project.packages {
        let spec = &p.spec;
        for key in m
            .prayer_binds
            .get(&spec.name)
            .into_iter()
            .flatten()
            .map(|(k, _)| k)
        {
            if !spec.inputs.as_ref().is_some_and(|v| v.contains_key(key)) {
                extra(&spec.name, key)?;
            }
        }
        for (export, binds) in m.export_binds.get(&spec.name).into_iter().flatten() {
            for key in binds.keys() {
                if !spec
                    .exports
                    .get(export)
                    .and_then(|e| e.inputs.as_ref())
                    .is_some_and(|v| v.contains(key))
                {
                    extra(&format!("{} {export}", spec.name), key)?;
                }
            }
        }
    }
    for key in m.symbols.keys() {
        if !project.packages.iter().any(|p| {
            p.spec.inputs.as_ref().is_some_and(|v| v.contains_key(key))
                || p.export_bodies
                    .values()
                    .any(|s| s.contains(&format!("((pray:{key}))")))
        }) && !project
            .local_files
            .iter()
            .any(|l| l.content.contains(&format!("((pray:{key}))")))
        {
            extra("project", key)?;
        }
    }
    for paths in m.local_binds.values() {
        for (path, values) in paths {
            for key in values.keys() {
                if !project.local_files.iter().any(|l| {
                    l.manifest_path == *path && l.content.contains(&format!("((pray:{key}))"))
                }) {
                    extra(path, key)?;
                }
            }
        }
    }
    Ok(())
}

#[cfg(test)]
#[path = "input_properties.rs"]
mod properties;
