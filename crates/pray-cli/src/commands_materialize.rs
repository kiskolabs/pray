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
use pray_core::resolve::GitImport;
use pray_core::resolve_context::ResolveOptions;
use pray_core::{PrayError, PrayResult};

pub(crate) fn install_command(
    locked: bool,
    frozen: bool,
    resolve_options: ResolveOptions,
    import: GitImport,
) -> PrayResult<Option<MaterializationPreview>> {
    let report_mode = if locked {
        None
    } else {
        Some(MaterializationMode::Install)
    };
    materialize_command(locked, frozen, report_mode, resolve_options, import, true)
}

pub(crate) fn apply_command() -> PrayResult<()> {
    materialize_command(
        false,
        false,
        Some(MaterializationMode::Apply),
        ResolveOptions::default(),
        GitImport::Standard,
        false,
    )?;
    Ok(())
}

pub(crate) fn materialize_command(
    locked: bool,
    frozen: bool,
    report_mode: Option<MaterializationMode>,
    resolve_options: ResolveOptions,
    import: GitImport,
    repair_legacy: bool,
) -> PrayResult<Option<MaterializationPreview>> {
    let manifest = read_manifest_text(&manifest_path())?;
    let mut lock = read_lock()?;
    let repairing = repair_legacy
        && !locked
        && !frozen
        && import == GitImport::Standard
        && restore_source(&manifest, &mut lock)?;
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
    let mut project =
        resolve_project_with_git_refresh_fallback(import, &resolve_options, !locked && !frozen)?;
    crate::licenses::preview(&project)?;
    if !locked && !frozen {
        if pray_core::resolve::apply_path_upstream_refreshes(
            &project,
            previous_lockfile.as_ref(),
            None,
            &resolve_options,
        )? {
            project = resolve_project_with_git_refresh_fallback(
                import,
                &resolve_options,
                !locked && !frozen,
            )?;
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
    if repairing
        && previous_lockfile
            .as_ref()
            .is_none_or(|old| old.canonicalized().package != lockfile.package)
    {
        return Err(PrayError::Verify(
            "legacy repair would change package pins".into(),
        ));
    }
    let mut preview = if report_mode.is_some() {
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
    if let Some(report) = preview.as_mut().filter(|_| repairing) {
        report.lockfile = crate::apply_report::LockfileChange::Updated;
    }
    write_outputs()?;
    if repairing
        || !previous_lockfile
            .as_ref()
            .is_some_and(|previous| lockfile.equivalent_to(previous))
    {
        pray_core::transaction::replace_checked(
            &lockfile_path,
            lock.as_deref().map(str::as_bytes),
            lockfile.serialized()?.as_bytes(),
        )?;
    }
    if let (Some(preview), Some(mode)) = (&preview, report_mode) {
        print_materialization_report(preview, mode);
    }
    Ok(preview)
}

// The resolver reads the lock again. Journal the complete candidate so any
// later failure, including changed pins, restores the exact original bytes.
fn restore_source(manifest: &str, lock: &mut Option<String>) -> PrayResult<bool> {
    use pray_core::lockfile::parse_lockfile;
    let Some(text) = lock.as_ref().filter(|s| s.contains("pray 1.27.0")) else {
        return Ok(false);
    };
    if parse_lockfile(text).is_ok() {
        return Ok(false);
    }
    let candidate = format!("source = []\n{text}");
    let Ok(old) = parse_lockfile(&candidate) else {
        return Ok(false);
    };
    let recipe = pray_core::manifest::parse_manifest(manifest)?;
    if old.generated_by != "pray 1.27.0"
        || old.prayfile_lock != "1"
        || old.spec != "0.1"
        || !recipe.sources.is_empty()
        || recipe.packages.is_empty()
        || recipe
            .packages
            .iter()
            .any(|p| p.path.is_none() || p.git.is_some() || p.source.is_some())
        || old.package.is_empty()
        || old.package.iter().any(|p| {
            p.source.is_some()
                || p.upstream.is_some()
                || p.git_upstream.is_some()
                || p.artifact != format!("path:{}", p.path)
        })
    {
        return Ok(false);
    }
    pray_core::transaction::replace_checked(
        &lockfile_path(),
        Some(text.as_bytes()),
        candidate.as_bytes(),
    )?;
    *lock = Some(candidate);
    Ok(true)
}

#[cfg(test)]
#[path = "materialization_tests.rs"]
pub(crate) mod tests;
