use crate::local_prayer::path_source_package_directory;
use crate::lockfile::Lockfile;
use crate::manifest::{ManifestPackage, ManifestSource};
use crate::registry::{resolve_local_registry_package_root, resolve_registry_package_root};
use crate::resolve_context::{PackageResolutionContext, ResolveOptions};
use crate::resolve_git_sources::{resolve_git_package_root, GitSourceSet};
use crate::resolve_host_sources::HostSourceSet;
use crate::source_root_locator::{
    is_host_source_kind, validate_host_subdir, DEFAULT_HOST_PRAYERS_SUBDIR,
};
use crate::{PrayError, PrayResult};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone)]
pub(crate) struct PackageRootResolution {
    pub root: PathBuf,
    pub artifact: Option<String>,
    pub signer_fingerprint: Option<String>,
    pub registry_latest_version: Option<String>,
}

#[allow(clippy::too_many_arguments)]
pub(crate) fn resolve_package_root(
    project_root: &Path,
    sources: &BTreeMap<String, ManifestSource>,
    git_sources: &GitSourceSet,
    host_sources: &HostSourceSet<'_>,
    user_config: &crate::config::PrayConfig,
    declaration: &ManifestPackage,
    lockfile: Option<&Lockfile>,
    options: &ResolveOptions,
) -> PrayResult<PackageRootResolution> {
    if let Some(local_path) = user_config.local.package.get(&declaration.name) {
        return Ok(PackageRootResolution {
            root: crate::source_path::declared_directory(
                project_root,
                local_path,
                "package directory",
            )?,
            artifact: None,
            signer_fingerprint: None,
            registry_latest_version: None,
        });
    }
    if let Some(path) = &declaration.path {
        return Ok(PackageRootResolution {
            root: crate::source_path::declared_directory(project_root, path, "package directory")?,
            artifact: None,
            signer_fingerprint: None,
            registry_latest_version: None,
        });
    }
    if let Some(tarball) = &declaration.tarball {
        return Ok(PackageRootResolution {
            root: crate::resolve_tarball::resolve_tarball_package_root(
                project_root,
                tarball,
                options,
            )?,
            artifact: None,
            signer_fingerprint: None,
            registry_latest_version: None,
        });
    }
    let source_name = super::implied_source_name(declaration, sources)?;
    if let Some(source_name) = source_name {
        let source = sources
            .get(&source_name)
            .ok_or_else(|| PrayError::Resolution(format!("unknown source: {source_name}")))?;
        let context = PackageResolutionContext::from_lockfile(lockfile, &declaration.name, options);
        if let Some(local_path) = user_config.local.source.get(&source_name) {
            let source_root = project_root.join(local_path);
            let resolved = resolve_local_registry_package_root(
                project_root,
                &format!("local:{source_name}"),
                &source_root,
                declaration,
                &context,
            )?;
            return Ok(PackageRootResolution {
                root: resolved.root,
                artifact: None,
                signer_fingerprint: resolved.signer_fingerprint,
                registry_latest_version: resolved.registry_latest_version,
            });
        }
        if source.kind == "path" {
            let directory = path_source_package_directory(&source_name, &declaration.name);
            let path = Path::new(&source.url).join(directory);
            return Ok(PackageRootResolution {
                root: crate::source_path::declared_directory(
                    project_root,
                    &path.to_string_lossy(),
                    "package directory",
                )?,
                artifact: None,
                signer_fingerprint: None,
                registry_latest_version: None,
            });
        }
        if is_host_source_kind(&source.kind) {
            let prayers_root = host_sources.prayers_root(source)?;
            let directory = path_source_package_directory(&source_name, &declaration.name);
            if directory == "." || validate_host_subdir(&directory).is_err() {
                return Err(PrayError::Resolution(
                    "invalid host prayer package name".into(),
                ));
            }
            let subdir = source
                .subdir
                .as_deref()
                .unwrap_or(DEFAULT_HOST_PRAYERS_SUBDIR);
            let artifact = format!("host:{}:{}/{subdir}/{directory}", source.kind, source.url);
            return Ok(PackageRootResolution {
                root: crate::source_path::declared_directory(
                    &prayers_root,
                    &directory,
                    "package directory",
                )?,
                artifact: Some(artifact),
                signer_fingerprint: None,
                registry_latest_version: None,
            });
        }
        if source.kind == "registry" || source.kind == "static index" || source.kind == "pray_ssh" {
            let resolved =
                resolve_registry_package_root(project_root, &source.url, declaration, &context)?;
            return Ok(PackageRootResolution {
                root: resolved.root,
                artifact: None,
                signer_fingerprint: resolved.signer_fingerprint,
                registry_latest_version: resolved.registry_latest_version,
            });
        }
        if source.kind == "git" {
            let resolved = resolve_git_package_root(
                project_root,
                &source_name,
                &source.url,
                git_sources,
                declaration,
                &context,
            )?;
            return Ok(PackageRootResolution {
                root: resolved.root,
                artifact: None,
                signer_fingerprint: resolved.signer_fingerprint,
                registry_latest_version: resolved.registry_latest_version,
            });
        }
        return Err(PrayError::Unsupported(format!(
            "source kind {} not implemented yet",
            source.kind
        )));
    }
    if declaration.git.is_some() || declaration.oci.is_some() {
        return Err(PrayError::Unsupported(
            "remote sources are not implemented yet".to_string(),
        ));
    }
    let slug = declaration.name.replace('/', "-");
    Ok(PackageRootResolution {
        root: project_root.join(slug),
        artifact: None,
        signer_fingerprint: None,
        registry_latest_version: None,
    })
}
