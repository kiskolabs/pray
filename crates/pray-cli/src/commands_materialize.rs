use crate::apply_report::{
    build_materialization_preview, print_materialization_report, MaterializationMode,
    MaterializationPreview,
};
use crate::lockfile_ops::{
    build_lockfile, ensure_lockfile_current, ensure_rendered_outputs_current, read_lock,
};
use crate::project_paths::{
    lockfile_path, manifest_path, resolve_project_with_git_refresh_fallback,
};
use pray_core::manifest::read_manifest_text;
use pray_core::render::{
    layout_rendered_targets_with_previous_lockfile, render_project,
    write_rendered_targets_with_previous_lockfile,
};
use pray_core::resolve::ResolvedProject;
use pray_core::resolve_context::ResolveOptions;
use pray_core::{PrayError, PrayResult};

pub(crate) fn install_command(
    locked: bool,
    frozen: bool,
    resolve_options: ResolveOptions,
    silent_report: bool,
) -> PrayResult<Option<MaterializationPreview>> {
    let report_mode = if locked {
        None
    } else {
        Some(MaterializationMode::Install)
    };
    materialize_command(locked, frozen, report_mode, resolve_options, silent_report)
}

pub(crate) fn install_from_flags(
    locked: bool,
    frozen: bool,
    offline: bool,
    strict: bool,
    adopt: bool,
) -> PrayResult<()> {
    let options = ResolveOptions {
        offline,
        fail_on_yanked: strict,
        adopt_git_forks: adopt,
        ..ResolveOptions::default()
    };
    install_command(locked, frozen, options, false)?;
    Ok(())
}

pub(crate) fn apply_command() -> PrayResult<()> {
    materialize_command(
        false,
        false,
        Some(MaterializationMode::Apply),
        ResolveOptions::default(),
        false,
    )?;
    Ok(())
}

pub(crate) fn resolve_project_for_materialization(
    resolve_options: &ResolveOptions,
    locked: bool,
    frozen: bool,
) -> PrayResult<ResolvedProject> {
    resolve_project_with_git_refresh_fallback(&manifest_path(), resolve_options, !locked && !frozen)
}

pub(crate) fn materialize_command(
    locked: bool,
    frozen: bool,
    report_mode: Option<MaterializationMode>,
    resolve_options: ResolveOptions,
    silent_report: bool,
) -> PrayResult<Option<MaterializationPreview>> {
    let manifest = read_manifest_text(&manifest_path())?;
    let lock = read_lock()?;
    let lockfile_path = lockfile_path();
    let previous_lockfile = lock
        .as_deref()
        .map(pray_core::lockfile::parse_lockfile)
        .transpose()?;
    if locked && previous_lockfile.is_none() {
        return Err(PrayError::Verify(
            "missing Prayfile.lock; run pray install first".to_string(),
        ));
    }
    let mut project = resolve_project_for_materialization(&resolve_options, locked, frozen)?;
    if !locked && !frozen {
        if pray_core::resolve::apply_path_upstream_refreshes(
            &project,
            previous_lockfile.as_ref(),
            None,
            &resolve_options,
        )? {
            project = resolve_project_for_materialization(&resolve_options, locked, frozen)?;
        }
        pray_core::resolve::apply_git_fork_changes(&project)?;
    }
    let rendered = render_project(&project)?;
    let laid_out = layout_rendered_targets_with_previous_lockfile(
        &project,
        &rendered,
        previous_lockfile.as_ref(),
    )?;
    let write_outputs = || -> PrayResult<()> {
        write_rendered_targets_with_previous_lockfile(
            &project,
            &rendered,
            previous_lockfile.as_ref(),
        )?;
        #[cfg(test)]
        tests::after_write();
        if locked {
            project.verify_update_inputs()?;
        } else {
            project.verify_update_result()?;
        }
        if read_manifest_text(&project.manifest_path)? != manifest || read_lock()? != lock {
            return Err(PrayError::Integrity(
                "project changed during install. Run `pray plan` again.".into(),
            ));
        }
        Ok(())
    };
    if let Some(lockfile) = previous_lockfile.as_ref().filter(|_| locked) {
        if frozen {
            ensure_rendered_outputs_current(&project, &laid_out, Some(lockfile))?;
        }
        ensure_lockfile_current(&project, &laid_out, lockfile)?;
        if !frozen {
            write_outputs()?;
        }
        return Ok(None);
    }

    let lockfile = build_lockfile(&project, &laid_out, previous_lockfile.as_ref())?;
    let preview = if report_mode.is_some() {
        Some(build_materialization_preview(
            &project,
            &laid_out,
            &lockfile,
            &lockfile_path,
            previous_lockfile.as_ref(),
        )?)
    } else {
        None
    };
    write_outputs()?;
    if !previous_lockfile
        .as_ref()
        .is_some_and(|previous| lockfile.equivalent_to(previous))
    {
        pray_core::transaction::replace_checked(
            &lockfile_path,
            lock.as_deref().map(str::as_bytes),
            lockfile.serialized()?.as_bytes(),
        )?;
    }
    if !silent_report {
        if let (Some(preview), Some(mode)) = (&preview, report_mode) {
            print_materialization_report(preview, mode);
        }
    }
    Ok(preview)
}

#[cfg(test)]
#[path = "materialization_tests.rs"]
pub(crate) mod tests;
