use pray_core::lockfile::{lockfiles_equivalent, Lockfile};
use pray_core::{PrayError, PrayResult};
use std::fs;

pub(crate) fn build_lockfile(
    project: &pray_core::resolve::ResolvedProject,
    rendered: &[pray_core::render::RenderedTarget],
    previous: Option<&Lockfile>,
) -> PrayResult<Lockfile> {
    let mut lockfile = pray_core::lockfile::build_lockfile(
        project.lockfile_hash()?,
        project.environment.clone(),
        &project.project_root,
        &project.manifest.sources,
        &project.manifest.targets,
        rendered,
        &project.packages,
        &project.source_revisions,
        &project.source_host_keys,
    );
    lockfile.provisioned = pray_core::render::provisioned_lock_records(project)?;
    if let Some(previous) = previous {
        retain_cache_locations(previous, &mut lockfile);
    }
    Ok(lockfile.canonicalized())
}

pub(crate) fn ensure_lockfile_current(
    project: &pray_core::resolve::ResolvedProject,
    rendered: &[pray_core::render::RenderedTarget],
    existing: &Lockfile,
) -> PrayResult<()> {
    let current = build_lockfile(project, rendered, Some(existing))?;
    if !lockfiles_equivalent(&current, existing) {
        return Err(PrayError::Verify(
            "lockfile needs update; rerun pray install to refresh Prayfile.lock".to_string(),
        ));
    }
    Ok(())
}

pub(crate) fn ensure_rendered_outputs_current(
    project: &pray_core::resolve::ResolvedProject,
    laid_out: &[pray_core::render::RenderedTarget],
    previous: Option<&Lockfile>,
) -> PrayResult<()> {
    use pray_core::render::{provisioned_destination_statuses, ProvisionedDestinationStatus};
    for (file, status) in provisioned_destination_statuses(project, previous)? {
        if status != ProvisionedDestinationStatus::Unchanged {
            return Err(PrayError::Render(format!(
                "Provisioned file `{}` is missing or stale. Run `pray plan` to inspect the change.",
                file.path.display()
            )));
        }
    }
    for target in laid_out {
        let path = project.project_root.join(&target.path);
        let on_disk = fs::read_to_string(&path).map_err(PrayError::from)?;
        if on_disk != target.content {
            return Err(PrayError::Render(format!(
                "{} is stale; rerun pray install to regenerate it or pray plan to inspect the diff",
                path.display()
            )));
        }
    }
    Ok(())
}

pub(crate) fn read_lock() -> PrayResult<Option<String>> {
    match pray_core::render::read_destination_text(&crate::lockfile_path()) {
        Ok(text) => Ok(Some(text)),
        Err(PrayError::Io(error)) if error.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(error) => Err(error),
    }
}

// The cache directory includes the catalog revision. Carry the locator
// only in the lock, after independently resolving and verifying the bytes.
fn retain_cache_locations(previous: &Lockfile, current: &mut Lockfile) {
    let old: std::collections::HashMap<_, _> =
        previous.package.iter().map(|p| (&p.name, p)).collect();
    let catalogs: std::collections::HashSet<_> = current
        .source
        .iter()
        .filter(|source| {
            source.kind == "git"
                && source.revision.is_some()
                && previous.source.iter().any(|old| {
                    old.name == source.name && old.kind == source.kind && old.url == source.url
                })
        })
        .map(|source| source.name.as_str())
        .collect();
    for package in &mut current.package {
        let Some(prior) = old.get(&package.name) else {
            continue;
        };
        let source = package.source.as_deref().or_else(|| {
            if current.source.len() == 1 {
                Some(current.source[0].name.as_str())
            } else {
                package.name.split_once('/').map(|(name, _)| name)
            }
        });
        if !source.is_some_and(|name| catalogs.contains(name)) {
            continue;
        }
        let Some((prefix, suffix)) = prior.path.rsplit_once('/') else {
            continue;
        };
        if prior.path == package.path
            || !prefix.starts_with("./.pray/cache/registry/")
            || suffix.len() != 16
            || !suffix.bytes().all(|c| c.is_ascii_hexdigit())
            || package.path.rsplit_once('/').map(|(dir, _)| dir) != Some(prefix)
            || prior.artifact != format!("path:{}", prior.path)
            || package.artifact != format!("path:{}", package.path)
        {
            continue;
        }
        let mut candidate = package.clone();
        candidate.path.clone_from(&prior.path);
        candidate.artifact.clone_from(&prior.artifact);
        if &candidate == *prior {
            *package = candidate;
        }
    }
}
