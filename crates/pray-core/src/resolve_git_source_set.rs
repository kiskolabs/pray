use crate::lockfile::Lockfile;
use crate::manifest::ManifestSource;
use crate::resolve_context::ResolveOptions;
use crate::resolve_git_ensure::ensure_git_repository;
use crate::resolve_git_sources::{
    is_local_filesystem_source, local_git_repo_path, local_git_source_root,
    pinned_revision_for_source, GitSourceCheckout,
};
use crate::{PrayError, PrayResult};
use std::cell::RefCell;
use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};

pub(crate) struct GitSourceSet {
    project_root: PathBuf,
    sources: BTreeMap<String, ManifestSource>,
    pins: BTreeMap<String, String>,
    refresh: BTreeSet<String>,
    offline: bool,
    checkouts: RefCell<BTreeMap<String, Option<GitSourceCheckout>>>,
}

impl GitSourceSet {
    pub(crate) fn new(
        project_root: &Path,
        sources: &[ManifestSource],
        lockfile: Option<&Lockfile>,
        options: &ResolveOptions,
        selected: Option<&BTreeSet<String>>,
    ) -> Self {
        let mut refresh = BTreeSet::new();
        let offline = options.offline;
        let mut pins = BTreeMap::new();
        let mut git_sources = BTreeMap::new();
        for source in sources {
            if source.kind != "git" {
                continue;
            }
            git_sources.insert(source.name.clone(), source.clone());
            if options.refresh_source_revisions
                && selected.is_none_or(|names| names.contains(&source.name))
            {
                refresh.insert(source.name.clone());
            } else if let Some(revision) = pinned_revision_for_source(lockfile, source) {
                pins.insert(source.name.clone(), revision);
            } else if !offline && !options.refresh_source_revisions {
                // A shared bare HEAD may predate the first install in this project.
                refresh.insert(source.name.clone());
            }
        }
        Self {
            project_root: project_root.to_path_buf(),
            sources: git_sources,
            pins,
            refresh,
            offline,
            checkouts: RefCell::new(BTreeMap::new()),
        }
    }

    pub(crate) fn ensure(&self, name: &str) -> PrayResult<GitSourceCheckout> {
        if let Some(existing) = self.checkouts.borrow().get(name).cloned() {
            return existing
                .ok_or_else(|| PrayError::Resolution(format!("git source {name} is unavailable")));
        }
        let Some(source) = self.sources.get(name) else {
            return Err(PrayError::Resolution(format!(
                "git source {name} was not prepared"
            )));
        };
        let checkout = prepare_one_git_source(
            &self.project_root,
            source,
            self.pins.get(name).map(String::as_str),
            self.refresh.contains(name),
            self.offline,
        );
        // A failed checkout affects every package in this pass. Retry on the next resolution.
        self.checkouts
            .borrow_mut()
            .insert(name.to_string(), checkout.as_ref().ok().cloned());
        checkout
    }

    pub(crate) fn revisions(&self) -> BTreeMap<String, String> {
        self.checkouts
            .borrow()
            .iter()
            .filter_map(|(name, checkout)| {
                let checkout = checkout.as_ref()?;
                if checkout.revision.is_empty() {
                    None
                } else {
                    Some((name.clone(), checkout.revision.clone()))
                }
            })
            .collect()
    }
}

pub(crate) fn prepare_git_sources(
    project_root: &Path,
    sources: &[ManifestSource],
    lockfile: Option<&Lockfile>,
    options: &ResolveOptions,
) -> PrayResult<GitSourceSet> {
    Ok(GitSourceSet::new(
        project_root,
        sources,
        lockfile,
        options,
        None,
    ))
}

fn prepare_one_git_source(
    project_root: &Path,
    source: &ManifestSource,
    pinned_revision: Option<&str>,
    refresh: bool,
    offline: bool,
) -> PrayResult<GitSourceCheckout> {
    let clone_url = source.url.strip_prefix("git+").unwrap_or(&source.url);
    if is_local_filesystem_source(clone_url)
        && local_git_repo_path(project_root, clone_url).is_none()
    {
        if let Some(source_root) = local_git_source_root(project_root, clone_url) {
            return Ok(GitSourceCheckout {
                cache_directory: source_root,
                revision: String::new(),
                subdir: source.subdir.clone(),
            });
        }
    }
    let (cache_directory, revision) = ensure_git_repository(
        project_root,
        clone_url,
        refresh,
        pinned_revision,
        source.subdir.as_deref(),
        offline,
    )?;
    Ok(GitSourceCheckout {
        cache_directory,
        revision,
        subdir: source.subdir.clone(),
    })
}
