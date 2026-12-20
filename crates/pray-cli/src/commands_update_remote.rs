use super::*;

pub(crate) fn constraint_preview_options() -> ResolveOptions {
    ResolveOptions {
        refresh_source_revisions: true,
        ignore_locked_versions: true,
        ..ResolveOptions::default()
    }
}

pub(crate) fn remote_preview_options() -> ResolveOptions {
    ResolveOptions {
        refresh_git_upstreams: true,
        ..constraint_preview_options()
    }
}

pub(crate) fn preview_remote_updates(selected_package: Option<&str>, json: bool) -> PrayResult<()> {
    if json {
        return Err(PrayError::Unsupported(
            "--json is not supported with --dry-run".to_string(),
        ));
    }
    let previous_lockfile = read_lockfile(&lockfile_path()).ok();
    let options = match selected_package {
        Some(name) => update_resolve_options(Some(name)),
        None => remote_preview_options(),
    };
    let project = resolve_project_with_options(&manifest_path(), &options)?;
    latest::report_path_upstream_would_conflicts(
        &project,
        previous_lockfile.as_ref(),
        selected_package,
        &options,
    )?;
    let rendered = render_project(&project)?;
    let laid_out = layout_rendered_targets_with_previous_lockfile(
        &project,
        &rendered,
        previous_lockfile.as_ref(),
    )?;
    let updated_lockfile = build_lockfile(&project, &laid_out, previous_lockfile.as_ref())?;
    print_remote_summary(
        previous_lockfile.as_ref(),
        &updated_lockfile,
        selected_package,
        &project,
    )
}

pub(super) fn print_remote_summary(
    previous_lockfile: Option<&pray_core::lockfile::Lockfile>,
    updated_lockfile: &pray_core::lockfile::Lockfile,
    selected_package: Option<&str>,
    project: &pray_core::resolve::ResolvedProject,
) -> PrayResult<()> {
    if print_update_summary(
        previous_lockfile,
        updated_lockfile,
        selected_package,
        project,
        "Remote update preview",
        None,
    )? {
        print_constraint_blocked_packages(project, "Remote update preview", false)?;
        return Ok(());
    }
    if print_constraint_blocked_packages(project, "Outdated packages", true)? {
        return Ok(());
    }
    crate::cli_output::println_stdout("Outdated packages");
    crate::cli_output::println_stdout("All packages up to date");
    Ok(())
}
