use crate::cli_parse_auth::parse_login_command;
#[cfg(feature = "auth")]
use crate::cli_parse_auth::parse_serve_command;
use crate::cli_parse_packages::{
    parse_add_command, parse_explain_command, parse_outdated_command, parse_plan_command,
    parse_remove_command, parse_unlock_command, parse_update_command,
};
use crate::cli_parse_remote::{
    parse_confess_command, parse_publish_command, parse_sync_command, parse_yank_command,
};
use crate::cli_parse_search::parse_search_command;
use crate::Command;
use pray_core::cli_suggest::unknown_command_message;
use pray_core::{PrayError, PrayResult};

pub(crate) fn parse_command(arguments: Vec<String>) -> PrayResult<Command> {
    let check = arguments.iter().any(|argument| argument == "--check");
    let strict = arguments.iter().any(|argument| argument == "--strict");
    let semantic = arguments.iter().any(|argument| argument == "--semantic");
    let mut iter = arguments.into_iter();
    let command = iter
        .next()
        .ok_or_else(|| PrayError::Usage("pray requires a command; run pray --help".to_string()))?;
    if command != "install" && iter.as_slice().iter().any(|arg| arg == "--adopt") {
        return Err(PrayError::Usage("--adopt is only valid for install".into()));
    }
    match command.as_str() {
        "analyze" => Ok(Command::Analyze(iter.collect())),
        "manifest" => Ok(Command::Manifest),
        "init" => {
            let mut targets = Vec::new();
            while let Some(argument) = iter.next() {
                if argument == "--targets" {
                    if let Some(value) = iter.next() {
                        targets = value
                            .split(',')
                            .map(|entry| entry.trim().to_string())
                            .filter(|entry| !entry.is_empty())
                            .collect();
                    }
                }
            }
            Ok(Command::Init { targets })
        }
        "prayer" => parse_prayer_init_command(iter),
        "repo" => parse_namespaced_init_command("repo", iter, Command::RepoInit),
        "install" => {
            use pray_core::resolve::GitImport;
            let mut import = GitImport::Standard;
            let mut locked = false;
            let mut frozen = false;
            let mut offline = false;
            let mut strict = false;
            for argument in iter {
                match argument.as_str() {
                    "--adopt" => import = GitImport::Adopt,
                    "--locked" => locked = true,
                    "--frozen" => {
                        locked = true;
                        frozen = true;
                    }
                    "--offline" => offline = true,
                    "--strict" => strict = true,
                    other if other.starts_with("--") => {
                        return Err(PrayError::Unsupported(format!(
                            "unknown install flag: {other}"
                        )))
                    }
                    other => {
                        return Err(PrayError::Unsupported(format!(
                            "unexpected install argument: {other}"
                        )))
                    }
                }
            }
            if locked && import == GitImport::Adopt {
                return Err(PrayError::Usage(
                    "--adopt cannot be combined with --locked or --frozen".into(),
                ));
            }
            Ok(Command::Install {
                import,
                locked,
                frozen,
                offline,
                strict,
            })
        }
        "add" => parse_add_command(iter),
        "remove" => parse_remove_command(iter),
        "update" => parse_update_command(iter),
        "unlock" => parse_unlock_command(iter),
        "render" => Ok(Command::Render { check }),
        "plan" => parse_plan_command(iter),
        "apply" => Ok(Command::Apply),
        "verify" => Ok(Command::Verify { strict }),
        "drift" => Ok(Command::Drift { semantic }),
        "format" | "fmt" => Ok(Command::Format),
        "license" if iter.len() == 0 => Ok(Command::License),
        "license" => Err(PrayError::Usage("Usage: pray license".into())),
        "package" => {
            let mut mode = crate::licenses::ReleaseMode::default();
            for arg in iter {
                crate::licenses::release_flag(&mut mode, &arg)?;
            }
            Ok(Command::Package(mode))
        }
        "publish" => parse_publish_command(iter),
        "yank" => parse_yank_command(iter),
        "search" => parse_search_command(iter),
        #[cfg(feature = "auth")]
        "token" => Ok(Command::Token {
            arguments: iter.collect(),
        }),
        #[cfg(not(feature = "auth"))]
        "token" => Err(PrayError::Usage("unknown command: token".to_string())),
        "login" => parse_login_command(iter),
        #[cfg(feature = "auth")]
        "serve" => parse_serve_command(iter),
        #[cfg(not(feature = "auth"))]
        "serve" => Err(PrayError::Usage("unknown command: serve".to_string())),
        "confess" => parse_confess_command(iter),
        "list" => Ok(Command::List),
        "outdated" => parse_outdated_command(iter),
        "upstream" => crate::commands_upstream::parse_recover(iter),
        "explain" => parse_explain_command(iter),
        "vendor" => Ok(Command::Vendor),
        "clean" => parse_clean_command(iter),
        "doctor" => parse_doctor_command(iter),
        "tree" => Ok(Command::Tree),
        "sync" => parse_sync_command(iter),
        "trust" => {
            let arguments: Vec<String> = iter.collect();
            Ok(Command::Trust { arguments })
        }
        "upgrade" => Ok(Command::Upgrade),
        "version" | "-V" | "--version" => Ok(Command::Version),
        "completion" => parse_completion_command(iter),
        other => Err(PrayError::Usage(unknown_command_message(other))),
    }
}

