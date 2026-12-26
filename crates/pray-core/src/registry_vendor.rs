use crate::hashing::{sha256_hex, sha256_prefixed};
use crate::package_integrity::read_package_artifact;
use crate::registry::RegistryPackageMetadata;
use crate::resolve::{ResolvedPackage, ResolvedProject};
use crate::{PrayError, PrayResult};
use std::io::Write;
use std::path::Path;

fn prefix(source: &str) -> String {
    format!(".pray-{}", sha256_hex(source.as_bytes()))
}

/// Retain original local registry bytes alongside the readable vendor copy.
pub fn write_local_snapshot(
    project: &ResolvedProject,
    package: &ResolvedPackage,
    staging: &Path,
) -> PrayResult<()> {
    let Some(source) = project
        .package_source(&package.declaration)?
        .filter(|source| {
            matches!(source.kind.as_str(), "registry" | "static index")
                && (!source.url.contains("://") || source.url.starts_with("file://"))
        })
    else {
        return Ok(());
    };
    let root = crate::registry_local::local_registry_root(&project.project_root, &source.url);
    let name = &package.declaration.name;
    let missing =
        || PrayError::Integrity(format!("missing or changed registry material for {name}"));
    let bytes =
        read_package_artifact(&root, &format!("v1/packages/{name}.json"))?.ok_or_else(missing)?;
    let mut metadata: RegistryPackageMetadata =
        serde_json::from_slice(&bytes).map_err(|_| missing())?;
    metadata
        .versions
        .retain(|v| v.version == package.spec.version);
    if metadata.name != *name || metadata.versions.len() != 1 {
        return Err(missing());
    }
    let selected = &metadata.versions[0];
    let archive = read_package_artifact(&root, &selected.artifact)?.ok_or_else(missing)?;
    if sha256_prefixed(&archive) != package.artifact_hash
        || selected.artifact_hash.as_ref() != Some(&package.artifact_hash)
        || selected.tree_hash.as_ref() != Some(&package.tree_hash)
    {
        return Err(missing());
    }
    let base = prefix(&source.url);
    std::fs::File::create_new(staging.join(format!("{base}.praypkg")))?.write_all(&archive)?;
    std::fs::File::create_new(staging.join(format!("{base}.json")))?
        .write_all(&serde_json::to_vec(&metadata).map_err(|_| missing())?)?;
    Ok(())
}

pub(crate) fn has_snapshot(root: &Path, source: &str, name: &str, version: &str) -> bool {
    root.join(format!(
        ".pray/vendor/{}/{version}/{}.json",
        name.replace('/', "-"),
        prefix(source)
    ))
    .is_file()
}

pub(crate) struct Snapshot {
    pub metadata: RegistryPackageMetadata,
    pub archive: Vec<u8>,
}

pub(crate) fn snapshot(
    root: &Path,
    source: &str,
    name: &str,
    preferred: Option<&str>,
) -> PrayResult<Option<Snapshot>> {
    let Some(version) = preferred else {
        return Ok(None);
    };
    crate::paths::validate_registry_cache_identity(name, version)?;
    let base = format!(
        ".pray/vendor/{}/{version}/{}",
        name.replace('/', "-"),
        prefix(source)
    );
    let Some(bytes) = read_package_artifact(root, &format!("{base}.json"))? else {
        return Ok(None);
    };
    let invalid = || PrayError::Integrity(format!("invalid registry snapshot for {name}"));
    let metadata: RegistryPackageMetadata =
        serde_json::from_slice(&bytes).map_err(|_| invalid())?;
    let lock = crate::lockfile::read_lockfile(&root.join("Prayfile.lock"))?;
    let row = lock
        .package
        .iter()
        .find(|p| p.name == name && p.version == version)
        .ok_or_else(invalid)?;
    let archive = read_package_artifact(root, &format!("{base}.praypkg"))?.ok_or_else(invalid)?;
    if metadata.name != name
        || metadata.versions.len() != 1
        || metadata.versions[0].version != version
        || metadata.versions[0].artifact_hash.as_ref() != Some(&row.artifact_hash)
        || metadata.versions[0].tree_hash.as_ref() != Some(&row.tree_hash)
        || sha256_prefixed(&archive) != row.artifact_hash
    {
        return Err(invalid());
    }
    Ok(Some(Snapshot { metadata, archive }))
}
