use crate::{invocation, project_paths, Command};
use pray_core::{PrayError, PrayResult};
use std::path::Path;

pub(crate) fn parse_recover(mut arguments: impl Iterator<Item = String>) -> PrayResult<Command> {
    let usage = || PrayError::Usage("Usage: pray upstream recover <package> [--from PATH]".into());
    if arguments.next().as_deref() != Some("recover") {
        return Err(usage());
    }
    let package = arguments
        .next()
        .filter(|name| !name.starts_with('-'))
        .ok_or_else(usage)?;
    let from = match arguments.next().as_deref() {
        None => None,
        Some("--from") => Some(arguments.next().ok_or_else(usage)?.into()),
        _ => return Err(usage()),
    };
    if arguments.next().is_some() {
        return Err(usage());
    }
    Ok(Command::RecoverUpstream { package, from })
}

pub(crate) fn recover(package: &str, from: Option<&Path>) -> PrayResult<()> {
    let manifest = project_paths::load_manifest()?;
    let lockfile = pray_core::lockfile::read_lockfile(&project_paths::lockfile_path())?;
    pray_core::resolve::recover_git_fork(
        &invocation::project_root(),
        &manifest,
        &lockfile,
        package,
        from,
    )?;
    crate::cli_output::println_stdout(format!("Recovered locked Git base for {package}"));
    Ok(())
}
