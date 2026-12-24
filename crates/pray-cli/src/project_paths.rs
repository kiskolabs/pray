use crate::invocation;
use pray_core::lockfile::Lockfile;
use pray_core::manifest::{parse_manifest, read_manifest_text};
use pray_core::resolve::{
    annotate_failed_git_refresh, resolution_may_benefit_from_git_source_refresh, ResolvedProject,
};
use pray_core::resolve_context::ResolveOptions;
use pray_core::{PrayError, PrayResult};
use std::io::Write;
use std::path::{Path, PathBuf};

pub(crate) fn manifest_path() -> PathBuf {
    invocation::manifest_path()
}

pub(crate) fn lockfile_path() -> PathBuf {
    invocation::lockfile_path()
}

pub(crate) fn workspace_root() -> PathBuf {
    invocation::project_root()
}

pub(crate) fn resolve_project_with_options(
    _manifest_path: &Path,
    options: &ResolveOptions,
) -> PrayResult<ResolvedProject> {
    invocation::resolve_current_project(options)
}

pub(crate) fn resolve_project(_manifest_path: &Path) -> PrayResult<ResolvedProject> {
    invocation::resolve_current_project(&ResolveOptions::default())
}

pub(crate) fn resolve_project_with_git_refresh_fallback(
    import: pray_core::resolve::GitImport,
    options: &ResolveOptions,
    allow_git_refresh_fallback: bool,
) -> PrayResult<ResolvedProject> {
    match invocation::resolve_with_import(options, import) {
        Ok(project) => Ok(project),
        Err(PrayError::Resolution(message))
            if allow_git_refresh_fallback
                && !options.offline
                && !options.refresh_source_revisions
                && resolution_may_benefit_from_git_source_refresh(&message) =>
        {
            let refreshed_options = ResolveOptions {
                refresh_source_revisions: true,
                ..options.clone()
            };
            match invocation::resolve_with_import(&refreshed_options, import) {
                Ok(project) => Ok(project),
                Err(error) => Err(annotate_failed_git_refresh(&lockfile_path(), error)),
            }
        }
        Err(error) => Err(error),
    }
}

pub(crate) fn load_manifest() -> PrayResult<pray_core::manifest::Manifest> {
    let text = read_manifest_text(&manifest_path())?;
    let manifest = parse_manifest(&text)?;
    for warning in manifest.deprecation_warnings() {
        let _ = writeln!(std::io::stderr(), "{warning}");
    }
    Ok(manifest)
}

pub(crate) fn default_output_for_target(target: &str) -> String {
    match target {
        "tool_a" => "INSTRUCTIONS".to_string(),
        "tool_b" => "TOOL_B".to_string(),
        other => other.to_uppercase(),
    }
}

pub(crate) fn locked_package<'a>(
    lockfile: &'a Lockfile,
    package: &pray_core::resolve::ResolvedPackage,
) -> Option<&'a pray_core::lockfile::LockedPackage> {
    lockfile.package.iter().find(|record| {
        record.name == package.declaration.name
            && record.source.as_deref() == package.declaration.source.as_deref()
    })
}

pub(crate) fn run_project_command<T>(
    command: crate::Command,
    execute: impl FnOnce(crate::Command) -> PrayResult<T>,
) -> PrayResult<T> {
    use crate::Command;
    let progress = match command {
        Command::Update { json: false, .. }
        | Command::Install { .. }
        | Command::Apply
        | Command::Plan { .. }
        | Command::Outdated { .. }
        | Command::Add { .. }
        | Command::Remove { .. }
        | Command::Unlock { .. }
        | Command::Render { .. } => true,
        Command::Update { json: true, .. } => false,
        _ => return run_transaction(command, execute),
    };
    pray_core::resolve::with_resolution_session(
        progress.then_some(crate::cli_output::resolution_progress),
        || run_transaction(command, execute),
    )
}

fn run_transaction<T>(
    command: crate::Command,
    execute: impl FnOnce(crate::Command) -> PrayResult<T>,
) -> PrayResult<T> {
    use crate::Command;
    match command {
        Command::Install { frozen: true, .. }
        | Command::Render { check: true }
        | Command::Update { dry_run: true, .. }
        | Command::License
        | Command::Verify { .. }
        | Command::Analyze(_)
        | Command::Drift { .. } => {
            pray_core::transaction::check(&invocation::project_root(), || execute(command))
        }
        Command::Install { .. }
        | Command::Apply
        | Command::Update { .. }
        | Command::Unlock { .. }
        | Command::Add { .. }
        | Command::Remove { .. }
        | Command::Render { .. } => crate::cli_output::after_commit(|| {
            pray_core::transaction::run(&invocation::project_root(), || execute(command))
        }),
        Command::Plan { .. } => {
            pray_core::transaction::run(&invocation::project_root(), || execute(command))
        }
        _ => execute(command),
    }
}