fn parse_clean_command(mut arguments: std::vec::IntoIter<String>) -> PrayResult<Command> {
    match arguments.next() {
        None => Ok(Command::Clean { unused: false }),
        Some(argument) if argument == "--unused" && arguments.next().is_none() => {
            Ok(Command::Clean { unused: true })
        }
        Some(argument) if argument.starts_with("--") => Err(PrayError::Unsupported(format!(
            "unknown clean flag: {argument}"
        ))),
        Some(argument) => Err(PrayError::Unsupported(format!(
            "unexpected clean argument: {argument}"
        ))),
    }
}

fn parse_doctor_command(mut arguments: std::vec::IntoIter<String>) -> PrayResult<Command> {
    match arguments.next() {
        None => Ok(Command::Doctor {
            migrate_git_cache: false,
        }),
        Some(argument) if argument == "--migrate-git-cache" && arguments.next().is_none() => {
            Ok(Command::Doctor {
                migrate_git_cache: true,
            })
        }
        Some(argument) if argument.starts_with("--") => Err(PrayError::Unsupported(format!(
            "unknown doctor flag: {argument}"
        ))),
        Some(argument) => Err(PrayError::Unsupported(format!(
            "unexpected doctor argument: {argument}"
        ))),
    }
}

fn parse_completion_command(mut arguments: std::vec::IntoIter<String>) -> PrayResult<Command> {
    let shell = arguments.next().ok_or_else(|| {
        PrayError::Usage("completion requires bash, zsh, or fish\nSee 'pray --help'.".to_string())
    })?;
    if arguments.next().is_some() {
        return Err(PrayError::Usage(
            "completion accepts one shell argument: bash, zsh, or fish\nSee 'pray --help'."
                .to_string(),
        ));
    }
    match shell.as_str() {
        "bash" | "zsh" | "fish" => Ok(Command::Completion { shell }),
        _ => Err(PrayError::Usage(
            "completion requires bash, zsh, or fish\nSee 'pray --help'.".to_string(),
        )),
    }
}

fn parse_prayer_init_command(mut arguments: std::vec::IntoIter<String>) -> PrayResult<Command> {
    match arguments.next() {
        Some(subcommand) if subcommand == "init" => {
            let mut name = None;
            let mut directory = None;
            while let Some(argument) = arguments.next() {
                if argument == "--path" {
                    let value = arguments.next().ok_or_else(|| {
                        PrayError::Usage("--path requires a directory".to_string())
                    })?;
                    if value.starts_with('-') {
                        return Err(PrayError::Usage("--path requires a directory".to_string()));
                    }
                    directory = Some(value);
                } else if argument.starts_with('-') {
                    return Err(PrayError::Unsupported(format!(
                        "unexpected prayer argument: {argument}"
                    )));
                } else if name.is_none() {
                    name = Some(argument);
                } else {
                    return Err(PrayError::Unsupported(format!(
                        "unexpected prayer argument: {argument}"
                    )));
                }
            }
            Ok(Command::PrayerInit { name, directory })
        }
        Some(other) => Err(PrayError::Unsupported(format!(
            "unknown prayer command: {other}"
        ))),
        None => Err(PrayError::Unsupported("prayer requires init".to_string())),
    }
}

fn parse_namespaced_init_command(
    namespace: &str,
    mut arguments: std::vec::IntoIter<String>,
    command: Command,
) -> PrayResult<Command> {
    match arguments.next() {
        Some(subcommand) if subcommand == "init" => {
            if let Some(argument) = arguments.next() {
                return Err(PrayError::Unsupported(format!(
                    "unexpected {namespace} argument: {argument}"
                )));
            }
            Ok(command)
        }
        Some(other) => Err(PrayError::Unsupported(format!(
            "unknown {namespace} command: {other}"
        ))),
        None => Err(PrayError::Unsupported(format!("{namespace} requires init"))),
    }
}
