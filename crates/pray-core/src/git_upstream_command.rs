use crate::git_process::git_command;
use crate::PrayResult;
use std::path::Path;
use std::process::{Command, Stdio};

pub(crate) fn git_text(root: &Path, args: &[&str], local_only: bool) -> PrayResult<String> {
    let output = fork_git(root, local_only).args(args).output()?;
    if !output.status.success() {
        return Err(crate::resolve_git_command::command_error("git", output));
    }
    Ok(String::from_utf8_lossy(&output.stdout).trim().to_owned())
}

pub(crate) fn initialize_bare(path: &Path, object_id: &str) -> PrayResult<()> {
    let format = if object_id.len() == 64 {
        "sha256"
    } else {
        "sha1"
    };
    let destination = path
        .to_str()
        .ok_or_else(|| crate::PrayError::Integrity("Git cache path must be UTF-8".into()))?;
    git_text(
        path.parent().unwrap(),
        &[
            "init",
            "--bare",
            "--template=",
            &format!("--object-format={format}"),
            destination,
        ],
        true,
    )?;
    Ok(())
}

pub(crate) fn fork_git(root: &Path, local_only: bool) -> Command {
    let mut command = git_command(root);
    command
        .env("GIT_NO_LAZY_FETCH", "1")
        .env("GIT_NO_REPLACE_OBJECTS", "1")
        .env("GIT_TERMINAL_PROMPT", "0")
        .args(["-c", "protocol.ext.allow=never"])
        .stdin(Stdio::null());
    if local_only {
        command.env("GIT_ALLOW_PROTOCOL", "");
    }
    command
}
