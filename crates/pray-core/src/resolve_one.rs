use super::{resolve_package_root, PackageRootResolution, ResolvedPackage};
use crate::lockfile::Lockfile;
use crate::manifest::{ManifestPackage, ManifestSource};
use crate::package_spec::{parse_package_spec, PackageSpec};
use crate::paths::find_prayspec_file;
use crate::resolve_context::ResolveOptions;
use crate::resolve_exports::{
    build_skill_file_index, load_export_bodies, load_package_file_bytes, select_exports,
};
use crate::resolve_git_sources::GitSourceSet;
use crate::resolve_host_sources::HostSourceSet;
use crate::source_path::read_spec;
use crate::{PrayError, PrayResult};
use std::collections::BTreeMap;
use std::path::Path;

#[allow(clippy::too_many_arguments)]
pub(in crate::resolve) fn resolve_package(
    project_root: &Path,
    sources: &BTreeMap<String, ManifestSource>,
    git_sources: &GitSourceSet,
    host_sources: &HostSourceSet<'_>,
    user_config: &crate::config::PrayConfig,
    declaration: &ManifestPackage,
    lockfile: Option<&Lockfile>,
    options: &ResolveOptions,
    import: super::GitImport,
) -> PrayResult<ResolvedPackage> {
    let PackageRootResolution {
        directory_check,
        root,
        artifact,
        artifact_hash,
        signer_fingerprint,
        registry_latest_version,
    } = resolve_package_root(
        project_root,
        sources,
        git_sources,
        host_sources,
        user_config,
        declaration,
        lockfile,
        options,
    )?;
    let mut reader = crate::package_reader::PackageReader::open(&root, directory_check.as_ref())?;
    let spec_path = reader.discover()?;
    let spec_text = reader.read_spec(&spec_path)?;
    let mut spec = parse_package_spec(&spec_text)?;
    if spec.name != declaration.name {
        return Err(PrayError::Resolution(format!(
            "package path {:?} declares {:?}, expected {:?}",
            root, spec.name, declaration.name
        )));
    }
    spec.satisfy_constraint(&declaration.constraint)?;
    let (git_upstream, mut planned_files, mut fork_changes) = super::git_fork::resolve_git_fork(
        declaration,
        &mut spec,
        (&spec_path, &spec_text),
        &root,
        lockfile,
        options,
        import,
    )?
    .map(|fork| (Some(fork.lock), fork.files, fork.changes))
    .unwrap_or_default();
    let upstream_context = super::resolve_upstream::UpstreamResolutionContext::new(
        project_root,
        sources,
        git_sources,
        host_sources,
        user_config,
        lockfile,
        options,
    );
    if let (Some(pin), Some(constraint)) = (
        &mut spec.upstream,
        options.upstream_constraints.get(&declaration.name),
    ) {
        pin.constraint.clone_from(constraint);
    }
    let upstream =
        super::resolve_upstream::lock_path_upstream(&upstream_context, declaration, &spec)?;
    if let Some((pin, selected)) = &upstream {
        if options.plan_path_upstreams
            && (options.ignore_locked_versions
                || options.unlocked_packages.contains(&declaration.name))
        {
            let (files, changes) = super::resolve_upstream::plan_refresh(
                &upstream_context,
                &root,
                (&spec_path, &spec_text),
                &mut spec,
                pin,
                selected,
            )?;
            planned_files = Some(files);
            fork_changes = Some(changes);
        }
    }
    let upstream = upstream.map(|(pin, _)| pin);
    let selected_exports = select_exports(declaration, &spec)?;
    let file_bytes = match planned_files {
        Some(files) => files,
        None => {
            crate::resolve_exports::load_resolved_files(&reader, &spec, &spec_path, &spec_text)?
        }
    };
    if let Some(check) = &directory_check {
        check.verify(&root)?;
    }
    crate::input_render::scan(&spec, &file_bytes)?;
    let tree_hash = PackageSpec::tree_hash_from_file_bytes(&file_bytes)?;
    let export_bodies = load_export_bodies(&file_bytes, &spec, &selected_exports)?;
    let skill_files = build_skill_file_index(&spec);
    let artifact = artifact.unwrap_or_else(|| {
        format!(
            "path:{}",
            spec_path.parent().unwrap_or(&spec_path).to_string_lossy()
        )
    });
    let invalid_document = file_bytes
        .iter()
        .find(|(path, bytes)| {
            crate::package_license::is_license_document(path)
                && std::str::from_utf8(bytes)
                    .map_or(true, |s| s.trim().is_empty() || s.contains('\0'))
        })
        .map(|(path, _)| path.clone());
    Ok(ResolvedPackage {
        invalid_document,
        directory_check,
        declaration: declaration.clone(),
        root,
        spec,
        tree_hash: tree_hash.clone(),
        artifact_hash: artifact_hash.unwrap_or_else(|| tree_hash.clone()),
        artifact,
        selected_exports,
        source_checksum: tree_hash,
        export_bodies,
        skill_files,
        signer_fingerprint,
        registry_latest_version,
        explicit: false,
        upstream,
        git_upstream,
        spec_before: spec_text,
        fork_changes,
    })
}

impl ResolvedPackage {
    /// Return the original specification only if it still matches the package on disk.
    pub fn verified_prayspec(&self) -> PrayResult<(std::path::PathBuf, &[u8])> {
        self.verify_directory()?;
        let path = find_prayspec_file(&self.root)?;
        if read_spec(&self.root, &path)? != self.spec_before {
            return Err(self.changed_package());
        }
        Ok((path, self.spec_before.as_bytes()))
    }

    /// Check the exact bytes that the caller will write against the resolved tree.
    pub fn verified_package_files(&self) -> PrayResult<BTreeMap<String, Vec<u8>>> {
        self.verify_directory()?;
        let files = load_package_file_bytes(&self.root, &self.spec)?;
        if PackageSpec::tree_hash_from_file_bytes(&files)? != self.tree_hash {
            return Err(self.changed_package());
        }
        Ok(files)
    }

    pub(crate) fn verify_directory(&self) -> PrayResult<()> {
        crate::source_path::verify_package_directory(&self.root, self.directory_check.as_ref())
    }

    fn changed_package(&self) -> PrayError {
        PrayError::Integrity(format!(
            "package {} changed after resolution",
            self.declaration.name
        ))
    }
}
