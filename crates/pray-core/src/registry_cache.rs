use crate::hashing::sha256_prefixed;
use crate::manifest::ManifestPackage;
use crate::package_archive::unpack_praypkg;
use crate::package_integrity::{require_remote_integrity_fields, verify_package_signature};
use crate::package_spec::parse_package_spec;
use crate::paths::{
    find_prayspec_file, validate_package_relative_path, validate_registry_cache_identity,
};
use crate::registry::RegistryPackageVersion;
use crate::resolve::PackageRootResolution;
use crate::{PrayError, PrayResult};
use std::fs;
use std::path::{Path, PathBuf};

#[cfg(test)]
#[path = "registry_cache_unit.rs"]
mod tests;

const RECEIPT: &str = ".pray-artifact-hash";

pub(crate) fn artifact_matches(root: &Path, expected: Option<&str>) -> bool {
    use crate::source_path::{read_declared_file_bounded, DeclaredRead};
    matches!(
        read_declared_file_bounded(root, RECEIPT, "archive digest", 71),
        Ok(DeclaredRead::Bytes(hash)) if Some(hash.as_slice()) == expected.map(str::as_bytes)
    )
}

fn registry_cache_matches_selected(
    cache_directory: &Path,
    selected: &RegistryPackageVersion,
) -> PrayResult<bool> {
    let Ok(spec_path) = find_prayspec_file(cache_directory) else {
        return Ok(false);
    };
    let expected_tree_hash = selected.tree_hash.as_deref().ok_or_else(|| {
        PrayError::Integrity("cached package missing tree_hash in registry metadata".to_string())
    })?;
    let spec_text = crate::source_path::read_spec(cache_directory, &spec_path)?;
    let spec = parse_package_spec(&spec_text)?;
    if spec.version != selected.version {
        return Ok(false);
    }
    let tree_hash = spec.tree_hash_for_root(cache_directory)?;
    if tree_hash != expected_tree_hash {
        return Ok(false);
    }
    if selected
        .signature
        .as_deref()
        .is_some_and(|value| value.starts_with(crate::package_integrity::ED25519_SIGNATURE_PREFIX))
    {
        verify_package_signature(&spec.name, &selected.version, selected, &[], &tree_hash)?;
    }
    Ok(true)
}

pub(crate) fn try_reuse_cached_registry_package(
    cache_directory: &Path,
    selected: &RegistryPackageVersion,
    signer_fingerprint: Option<String>,
) -> PrayResult<Option<PackageRootResolution>> {
    if artifact_matches(cache_directory, selected.artifact_hash.as_deref())
        && registry_cache_matches_selected(cache_directory, selected)?
    {
        return Ok(Some(PackageRootResolution {
            artifact: None,
            directory_check: None,
            root: cache_directory.to_path_buf(),
            signer_fingerprint,
            artifact_hash: selected.artifact_hash.clone(),
            registry_latest_version: None,
        }));
    }
    Ok(None)
}

pub(crate) fn validate_and_unpack_registry_package(
    cache_directory: &Path,
    declaration: &ManifestPackage,
    selected: &RegistryPackageVersion,
    artifact_bytes: &[u8],
) -> PrayResult<()> {
    require_remote_integrity_fields(&declaration.name, &selected.version, selected)?;
    let expected_artifact_hash = selected.artifact_hash.as_deref().expect("checked");
    let artifact_hash = sha256_prefixed(artifact_bytes);
    if artifact_hash != expected_artifact_hash {
        return Err(PrayError::Integrity(format!(
            "package artifact hash mismatch for {} {}",
            declaration.name, selected.version
        )));
    }
    crate::paths::write_package_output(cache_directory, true, |staging| {
        fs::create_dir(staging)?;
        unpack_praypkg(artifact_bytes, staging)?;
        verify_unpacked_package(staging, declaration, selected, artifact_bytes)?;
        use std::io::Write;
        fs::File::create_new(staging.join(RECEIPT))?.write_all(artifact_hash.as_bytes())?;
        Ok(())
    })
}

