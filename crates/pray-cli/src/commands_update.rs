use crate::apply_report::{
    build_materialization_preview, print_materialization_report, MaterializationMode,
};
use crate::lockfile_ops::{build_lockfile, read_lock};
use crate::project_paths::{
    lockfile_path, manifest_path, resolve_project, resolve_project_with_options,
};
use crate::update_report::{
    merge_selected_package_update, print_constraint_blocked_packages, print_update_json_report,
    print_update_summary,
};
use pray_core::lockfile::{read_lockfile, write_lockfile};
use pray_core::manifest::{parse_manifest, read_manifest_text};
use pray_core::render::{
    layout_rendered_targets_with_previous_lockfile, render_project,
    write_rendered_targets_with_previous_lockfile,
};
use pray_core::resolve_context::ResolveOptions;
use pray_core::{PrayError, PrayResult};
use std::io::Write;

struct Update {
    package: Option<String>,
    json: bool,
    dry_run: bool,
    latest: bool,
    diff: bool,
    expect: Option<String>,
    before: String,
    after: String,
    lock: Option<String>,
}

pub(crate) fn update_command(
    package: Option<String>,
    major: bool,
    latest: bool,
    dry_run: bool,
    json: bool,
    diff: bool,
    expect: Option<String>,
) -> PrayResult<()> {
    if major && latest {
        return Err(PrayError::Unsupported(
            "use either --major or --latest, not both".to_string(),
        ));
    }
    if major {
        if package.is_none() {
            return Err(PrayError::Unsupported(
                "major updates require a package name".to_string(),
            ));
        }
        if dry_run {
            return Err(PrayError::Unsupported(
                "major updates are not supported with --dry-run".to_string(),
            ));
        }
    }
    if diff && json {
        return Err(PrayError::Unsupported(
            "--json is not supported with --diff".into(),
        ));
    }
    let before = read_manifest_text(&manifest_path())?;
    if let Some(name) = &package {
        if !parse_manifest(&before)?
            .packages
            .iter()
            .any(|entry| entry.name == *name)
        {
            return Err(PrayError::Manifest(format!("package {name} not found")));
        }
    }
    let request = Update {
        package,
        json,
        dry_run,
        latest: latest || major,
        diff,
        expect,
        after: before.clone(),
        before,
        lock: read_lock()?,
    };
    if request.latest {
        return latest::update_latest_command(request);
    }
    let mut options = update_resolve_options(request.package.as_deref());
    options.plan_path_upstreams = true;
    let project = resolve_project_with_options(&manifest_path(), &options)?;
    write_update(project, request, vec![], vec![])
}

#[path = "commands_update_latest.rs"]
mod latest;

fn update_resolve_options(package: Option<&str>) -> ResolveOptions {
    let mut options = ResolveOptions {
        refresh_source_revisions: true,
        refresh_git_upstreams: true,
        ignore_locked_versions: package.is_none(),
        ..ResolveOptions::default()
    };
    if let Some(package) = package {
        options.unlocked_packages.insert(package.to_owned());
    }
    options
}

