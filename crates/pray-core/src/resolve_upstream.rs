use super::{source_map, ResolvedPackage, ResolvedProject};
use crate::config::load_user_config;
use crate::lockfile::Lockfile;
use crate::package_spec_render::{fork_spec_after_refresh, render_package_spec};
use crate::package_upstream::{
    is_clean_replica, merge_file_trees, upstream_merge_conflict_message, ContentConflict,
    LockedUpstream,
};
use crate::paths::find_prayspec_file;
use crate::resolve_context::ResolveOptions;
use crate::resolve_git_sources::prepare_git_sources;
use crate::{PrayError, PrayResult};
use std::collections::BTreeMap;
use std::path::Path;

#[path = "resolve_upstream_drift.rs"]
mod drift;
#[path = "resolve_upstream_io.rs"]
mod input_output;
#[path = "resolve_upstream_latest.rs"]
mod latest;
#[path = "resolve_upstream_lock.rs"]
mod lock;
#[path = "resolve_upstream_plan.rs"]
mod plan;
#[path = "resolve_upstream_refresh.rs"]
mod refresh;
pub(super) use refresh::plan_refresh;
#[path = "resolve_upstream_context.rs"]
mod resolution_context;

pub use drift::path_fork_drift_lines;
use input_output::{
    content_file_bytes, local_content_for_refresh, should_materialize_empty_fork,
    write_content_files,
};
pub use latest::{
    apply_path_upstream_latest_constraints, plan_path_upstream_latest_constraints,
    PathUpstreamLatestConstraint,
};
use lock::ensure_locked_upstream_matches;
pub(super) use lock::lock_path_upstream;
pub use plan::{plan_path_upstream_conflicts, PathUpstreamConflict};
pub(super) use resolution_context::UpstreamResolutionContext;

pub fn apply_path_upstream_refreshes(
    project: &ResolvedProject,
    previous: Option<&Lockfile>,
    selected: Option<&str>,
    options: &ResolveOptions,
) -> PrayResult<bool> {
    Ok(apply_path_upstream_refreshes_with_report(project, previous, selected, options)?.changed)
}

#[derive(Default)]
pub struct PathUpstreamRefresh {
    pub changed: bool,
    pub line_merges: BTreeMap<String, Vec<String>>,
}

pub fn apply_path_upstream_refreshes_with_report(
    project: &ResolvedProject,
    previous: Option<&Lockfile>,
    selected: Option<&str>,
    options: &ResolveOptions,
) -> PrayResult<PathUpstreamRefresh> {
    let user_config = load_user_config()?;
    let git_sources = prepare_git_sources(
        &project.project_root,
        &project.manifest.sources,
        previous,
        options,
    )?;
    let host_sources =
        crate::resolve_host_sources::HostSourceSet::new(&project.project_root, options);
    let sources = source_map(&project.manifest.sources);
    let resolution_context = UpstreamResolutionContext::new(
        &project.project_root,
        &sources,
        &git_sources,
        &host_sources,
        &user_config,
        previous,
        options,
    );
    let mut report = PathUpstreamRefresh::default();
    for package in &project.packages {
        if selected.is_some_and(|name| name != package.declaration.name) {
            continue;
        }
        if apply_one_path_upstream(package, &resolution_context, &mut report)? {
            report.changed = true;
        }
    }
    Ok(report)
}