fn verify_unpacked_package(
    cache_directory: &Path,
    declaration: &ManifestPackage,
    selected: &RegistryPackageVersion,
    artifact_bytes: &[u8],
) -> PrayResult<()> {
    let spec_path = find_prayspec_file(cache_directory)?;
    let spec_text = crate::source_path::read_spec(cache_directory, &spec_path)?;
    let spec = parse_package_spec(&spec_text)?;

    if spec.name != declaration.name {
        return Err(PrayError::Resolution(format!(
            "package path {:?} declares {:?}, expected {:?}",
            cache_directory, spec.name, declaration.name
        )));
    }
    if spec.version != selected.version {
        return Err(PrayError::Resolution(format!(
            "package {} version {} does not match registry version {}",
            declaration.name, spec.version, selected.version
        )));
    }

    let tree_hash = spec.tree_hash_for_root(cache_directory)?;
    let expected_tree_hash = selected.tree_hash.as_deref().expect("checked");
    if tree_hash != expected_tree_hash {
        return Err(PrayError::Integrity(format!(
            "package tree hash mismatch for {} {}",
            declaration.name, selected.version
        )));
    }

    verify_package_signature(
        &declaration.name,
        &selected.version,
        selected,
        artifact_bytes,
        &tree_hash,
    )?;

    Ok(())
}

pub(crate) fn registry_cache_directory(
    project_root: &Path,
    source_key: &str,
    package_name: &str,
    version: &str,
) -> PrayResult<PathBuf> {
    let (namespace, name) = validate_registry_cache_identity(package_name, version)?;
    let source_hash = sha256_prefixed(source_key.as_bytes())
        .trim_start_matches("sha256:")
        .chars()
        .take(16)
        .collect::<String>();
    Ok(project_root
        .join(".pray/cache/registry")
        .join(namespace)
        .join(name)
        .join(version)
        .join(source_hash))
}

pub(crate) fn try_vendored_package_root(
    project_root: &Path,
    package_name: &str,
    selected: &RegistryPackageVersion,
) -> PrayResult<Option<PathBuf>> {
    let vendored = project_root
        .join(".pray/vendor")
        .join(package_name.replace('/', "-"))
        .join(&selected.version);
    let Ok(spec_path) = find_prayspec_file(&vendored) else {
        return Ok(None);
    };
    if !artifact_matches(&vendored, selected.artifact_hash.as_deref()) {
        return Ok(None);
    }
    let expected_tree_hash = selected.tree_hash.as_deref().ok_or_else(|| {
        PrayError::Integrity(format!(
            "package {package_name} {} is missing tree_hash",
            selected.version
        ))
    })?;
    let spec_text = crate::source_path::read_spec(&vendored, &spec_path)?;
    let spec = parse_package_spec(&spec_text)?;
    if spec.name != package_name {
        return Err(PrayError::Integrity(format!(
            "vendored package declares {:?}, expected {package_name}",
            spec.name
        )));
    }
    if spec.version != selected.version {
        return Err(PrayError::Integrity(format!(
            "vendored package version {} does not match registry version {}",
            spec.version, selected.version
        )));
    }
    let tree_hash = spec.tree_hash_for_root(&vendored)?;
    if tree_hash != expected_tree_hash {
        return Err(PrayError::Integrity(format!(
            "vendored package tree hash mismatch for {package_name} {}",
            selected.version
        )));
    }
    if selected
        .signature
        .as_deref()
        .is_some_and(|value| value.starts_with(crate::package_integrity::ED25519_SIGNATURE_PREFIX))
    {
        verify_package_signature(package_name, &selected.version, selected, &[], &tree_hash)?;
    }
    Ok(Some(vendored))
}

pub(crate) fn offline_package_error(package_name: &str, version: &str) -> PrayError {
    PrayError::Resolution(format!(
        "package {package_name} {version} is not cached locally and offline mode is enabled"
    ))
}

pub(crate) fn read_local_registry_artifact_bytes(
    source_root: &Path,
    artifact: &str,
    offline: bool,
) -> PrayResult<Vec<u8>> {
    if artifact.contains("://") || artifact.starts_with("file:") {
        return Err(PrayError::Integrity(format!(
            "local and git catalog artifacts must be relative paths under the distribution root, not URLs: {artifact}"
        )));
    }
    let artifact_path = Path::new(artifact);
    validate_package_relative_path(artifact_path)?;
    let read = || crate::package_integrity::read_package_artifact(source_root, artifact);
    if let Some(bytes) = read()? {
        return Ok(bytes);
    }
    crate::resolve_git_materialize::materialize_git_catalog_file(
        source_root,
        artifact_path,
        offline,
    )?;
    match read()? {
        Some(bytes) => Ok(bytes),
        None => Err(PrayError::Resolution(format!(
            "package artifact missing at {}. The distribution metadata may be stale or incomplete.",
            source_root.join(artifact_path).display()
        ))),
    }
}
