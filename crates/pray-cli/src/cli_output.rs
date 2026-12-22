#[path = "cli_output_report.rs"]
mod report;
pub(crate) use report::{after_commit, data_line, status_line};

use pray_core::resolve::ResolutionProgress;
use std::env;
use std::io::{self, IsTerminal, Write};
use std::sync::atomic::{AtomicU32, Ordering};

static VERBOSE_LEVEL: AtomicU32 = AtomicU32::new(0);

pub(crate) struct GlobalFlags {
    pub ephemeral: bool,
    pub trust_import: bool,
    pub trust_global: bool,
    pub no_input: bool,
    pub quiet: bool,
    pub verbose: u32,
}

pub(crate) fn extract_global_flags(arguments: Vec<String>) -> (GlobalFlags, Vec<String>) {
    let mut flags = GlobalFlags {
        ephemeral: false,
        trust_import: false,
        trust_global: false,
        no_input: false,
        quiet: false,
        verbose: 0,
    };
    let mut filtered = Vec::new();
    let mut arguments = arguments.into_iter();
    let mut command_start = 0;
    while let Some(argument) = arguments.next() {
        match argument.as_str() {
            "--path" | "--file-path" | "--env" | "--environment"
                if filtered.len() == command_start =>
            {
                filtered.push(argument);
                filtered.extend(arguments.next());
                command_start = filtered.len();
            }
            "--rm" => flags.ephemeral = true,
            "--trust" => flags.trust_import = true,
            "--global" if !is_trust_list(&filtered[command_start..]) => {
                flags.trust_global = true;
            }
            "--no-input" => flags.no_input = true,
            "--quiet" | "-q" => flags.quiet = true,
            "--verbose" | "-v" => flags.verbose += 1,
            _ => filtered.push(argument),
        }
    }
    (flags, filtered)
}

fn is_trust_list(arguments: &[String]) -> bool {
    matches!(arguments, [command, subcommand, ..] if command == "trust" && subcommand == "list")
}

pub(crate) fn configure(quiet: bool, verbose: u32) {
    if quiet {
        env::set_var("PRAY_QUIET", "1");
    }
    VERBOSE_LEVEL.store(verbose, Ordering::Relaxed);
    if verbose > 0 {
        env::set_var("PRAY_VERBOSE", verbose.to_string());
    }
}

pub(crate) fn quiet() -> bool {
    env::var("PRAY_QUIET").ok().is_some_and(|value| {
        matches!(
            value.trim().to_ascii_lowercase().as_str(),
            "1" | "true" | "yes" | "on"
        )
    })
}

pub(crate) fn verbose() -> bool {
    VERBOSE_LEVEL.load(Ordering::Relaxed) > 0
        || env::var("PRAY_VERBOSE")
            .ok()
            .and_then(|value| value.parse::<u32>().ok())
            .is_some_and(|level| level > 0)
}

pub(crate) fn resolution_progress(event: ResolutionProgress) {
    progress(match event {
        ResolutionProgress::Resolving => "Resolving packages...",
        ResolutionProgress::CloningGitCatalog => "Cloning Git catalog...",
        ResolutionProgress::FetchingGitCatalog => "Fetching Git catalog...",
        ResolutionProgress::FetchingGitUpstream => "Fetching Git upstream...",
        ResolutionProgress::WaitingForGitCache => "Waiting for the Git cache lock...",
        _ => return,
    });
}

pub(crate) fn progress(message: &str) {
    if !quiet() && (verbose() || io::stderr().is_terminal()) {
        let _ = writeln!(io::stderr().lock(), "{message}");
    }
}

pub(crate) fn println_stdout(message: impl AsRef<str>) {
    if quiet() {
        return;
    }
    status_line(message.as_ref());
}

pub(crate) fn println_verbose(message: impl AsRef<str>) {
    if quiet() || !verbose() {
        return;
    }
    status_line(message.as_ref());
}

pub(crate) fn redact_destination_target(target: &str) -> String {
    let Some(scheme_end) = target.find("://") else {
        return target.to_string();
    };
    let after_scheme = &target[scheme_end + 3..];
    let Some(at) = after_scheme.find('@') else {
        return target.to_string();
    };
    format!(
        "{}***@{}",
        &target[..scheme_end + 3],
        &after_scheme[at + 1..]
    )
}

#[cfg(test)]
mod tests {
    use super::redact_destination_target;

    #[test]
    fn redact_destination_target_strips_userinfo() {
        assert_eq!(
            redact_destination_target("https://user:secret@example.test/reg"),
            "https://***@example.test/reg"
        );
        assert_eq!(redact_destination_target("/tmp/dist"), "/tmp/dist");
    }
}
