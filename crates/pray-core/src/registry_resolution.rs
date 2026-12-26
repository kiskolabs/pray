use crate::manifest::ManifestPackage;
use crate::package_integrity::require_remote_integrity_fields;
use crate::registry::{
    lockfile_signer_fingerprint, registry_latest_version_label, RegistryPackageMetadata,
};
use crate::registry_select::{apply_yank_policy, select_package_version};
use crate::resolve::PackageRootResolution;
use crate::resolve_context::PackageResolutionContext;
use crate::{PrayError, PrayResult};
use std::fs;
use std::path::Path;

impl From<PackageRootResolution> for crate::registry::RegistryPackageResolution {
    fn from(package: PackageRootResolution) -> Self {
        Self {
            root: package.root,
            signer_fingerprint: package.signer_fingerprint,
            registry_latest_version: package.registry_latest_version,
        }
    }
}

pub(crate) fn resolve_registry_package_root(
    project_root: &Path,
    source_url: &str,
    declaration: &ManifestPackage,
    context: &PackageResolutionContext,
) -> PrayResult<PackageRootResolution> {
    if let Some(resolved) = crate::registry_local::resolve_non_http_registry(
        project_root,
        source_url,
        declaration,
        context,
    )? {
        return Ok(resolved);
    }

    let metadata = crate::registry_http_cache::fetch_package_metadata(
        source_url,
        &declaration.name,
        context.offline,
    )?;
    let registry_latest_version = registry_latest_version_label(&metadata);
    let selected = select_package_version(
        &metadata,
        &declaration.constraint,
        context.preferred_version.as_deref(),
    )?;
    apply_yank_policy(&declaration.name, &selected, context.fail_on_yanked)?;
    let signer_fingerprint = lockfile_signer_fingerprint(&selected);
    require_remote_integrity_fields(&declaration.name, &selected.version, &selected)?;
    crate::client_trust::enforce_require_signed_packages(source_url, &declaration.name, &selected)?;
    if let Some(vendored_root) = crate::registry_cache::try_vendored_package_root(
        project_root,
        &declaration.name,
        &selected,
    )? {
        return Ok(PackageRootResolution {
            artifact: None,
            directory_check: None,
            root: vendored_root,
            signer_fingerprint,
            artifact_hash: selected.artifact_hash,
            registry_latest_version,
        });
    }
    let cache_directory = crate::registry_cache::registry_cache_directory(
        project_root,
        source_url,
        &declaration.name,
        &selected.version,
    )?;

    if let Some(mut cached) = crate::registry_cache::try_reuse_cached_registry_package(
        &cache_directory,
        &selected,
        signer_fingerprint.clone(),
    )? {
        cached.registry_latest_version = registry_latest_version.clone();
        return Ok(cached);
    }
    if context.offline {
        return Err(crate::registry_cache::offline_package_error(
            &declaration.name,
            &selected.version,
        ));
    }

    let artifact_bytes = crate::fetch::download_registry_artifact(source_url, &selected.artifact)?;
    crate::registry_cache::validate_and_unpack_registry_package(
        &cache_directory,
        declaration,
        &selected,
        &artifact_bytes,
    )?;

    Ok(PackageRootResolution {
        artifact: None,
        directory_check: None,
        root: cache_directory,
        signer_fingerprint,
        artifact_hash: selected.artifact_hash,
        registry_latest_version,
    })
}

pub(crate) fn resolve_local_registry_package_root(
    project_root: &Path,
    source_key: &str,
    source_root: &Path,
    declaration: &ManifestPackage,
    context: &PackageResolutionContext,
) -> PrayResult<PackageRootResolution> {
    let metadata_path = source_root.join(format!("v1/packages/{}.json", declaration.name));
    let detached = !source_root.try_exists()?;
    let snapshot = if context.offline || detached {
        crate::registry_vendor::snapshot(
            project_root,
            source_key,
            &declaration.name,
            context.preferred_version.as_deref(),
        )?
    } else {
        None
    };
    let metadata = if let Some(copy) = snapshot.as_ref().filter(|_| detached) {
        copy.metadata.clone()
    } else {
        let metadata_text = fs::read_to_string(&metadata_path).map_err(|error| {
        if error.kind() == std::io::ErrorKind::NotFound {
            PrayError::Resolution(format!(
                "package {} not found in distribution {:?}. \
                 Missing {}. Check the package name, version constraint `{}`, and that the source publishes registry metadata.",
                declaration.name,
                source_root,
                metadata_path.display(),
                declaration.constraint
            ))
        } else {
            PrayError::Resolution(format!(
                "failed to read package metadata {}: {error}",
                metadata_path.display()
            ))
        }
    })?;
        serde_json::from_str::<RegistryPackageMetadata>(&metadata_text).map_err(|error| {
            PrayError::Parse {
                kind: "registry metadata",
                message: error.to_string(),
            }
        })?
    };
    let registry_latest_version = registry_latest_version_label(&metadata);
    let selected = select_package_version(
        &metadata,
        &declaration.constraint,
        context.preferred_version.as_deref(),
    )?;
    apply_yank_policy(&declaration.name, &selected, context.fail_on_yanked)?;
    let signer_fingerprint = lockfile_signer_fingerprint(&selected);
    require_remote_integrity_fields(&declaration.name, &selected.version, &selected)?;
    crate::client_trust::enforce_require_signed_packages(source_key, &declaration.name, &selected)?;
    if snapshot.is_none()
        && !crate::registry_vendor::has_snapshot(
            project_root,
            source_key,
            &declaration.name,
            &selected.version,
        )
    {
        if let Some(vendored_root) = crate::registry_cache::try_vendored_package_root(
            project_root,
            &declaration.name,
            &selected,
        )? {
            return Ok(PackageRootResolution {
                artifact: None,
                directory_check: None,
                root: vendored_root,
                signer_fingerprint,
                artifact_hash: selected.artifact_hash,
                registry_latest_version,
            });
        }
    }
    let cache_directory = crate::registry_cache::registry_cache_directory(
        project_root,
        source_key,
        &declaration.name,
        &selected.version,
    )?;

    if let Some(mut cached) = crate::registry_cache::try_reuse_cached_registry_package(
        &cache_directory,
        &selected,
        signer_fingerprint.clone(),
    )? {
        cached.registry_latest_version = registry_latest_version.clone();
        return Ok(cached);
    }
    let artifact_bytes = if let Some(snapshot) = snapshot {
        snapshot.archive
    } else if context.offline {
        return Err(crate::registry_cache::offline_package_error(
            &declaration.name,
            &selected.version,
        ));
    } else {
        crate::registry_cache::read_local_registry_artifact_bytes(
            source_root,
            &selected.artifact,
            context.offline,
        )?
    };
    crate::registry_cache::validate_and_unpack_registry_package(
        &cache_directory,
        declaration,
        &selected,
        &artifact_bytes,
    )?;

    Ok(PackageRootResolution {
        artifact: None,
        directory_check: None,
        root: cache_directory,
        signer_fingerprint,
        artifact_hash: selected.artifact_hash,
        registry_latest_version,
    })
}
