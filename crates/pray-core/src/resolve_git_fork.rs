use crate::git_upstream::{GitPin, GitUpstream, LockedGitUpstream};
use crate::git_upstream_cache::{GitSnapshot, GitUpstreamCache};
use crate::lockfile::{LockedPackage, Lockfile};
use crate::manifest::{Manifest, ManifestPackage};
use crate::package_spec::{parse_package_spec, PackageSpec};
use crate::package_spec_render::render_package_spec;
use crate::package_upstream::{describe_conflicts, merge_file_trees};
use crate::resolve_context::ResolveOptions;
use crate::source_path::{declared_directory, read_declared_file, DeclaredRead};
use crate::{PrayError, PrayResult};
use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};
use std::sync::Arc;

type Files = BTreeMap<String, Vec<u8>>;

#[derive(Debug, Clone)]
pub(crate) struct GitForkChanges {
    edits: BTreeMap<String, GitForkEdit>,
    spec_path: PathBuf,
    previous_spec: String,
    line_merged: Vec<String>,
}

#[derive(Debug, Clone)]
struct GitForkEdit {
    before: Option<Vec<u8>>,
    after: Option<Arc<[u8]>>,
}

impl GitForkChanges {
    pub(crate) fn file(&self, path: &str) -> Option<Arc<[u8]>> {
        self.edits.get(path)?.after.clone()
    }
}

pub(super) struct ResolvedGitFork {
    pub(super) lock: LockedGitUpstream,
    pub(super) files: Option<Files>,
    pub(super) changes: Option<GitForkChanges>,
}

pub(super) fn resolve_git_fork(
    declaration: &ManifestPackage,
    spec: &mut PackageSpec,
    spec_file: (&Path, &str),
    root: &Path,
    lockfile: Option<&Lockfile>,
    options: &ResolveOptions,
) -> PrayResult<Option<ResolvedGitFork>> {
    let Some(upstream) = spec
        .git_upstream
        .clone()
        .filter(|_| declaration.path.is_some())
    else {
        return Ok(None);
    };
    let previous = lockfile.and_then(|lock| locked_package(lock, &declaration.name));
    if previous.is_some_and(|entry| entry.upstream.is_some()) {
        return Err(PrayError::Integrity(
            "the existing lock names a package upstream. Initialize a new fork for the Git source."
                .into(),
        ));
    }
    let locked = previous.and_then(|entry| entry.git_upstream.as_ref());
    if let Some(locked) = locked {
        locked.check_mapping(&upstream)?;
    }
    let refresh = options.refresh_git_upstreams
        && (options.ignore_locked_versions
            || options.unlocked_packages.contains(&declaration.name));
    let cache = GitUpstreamCache::open(&upstream)?;
    let base = locked
        .map(|locked| {
            cache
                .locked(locked, options.offline)
                .map_err(|error| unavailable_base(&declaration.name, locked, error))
        })
        .transpose()?;
    if let Some(base) = &base {
        cache.retain(&base.lock.commit)?;
        if !refresh
            || matches!(&upstream.pin, GitPin::Commit(commit) if *commit == base.lock.commit)
        {
            return Ok(Some(unchanged(base)));
        }
    }
    let next = cache.selected(options.offline)?;
    if let Some(base) = &base {
        if base.lock.tree_hash == next.lock.tree_hash {
            return Ok(Some(unchanged(base)));
        }
        if !matches!(upstream.pin, GitPin::Commit(_)) {
            cache.ensure_ancestor(&base.lock.commit, &next.lock.commit)?;
        }
    }
    cache.retain(&next.lock.commit)?;
    drop(cache);
    let previous_files = base
        .as_ref()
        .map(|base| mapped_files(&upstream, &base.files))
        .unwrap_or_default();
    let next_files = mapped_files(&upstream, &next.files);
    let managed: BTreeSet<_> = previous_files
        .keys()
        .chain(next_files.keys())
        .cloned()
        .collect();
    let local = read_mapped_files(root, &managed)?;
    // An identical preexisting file can be adopted. A different file is a local addition.
    let merged = merge_file_trees(&previous_files, &next_files, &local).map_err(|conflicts| {
        let paths = describe_conflicts(&conflicts);
        let name = &declaration.name;
        let selected = &next.lock.commit;
        let transition = base.as_ref().map_or_else(
            || format!("importing {selected}"),
            |base| format!("refreshing {} to {selected}", base.lock.commit),
        );
        PrayError::Resolution(format!(
            "upstream merge conflict for {name} while {transition} in {paths}"
        ))
    })?;
    let mut final_files =
        crate::resolve_exports::load_package_file_bytes_excluding(root, spec, &managed)?;
    let edits = managed
        .iter()
        .filter_map(|path| {
            let before = local.get(path);
            let after = merged.files.get(path);
            (before != after).then(|| {
                (
                    path.clone(),
                    GitForkEdit {
                        before: before.cloned(),
                        after: after.map(|bytes| Arc::from(bytes.as_slice())),
                    },
                )
            })
        })
        .collect();
    final_files.extend(merged.files);
    spec.files = final_files.keys().cloned().collect();
    spec.validate_relative_paths()?;
    Ok(Some(ResolvedGitFork {
        lock: next.lock,
        files: Some(final_files),
        changes: Some(GitForkChanges {
            edits,
            spec_path: spec_file.0.to_path_buf(),
            previous_spec: spec_file.1.to_string(),
            line_merged: merged.line_merged,
        }),
    }))
}

