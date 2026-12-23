use super::fork_changes::{Files, ForkChanges};
use crate::git_upstream::{GitPin, GitUpstream, LockedGitUpstream};
use crate::git_upstream_cache::GitUpstreamCache;
use crate::lockfile::{LockedPackage, Lockfile};
use crate::manifest::{Manifest, ManifestPackage};
use crate::package_spec::{parse_package_spec, PackageSpec};
use crate::package_spec_render::render_package_spec;
use crate::package_upstream::{describe_conflicts, merge_file_trees};
use crate::resolve_context::ResolveOptions;
use crate::source_path::{declared_directory, read_declared_file, DeclaredRead};
use crate::{PrayError, PrayResult};
use std::collections::BTreeSet;
use std::path::Path;

pub(super) struct ResolvedGitFork {
    pub(super) lock: LockedGitUpstream,
    pub(super) files: Option<Files>,
    pub(super) changes: Option<ForkChanges>,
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
    }
    let fixed = base.as_ref().is_some_and(
        |base| matches!(&upstream.pin, GitPin::Commit(commit) if *commit == base.lock.commit),
    );
    let selected = if base.is_some() && (!refresh || fixed) {
        None
    } else {
        Some(cache.selected(options.offline)?)
    };
    let unchanged = base.as_ref().filter(|base| {
        selected
            .as_ref()
            .is_none_or(|next| next.lock.tree_hash == base.lock.tree_hash)
    });
    if let Some(base) = unchanged {
        if !refresh || !options.plan_path_upstreams {
            return Ok(Some(ResolvedGitFork {
                lock: base.lock.clone(),
                files: None,
                changes: None,
            }));
        }
    }
    let next = unchanged
        .or(selected.as_ref())
        .expect("selected or locked Git snapshot");
    if unchanged.is_none() {
        if let Some(base) = &base {
            if !matches!(upstream.pin, GitPin::Commit(_)) {
                cache.ensure_ancestor(&base.lock.commit, &next.lock.commit)?;
            }
        }
        cache.retain(&next.lock.commit)?;
    }
    drop(cache);
    let mut previous_files = base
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
    if base.is_none() && options.adopt_git_forks && !local.is_empty() {
        if !matches!(upstream.pin, GitPin::Commit(_)) {
            return Err(PrayError::Resolution(format!(
                "`--adopt` needs a `commit:` pin for {}: pin the revision the copy came from",
                declaration.name
            )));
        }
        // The pin is the copy's source, so a difference is a local edit and an absence a deletion.
        previous_files = next_files.clone();
    }
    // An identical preexisting file can be adopted. A different file is a local addition.
    let merged = merge_file_trees(&previous_files, &next_files, &local).map_err(|conflicts| {
        let paths = describe_conflicts(&conflicts);
        let name = &declaration.name;
        let selected = &next.lock.commit;
        let transition = base.as_ref().map_or_else(
            || format!("importing {selected}"),
            |base| format!("refreshing {} to {selected}", base.lock.commit),
        );
        let hint = if base.is_none() { ADOPTION_HINT } else { "" };
        PrayError::Resolution(format!(
            "upstream merge conflict for {name} while {transition} in {paths}{hint}"
        ))
    })?;
    let mut final_files =
        crate::resolve_exports::load_package_file_bytes_excluding(root, spec, &managed)?;
    let rewrite = unchanged.is_none()
        || spec
            .files
            .iter()
            .any(|path| managed.contains(path) && !merged.files.contains_key(path));
    let next_spec = if rewrite {
        spec.files = final_files
            .keys()
            .chain(merged.files.keys())
            .cloned()
            .collect();
        spec.files.sort();
        spec.validate_relative_paths()?;
        render_package_spec(spec)
    } else {
        spec_file.1.to_owned()
    };
    let mut changes = ForkChanges::new(
        spec_file,
        next_spec,
        &previous_files,
        &next_files,
        local,
        &merged,
    );
    changes.keep_local(&final_files);
    final_files.extend(merged.files);
    Ok(Some(ResolvedGitFork {
        lock: next.lock.clone(),
        files: Some(final_files),
        changes: Some(changes),
    }))
}

const ADOPTION_HINT: &str = ". To adopt an edited copy, pin `commit:` to the revision it came from and run `pray install --adopt`";

fn mapped_files(upstream: &GitUpstream, files: &Files) -> Files {
    files
        .iter()
        .map(|(path, bytes)| (format!("{}/{path}", upstream.into), bytes.clone()))
        .collect()
}

pub(super) fn read_mapped_files(root: &Path, paths: &BTreeSet<String>) -> PrayResult<Files> {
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
        let changes = package.fork_changes.as_ref()?;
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
        .all(|package| package.fork_changes.is_none())
    {
        return Ok(());
    }
    crate::transaction::run(&project.project_root, || {
        for package in &project.packages {
            let Some(changes) = &package.fork_changes else {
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
                Some(changes.next_spec.as_bytes()),
            )?;
        }
        Ok(())
    })
}

pub fn ensure_git_forks_imported(project: &super::ResolvedProject) -> PrayResult<()> {
    if let Some(package) = project
        .packages
        .iter()
        .find(|package| package.fork_changes.is_some())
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