fn write_update(
    project: pray_core::resolve::ResolvedProject,
    request: Update,
    manifest_constraint_updates: Vec<serde_json::Value>,
    upstream_constraint_updates: Vec<serde_json::Value>,
) -> PrayResult<()> {
    let Update {
        package,
        json,
        dry_run,
        diff,
        expect,
        before,
        after,
        lock,
        latest: _,
    } = request;
    if !json {
        crate::cli_output::progress("Preparing update...");
    }
    let previous_lockfile = lock
        .as_deref()
        .map(pray_core::lockfile::parse_lockfile)
        .transpose()?;
    let rendered = render_project(&project)?;
    let laid_out = layout_rendered_targets_with_previous_lockfile(
        &project,
        &rendered,
        previous_lockfile.as_ref(),
    )?;
    let updated_lockfile = build_lockfile(&project, &laid_out, previous_lockfile.as_ref())?;
    let merged_lockfile = match (previous_lockfile.as_ref(), package.as_deref()) {
        (Some(previous), Some(name)) => {
            merge_selected_package_update(previous, &updated_lockfile, name, &project)?
        }
        _ => updated_lockfile,
    };
    let preview = build_materialization_preview(
        &project,
        &laid_out,
        &merged_lockfile,
        &lockfile_path(),
        previous_lockfile.as_ref(),
    )?;
    let canonical = project
        .update_plan(
            &before,
            &after,
            lock.as_deref(),
            &merged_lockfile,
            package.as_deref(),
        )?
        .canonical_json();
    let digest = pray_core::hashing::sha256_hex(canonical.as_bytes());
    let id = &digest[..24];
    if let Some(expected) = expect.filter(|value| value != id) {
        return Err(PrayError::Integrity(format!(
            "update plan mismatch: expected {expected}, computed {id}"
        )));
    }
    if !dry_run {
        pray_core::resolve::confirm_git_source_revisions_materializable(&project)?;
    }
    if read_manifest_text(&project.manifest_path)? != before || read_lock()? != lock {
        return Err(PrayError::Integrity(
            "project changed during update. Run the preview again.".into(),
        ));
    }
    project.verify_update_inputs()?;
    if dry_run {
        if json {
            writeln!(
                std::io::stdout(),
                r#"{{"version":1,"plan_id":"{id}","plan":{canonical},"omitted_paths":0,"conflicts":false}}"#
            )?;
            return Ok(());
        }
        print_materialization_report(&preview, MaterializationMode::Plan);
        print_update_summary(
            previous_lockfile.as_ref(),
            &merged_lockfile,
            package.as_deref(),
            &project,
            "Remote update preview",
            Some(&preview),
        )?;
        print_constraint_blocked_packages(&project, "Remote update preview", false)?;
        if diff && !crate::cli_output::quiet() {
            write!(std::io::stdout(), "{}", project.update_diff())?;
        }
        writeln!(std::io::stdout(), "plan: {id}")?;
        return Ok(());
    }
    if !json {
        crate::cli_output::progress("Applying update...");
    }
    pray_core::resolve::apply_git_fork_changes(&project)?;
    write_rendered_targets_with_previous_lockfile(&project, &rendered, previous_lockfile.as_ref())?;
    #[cfg(test)]
    crate::commands_materialize::tests::after_write();
    if before != after {
        pray_core::transaction::replace_checked(
            &project.manifest_path,
            Some(before.as_bytes()),
            after.as_bytes(),
        )?;
    }
    let serialized = match (&previous_lockfile, &lock) {
        (Some(previous), Some(raw)) if merged_lockfile.equivalent_to(previous) => raw.clone(),
        _ => merged_lockfile.serialized()?,
    };
    pray_core::transaction::replace_checked(
        &lockfile_path(),
        lock.as_deref().map(str::as_bytes),
        serialized.as_bytes(),
    )?;
    project.verify_update_result()?;
    if read_manifest_text(&project.manifest_path)? != after
        || read_lock()?.as_ref() != Some(&serialized)
    {
        return Err(PrayError::Integrity(
            "project changed during update. Run the preview again.".into(),
        ));
    }
    if json {
        print_update_json_report(
            &manifest_constraint_updates,
            Some(&preview),
            previous_lockfile.as_ref(),
            &merged_lockfile,
            package.as_deref(),
            &project,
            &upstream_constraint_updates,
        )?;
    } else {
        print_materialization_report(&preview, MaterializationMode::Install);
        let reported = print_update_summary(
            previous_lockfile.as_ref(),
            &merged_lockfile,
            package.as_deref(),
            &project,
            "Update summary",
            Some(&preview),
        )?;
        print_constraint_blocked_packages(&project, "Update summary", !reported)?;
        for (name, paths) in pray_core::resolve::git_fork_line_merges(&project) {
            crate::update_summary::print_line_merges(name, paths);
        }
    }
    Ok(())
}

pub(crate) fn unlock_command(package: String) -> PrayResult<()> {
    let project = resolve_project(&manifest_path())?;
    if !project
        .manifest
        .packages
        .iter()
        .any(|declaration| declaration.name == package)
    {
        return Err(PrayError::Manifest(format!("package {package} not found")));
    }
    let previous_lockfile = read_lockfile(&lockfile_path())?;
    let mut options = ResolveOptions::default();
    options.unlocked_packages.insert(package.clone());
    let project = resolve_project_with_options(&manifest_path(), &options)?;
    pray_core::resolve::ensure_git_forks_imported(&project)?;
    let rendered = render_project(&project)?;
    let laid_out = layout_rendered_targets_with_previous_lockfile(
        &project,
        &rendered,
        Some(&previous_lockfile),
    )?;
    let updated_lockfile = build_lockfile(&project, &laid_out, Some(&previous_lockfile))?;
    let merged_lockfile =
        merge_selected_package_update(&previous_lockfile, &updated_lockfile, &package, &project)?;
    write_rendered_targets_with_previous_lockfile(&project, &rendered, Some(&previous_lockfile))?;
    write_lockfile(&lockfile_path(), &merged_lockfile)?;
    crate::cli_output::println_stdout(format!("Unlocked {package}"));
    Ok(())
}

#[path = "commands_update_remote.rs"]
mod remote;

pub(crate) use remote::{
    constraint_preview_options, preview_remote_updates, remote_preview_options,
};
