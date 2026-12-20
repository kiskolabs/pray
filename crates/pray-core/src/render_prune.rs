use super::*;

pub fn dropped_provisioned_paths(
    project: &ResolvedProject,
    previous: &Lockfile,
    current: &Lockfile,
) -> PrayResult<Vec<String>> {
    let planned = current
        .provisioned
        .iter()
        .map(|record| record.path.clone())
        .collect();
    let mut paths = Vec::new();
    visit_dropped_leaves(project, previous, &planned, |path, _, _| {
        paths.push(path.to_owned());
        Ok(())
    })?;
    Ok(paths)
}

pub(super) fn visit_dropped_leaves(
    project: &ResolvedProject,
    previous: &Lockfile,
    planned_paths: &BTreeSet<String>,
    mut visit: impl FnMut(&str, &Path, &[u8]) -> PrayResult<()>,
) -> PrayResult<()> {
    for record in &previous.provisioned {
        if planned_paths.contains(&record.path) {
            continue;
        }
        let relative = validate_destination_path(&record.path)?;
        ensure_safe_destination_ancestors(
            &project.project_root,
            relative.as_path(),
            relative.as_str(),
        )?;
        let destination = relative.join_root(&project.project_root);
        match destination_kind(&destination)? {
            DestinationKind::Regular => {
                let on_disk = read_regular_bytes(&destination, &record.path)?;
                if sha256_prefixed(&on_disk) == record.content_hash {
                    ensure_safe_destination_ancestors(
                        &project.project_root,
                        relative.as_path(),
                        relative.as_str(),
                    )?;
                    visit(&record.path, &destination, &on_disk)?;
                }
            }
            DestinationKind::Missing | DestinationKind::Symlink | DestinationKind::Other => {}
        }
    }
    Ok(())
}
