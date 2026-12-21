use super::super::fork_changes::{Files, ForkChanges};
use super::super::git_fork::read_mapped_files;
use super::*;
use crate::package_spec::PackageSpec;
use crate::package_upstream::content_paths;

pub(in crate::resolve) fn plan_refresh(
    context: &UpstreamResolutionContext<'_>,
    root: &Path,
    spec_file: (&Path, &str),
    spec: &mut PackageSpec,
    pin: &LockedUpstream,
    selected: &ResolvedPackage,
) -> PrayResult<(Files, ForkChanges)> {
    let old = context
        .lockfile
        .and_then(|lock| lock.package.iter().find(|p| p.name == spec.name))
        .and_then(|p| p.upstream.as_ref());
    let paths = content_paths(&spec.files);
    // With no locked base, a populated fork can adopt the pin but cannot be rebased.
    let adopt = old.is_none() && !paths.is_empty();
    let new = if adopt {
        Files::new()
    } else {
        verified_content(selected, pin)?
    };
    let mut same_contract = true;
    let base = match old {
        Some(locked) if locked.version == pin.version => {
            ensure_locked_upstream_matches(locked, pin)?;
            new.clone()
        }
        Some(locked) => {
            let package = context.resolve(
                &locked.name,
                &format!("= {}", locked.version),
                locked.source.as_deref(),
            )?;
            same_contract = same_inputs(spec, &package.spec);
            verified_content(&package, locked)?
        }
        None => Files::new(),
    };
    let managed = paths
        .iter()
        .chain(base.keys())
        .chain(new.keys())
        .cloned()
        .collect();
    let local = read_mapped_files(root, &managed)?;
    let merged = merge_file_trees(&base, &new, &local).map_err(|conflicts| {
        PrayError::Resolution(upstream_merge_conflict_message(
            &spec.name,
            &pin.name,
            old.map_or("none", |p| &p.version),
            &pin.version,
            &conflicts
                .iter()
                .map(ContentConflict::describe)
                .collect::<Vec<_>>(),
        ))
    })?;
    let rewrite =
        !adopt && (old.is_none_or(|locked| locked.version != pin.version) || paths.is_empty());
    if rewrite {
        *spec = fork_spec_after_refresh(
            spec,
            &selected.spec,
            same_contract && is_clean_replica(&base, &local),
            &merged.files.keys().cloned().collect::<Vec<_>>(),
        );
        spec.validate_relative_paths()?;
    }
    let next = if rewrite
        || context
            .options
            .upstream_constraints
            .contains_key(&spec.name)
    {
        render_package_spec(spec)
    } else {
        spec_file.1.to_owned()
    };
    let changes = ForkChanges::new(spec_file, next, &base, &new, local, &merged);
    Ok((merged.files, changes))
}

fn verified_content(package: &ResolvedPackage, pin: &LockedUpstream) -> PrayResult<Files> {
    let mut files = crate::resolve_exports::load_package_file_bytes(&package.root, &package.spec)?;
    ensure_locked_upstream_matches(
        pin,
        &LockedUpstream {
            name: package.spec.name.clone(),
            version: package.spec.version.clone(),
            source: pin.source.clone(),
            tree_hash: PackageSpec::tree_hash_from_file_bytes(&files)?,
            artifact_hash: package.artifact_hash.clone(),
        },
    )?;
    files.retain(|name, _| !crate::package_upstream::is_identity_path(name));
    Ok(files)
}