fn unchanged(base: &GitSnapshot) -> ResolvedGitFork {
    ResolvedGitFork {
        lock: base.lock.clone(),
        files: None,
        changes: None,
    }
}

fn mapped_files(upstream: &GitUpstream, files: &Files) -> Files {
    files
        .iter()
        .map(|(path, bytes)| (format!("{}/{path}", upstream.into), bytes.clone()))
        .collect()
}

fn read_mapped_files(root: &Path, paths: &BTreeSet<String>) -> PrayResult<Files> {
    let mut files = Files::new();
    let mut remaining = crate::resource_limits::MAX_ARCHIVE_TOTAL_BYTES;
    for path in paths {
        let limit = remaining.min(crate::resource_limits::MAX_ARCHIVE_ENTRY_BYTES);
        if let DeclaredRead::Bytes(bytes) =
            crate::source_path::read_declared_file_bounded(root, path, "Git fork file", limit)?
        {
            remaining -= bytes.len() as u64;
            files.insert(path.clone(), bytes);
        }
    }
    Ok(files)
}

fn unavailable_base(name: &str, locked: &LockedGitUpstream, error: PrayError) -> PrayError {
    PrayError::Integrity(format!(
        "could not verify locked Git base {} for {name}: {error}. Run `pray upstream recover {name}` to restore the locked base.",
        locked.commit
    ))
}

fn locked_package<'a>(lock: &'a Lockfile, name: &str) -> Option<&'a LockedPackage> {
    lock.package.iter().find(|entry| entry.name == name)
}

pub fn git_fork_line_merges(
    project: &super::ResolvedProject,
) -> impl Iterator<Item = (&str, &[String])> {
    project.packages.iter().filter_map(|package| {
        let changes = package.git_upstream_changes.as_ref()?;
        Some((
            package.declaration.name.as_str(),
            changes.line_merged.as_slice(),
        ))
    })
}

pub fn apply_git_fork_changes(project: &super::ResolvedProject) -> PrayResult<()> {
    if project
        .packages
        .iter()
        .all(|package| package.git_upstream_changes.is_none())
    {
        return Ok(());
    }
    crate::transaction::run(&project.project_root, || {
        for package in &project.packages {
            let Some(changes) = &package.git_upstream_changes else {
                continue;
            };
            for (path, edit) in &changes.edits {
                crate::transaction::replace(
                    &package.root.join(path),
                    edit.before.as_deref(),
                    edit.after.as_deref(),
                )?;
            }
            crate::transaction::replace(
                &changes.spec_path,
                Some(changes.previous_spec.as_bytes()),
                Some(render_package_spec(&package.spec).as_bytes()),
            )?;
        }
        Ok(())
    })
}

pub fn ensure_git_forks_imported(project: &super::ResolvedProject) -> PrayResult<()> {
    if let Some(package) = project
        .packages
        .iter()
        .find(|package| package.git_upstream_changes.is_some())
    {
        return Err(PrayError::Resolution(format!(
            "Run `pray install` to import the Git upstream for {} first.",
            package.declaration.name
        )));
    }
    Ok(())
}

pub fn recover_git_fork(
    project_root: &Path,
    manifest: &Manifest,
    lockfile: &Lockfile,
    package: &str,
    backup: Option<&Path>,
) -> PrayResult<()> {
    let path = manifest
        .packages
        .iter()
        .find(|entry| entry.name == package)
        .and_then(|entry| entry.path.as_deref())
        .ok_or_else(|| PrayError::Resolution(format!("{package} is not a path-owned package")))?;
    let root = declared_directory(project_root, path, "package directory")?;
    let spec_path = crate::paths::find_prayspec_file(&root)?;
    let filename = spec_path
        .file_name()
        .and_then(|name| name.to_str())
        .ok_or_else(|| PrayError::Resolution("invalid prayspec filename".into()))?;
    let DeclaredRead::Bytes(contents) = read_declared_file(&root, filename, "prayspec")? else {
        return Err(PrayError::Resolution("prayspec is unavailable".into()));
    };
    let spec = parse_package_spec(
        std::str::from_utf8(&contents)
            .map_err(|_| PrayError::Integrity("prayspec is not UTF-8".into()))?,
    )?;
    let upstream = spec
        .git_upstream
        .filter(|_| spec.name == package)
        .ok_or_else(|| {
            PrayError::Resolution(format!("{package} has no Git upstream declaration"))
        })?;
    let locked = locked_package(lockfile, package)
        .and_then(|entry| entry.git_upstream.as_ref())
        .ok_or_else(|| PrayError::Resolution(format!("{package} has no locked Git upstream")))?;
    GitUpstreamCache::open(&upstream)?
        .recover(locked, backup)
        .map_err(|error| {
            PrayError::Integrity(format!(
                "could not recover locked Git base {} for {package}: {error}",
                locked.commit
            ))
        })
}
