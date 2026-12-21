use super::*;

pub(super) fn collect_tree_files(
    project: &ResolvedProject,
    source_root: &Path,
    destination_root: &Path,
    relative_files: &[String],
    filters: (&[String], &[String]),
    origin: (&ResolvedPackage, &str),
    planned: &mut Vec<PlannedProvisionedFile>,
) -> PrayResult<()> {
    let (only, except) = filters;
    let (package, export) = origin;
    if package.fork_changes.is_none() && !source_root.is_dir() {
        return Err(PrayError::Render(format!(
            "folder source directory missing: {}",
            source_root.display()
        )));
    }

    if relative_files.is_empty() {
        return Err(PrayError::Render(format!(
            "no files listed in package manifest for {}",
            source_root.display()
        )));
    }

    let mut matched = false;
    for relative in relative_files {
        if !only.is_empty() && !only.iter().any(|entry| entry == relative) {
            continue;
        }
        if except.iter().any(|entry| entry == relative) {
            continue;
        }
        matched = true;
        let declaration = &package.declaration;
        if (!declaration.only.is_empty() && !declaration.only.contains(relative))
            || declaration.except.contains(relative)
        {
            continue;
        }
        let source = source_root.join(relative);
        let pending = pending_git_file(package, &source);
        if pending.is_none() && !source.is_file() {
            return Err(PrayError::Render(format!(
                "provisioned file missing: {}",
                source.display()
            )));
        }
        let destination = destination_root.join(relative);
        planned.push(PlannedProvisionedFile {
            path: relative_project_path(project, &destination),
            source,
            package: package.declaration.name.clone(),
            export: export.to_string(),
            pending,
        });
    }

    if !matched && only.is_empty() && except.is_empty() {
        return Err(PrayError::Render(format!(
            "no files listed in package manifest for {}",
            source_root.display()
        )));
    }

    Ok(())
}
