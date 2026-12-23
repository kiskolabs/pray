use crate::local_prayer::path_source_package_directory;
use crate::lockfile::Lockfile;
use crate::manifest::{ManifestPackage, ManifestSource};
use crate::registry_resolution::{
    resolve_local_registry_package_root, resolve_registry_package_root,
};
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
    pub directory_check: Option<crate::source_path::DirectoryCheck>,
    pub artifact: Option<String>,
    pub artifact_hash: Option<String>,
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
    if let Some(path) = user_config
        .local
        .package
        .get(&declaration.name)
        .or(declaration.path.as_ref())
    {
        return declared_package(project_root, path, None);
    }
    if let Some(tarball) = &declaration.tarball {
        let (root, hash) =
            crate::resolve_tarball::resolve_tarball_package_root(project_root, tarball, options)?;
        return Ok(PackageRootResolution {
            directory_check: None,
            root,
            artifact_hash: Some(hash),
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
            return resolve_local_registry_package_root(
                project_root,
                &format!("local:{source_name}"),
                &source_root,
                declaration,
                &context,
            );
        }
        if source.kind == "path" {
            let directory = path_source_package_directory(&source_name, &declaration.name);
            let path = Path::new(&source.url).join(directory);
            return declared_package(project_root, &path.to_string_lossy(), None);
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
            return declared_package(&prayers_root, &directory, Some(artifact));
        }
        if source.kind == "registry" || source.kind == "static index" || source.kind == "pray_ssh" {
            return resolve_registry_package_root(project_root, &source.url, declaration, &context);
        }
        if source.kind == "git" {
            return resolve_git_package_root(
                project_root,
                &source_name,
                &source.url,
                git_sources,
                declaration,
                &context,
            );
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
        directory_check: None,
        root: project_root.join(slug),
        artifact: None,
        artifact_hash: None,
        signer_fingerprint: None,
        registry_latest_version: None,
    })
}

fn declared_package(
    base: &Path,
    path: &str,
    artifact: Option<String>,
) -> PrayResult<PackageRootResolution> {
    let (root, directory_check) =
        crate::source_path::checked_directory(base, path, "package directory")?;
    Ok(PackageRootResolution {
        root,
        directory_check: Some(directory_check),
        artifact,
        artifact_hash: None,
        signer_fingerprint: None,
        registry_latest_version: None,
    })
}