fn apply_one_path_upstream(
    package: &ResolvedPackage,
    resolution_context: &UpstreamResolutionContext<'_>,
    report: &mut PathUpstreamRefresh,
) -> PrayResult<bool> {
    let Some(new_upstream) = &package.upstream else {
        return Ok(false);
    };
    if package.declaration.path.is_none() {
        return Ok(false);
    }
    let local_content = local_content_for_refresh(&package.root, &package.spec)?;
    let old_upstream = resolution_context.lockfile.and_then(|lockfile| {
        lockfile
            .package
            .iter()
            .find(|entry| entry.name == package.declaration.name)
            .and_then(|entry| entry.upstream.clone())
    });
    if should_materialize_empty_fork(&local_content, &package.spec, old_upstream.is_some()) {
        return materialize_empty_path_fork(package, new_upstream, resolution_context);
    }
    let Some(old_upstream) = old_upstream else {
        return Ok(false);
    };
    if old_upstream.version == new_upstream.version
        && old_upstream.tree_hash == new_upstream.tree_hash
    {
        return Ok(false);
    }
    let old_package = resolution_context.resolve(
        &old_upstream.name,
        &format!("= {}", old_upstream.version),
        old_upstream.source.as_deref(),
    )?;
    let resolved_old = LockedUpstream {
        name: old_upstream.name.clone(),
        version: old_package.spec.version.clone(),
        source: old_upstream.source.clone(),
        tree_hash: old_package.tree_hash.clone(),
        artifact_hash: old_package.artifact_hash.clone(),
    };
    ensure_locked_upstream_matches(&old_upstream, &resolved_old)?;
    let new_package = resolution_context.resolve(
        &new_upstream.name,
        &format!("= {}", new_upstream.version),
        new_upstream.source.as_deref(),
    )?;
    let old_content = content_file_bytes(&old_package.root, &old_package.spec)?;
    let new_content = content_file_bytes(&new_package.root, &new_package.spec)?;
    let merged = match merge_file_trees(&old_content, &new_content, &local_content) {
        Ok(merged) => merged,
        Err(conflicts) => {
            return Err(PrayError::Resolution(upstream_merge_conflict_message(
                &package.declaration.name,
                &old_upstream.name,
                &old_upstream.version,
                &new_upstream.version,
                &conflicts
                    .iter()
                    .map(ContentConflict::describe)
                    .collect::<Vec<_>>(),
            )));
        }
    };
    let clean = is_clean_replica(&old_content, &local_content)
        && same_inputs(&package.spec, &old_package.spec);
    write_content_files(&package.root, &old_content, &merged.files)?;
    rewrite_fork_spec(
        &package.root,
        &package.spec,
        &new_package.spec,
        clean,
        merged.files.keys().cloned().collect(),
    )?;
    if !merged.line_merged.is_empty() {
        report
            .line_merges
            .insert(package.declaration.name.clone(), merged.line_merged);
    }
    Ok(true)
}

fn same_inputs(
    local: &crate::package_spec::PackageSpec,
    base: &crate::package_spec::PackageSpec,
) -> bool {
    local.types == base.types
        && local.inputs == base.inputs
        && (local.inputs.is_none() && local.types.is_none()
            || local.exports.len() == base.exports.len()
                && local.exports.iter().all(|(name, export)| {
                    base.exports
                        .get(name)
                        .is_some_and(|e| e.inputs == export.inputs)
                }))
}

fn materialize_empty_path_fork(
    package: &ResolvedPackage,
    new_upstream: &LockedUpstream,
    resolution_context: &UpstreamResolutionContext<'_>,
) -> PrayResult<bool> {
    let new_package = resolution_context.resolve(
        &new_upstream.name,
        &format!("= {}", new_upstream.version),
        new_upstream.source.as_deref(),
    )?;
    let new_content = content_file_bytes(&new_package.root, &new_package.spec)?;
    write_content_files(&package.root, &BTreeMap::new(), &new_content)?;
    rewrite_fork_spec(
        &package.root,
        &package.spec,
        &new_package.spec,
        true,
        new_content.keys().cloned().collect(),
    )?;
    Ok(true)
}

fn rewrite_fork_spec(
    package_root: &Path,
    local: &crate::package_spec::PackageSpec,
    new_upstream: &crate::package_spec::PackageSpec,
    clean: bool,
    merged_paths: Vec<String>,
) -> PrayResult<()> {
    let spec_path = find_prayspec_file(package_root)?;
    let updated = fork_spec_after_refresh(local, new_upstream, clean, &merged_paths);
    crate::transaction::write_file(&spec_path, render_package_spec(&updated))?;
    Ok(())
}

#[cfg(test)]
#[path = "resolve_upstream_tests.rs"]
mod tests;
