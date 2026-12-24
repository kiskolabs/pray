#![deny(clippy::print_stdout, clippy::print_stderr)]
mod apply_report;
mod archive_members;
mod auth_client;
mod auth_session_store;
mod cache_clean;
mod cli_output;
mod cli_parse;
mod cli_parse_auth;
mod cli_parse_packages;
mod cli_parse_remote;
mod cli_parse_search;
mod cli_release;
mod cli_upgrade;
mod cli_upgrade_cargo;
mod cli_upgrade_http;
mod command;
mod commands_analyze;
mod commands_doctor;
mod commands_init;
mod commands_init_prayer;
mod commands_init_prayer_manifest;
mod commands_inspect;
mod commands_inspect_dependencies;
mod commands_manifest_edit;
mod commands_materialize;
mod commands_package;
mod commands_search;
mod commands_update;
mod commands_upstream;
mod commands_verify;
mod completion;
mod confess;
mod help;
mod help_text;
mod invocation;
mod licenses;
mod lockfile_ops;
mod materialize;
mod project_paths;
mod publish;
mod publish_context;
mod publish_dest;
mod publish_integrity;
mod publish_plan;
mod publish_server;
mod publish_ssh;
mod publish_version;
mod registry_ops;
mod revision;
mod revision_backend;
#[cfg(feature = "auth")]
mod server;
#[cfg(feature = "auth")]
mod server_auth;
#[cfg(feature = "auth")]
mod server_auth_delivery;
#[cfg(feature = "auth")]
mod server_federation;
#[cfg(feature = "auth")]
mod server_html;
#[cfg(feature = "auth")]
mod server_http;
#[cfg(feature = "auth")]
mod server_listen;
#[cfg(feature = "auth")]
mod server_public_file;
#[cfg(feature = "auth")]
mod server_registry;
#[cfg(feature = "auth")]
mod server_rpc;
#[cfg(feature = "auth")]
mod server_static;
#[cfg(feature = "auth")]
mod server_stdio;
mod sync_command;
mod sync_peers;
#[cfg(feature = "auth")]
mod token_command;
mod transport_metadata;
mod trust_command;
mod update_report;
mod update_summary;
mod yank;

pub(crate) use command::Command;
pub(crate) use project_paths::{locked_package, lockfile_path, manifest_path, resolve_project};
pub(crate) use registry_ops::{
    current_signer, load_registry_index, load_registry_package_metadata, registry_artifact_path,
    registry_metadata_path, torrent_manifest_bytes, torrent_manifest_path, write_registry_index,
    write_registry_package_metadata,
};

use cli_parse::parse_command;
use commands_init::{init_command, prayer_init_command, repo_init_command};
use commands_inspect::{
    clean_command, explain_command, list_command, manifest_command, outdated_command, plan_command,
    tree_command,
};
use commands_manifest_edit::{add_command, remove_command};
use commands_materialize::{apply_command, install_command};
use commands_package::{format_command, login_command, package_command, vendor_command};
use commands_search::search_command;
use commands_update::{unlock_command, update_command};
use commands_verify::{drift_command, render_command, verify_command};
use completion::completion_command;
use confess::confess_command;
use help::maybe_print_help;
use pray_core::client_trust::prepare_ephemeral_home;
use pray_core::resolve_context::ResolveOptions;
use pray_core::{PrayError, PrayResult};
use std::fs;
use sync_command::sync_command;
#[cfg(feature = "auth")]
use token_command::run_token_command;
use yank::yank_command;

fn main() {
    let mut json_preview = false;
    let code = match invocation::arguments().and_then(|args| run(args, &mut json_preview)) {
        Ok(()) => 0,
        Err(error) => {
            update_report::print_command_error(&error, json_preview);
            error.exit_code()
        }
    };
    std::process::exit(code);
}

fn run(arguments: Vec<String>, json_preview: &mut bool) -> PrayResult<()> {
    let (flags, filtered) = cli_output::extract_global_flags(arguments);
    if flags.trust_global && !flags.trust_import {
        return Err(PrayError::Unsupported(
            "--global requires --trust on install, update, or refresh".into(),
        ));
    }
    let filtered = invocation::initialize(filtered)?;
    *json_preview = update_report::is_json_preview(&filtered);
    if flags.no_input {
        std::env::set_var("PRAY_NO_INPUT", "1");
    }
    if flags.trust_import {
        std::env::set_var("PRAY_TRUST_IMPORT", "1");
    }
    if flags.trust_global {
        std::env::set_var("PRAY_TRUST_GLOBAL", "1");
    }
    cli_output::configure(flags.quiet, flags.verbose);
    if let Some(()) = maybe_print_help(&filtered)? {
        return Ok(());
    }
    let ephemeral_home = if flags.ephemeral {
        Some(prepare_ephemeral_home()?)
    } else {
        None
    };
    let execute = |command| match command {
        Command::Analyze(args) => commands_analyze::analyze(args),
        Command::Manifest => manifest_command(),
        Command::Init { targets } => init_command(targets),
        Command::PrayerInit { name, directory } => prayer_init_command(name, directory),
        Command::RepoInit => repo_init_command(),
        Command::Add {
            name,
            constraint,
            path,
        } => add_command(name, constraint, path),
        Command::Remove { name } => remove_command(name),
        Command::Update {
            diff,
            expect,
            package,
            major,
            latest,
            dry_run,
            json,
        } => update_command(package, major, latest, dry_run, json, diff, expect),
        Command::Unlock { package } => unlock_command(package),
        Command::Install {
            import,
            locked,
            frozen,
            offline,
            strict,
        } => install_command(
            locked,
            frozen,
            ResolveOptions {
                offline,
                fail_on_yanked: strict,
                ..ResolveOptions::default()
            },
            import,
        )
        .map(|_| ()),
        Command::Plan { remote } => plan_command(remote),
        Command::Apply => apply_command(),
        Command::Render { check } => render_command(check),
        Command::Verify { strict } => verify_command(strict),
        Command::Drift { semantic } => drift_command(semantic),
        Command::Format => format_command(),
        Command::License => licenses::report(),
        Command::Package(mode) => package_command(mode),
        Command::Publish {
            mode,
            roots,
            servers,
            to,
            signing_key,
            resign,
            dry_run,
        } => publish::publish_command(roots, servers, to, signing_key, resign, dry_run, mode),
        Command::Yank {
            package,
            version,
            root,
            to,
            undo,
        } => yank_command(package, version, root, to, undo),
        #[cfg(feature = "auth")]
        Command::Token { arguments } => run_token_command(arguments),
        Command::Search {
            query,
            source,
            root,
            url,
        } => search_command(query, source, root, url),
        Command::Login {
            servers,
            email,
            credential_id,
            passkey_key,
            public_key,
            ssh_agent,
        } => login_command(
            servers,
            email,
            credential_id,
            passkey_key,
            public_key,
            ssh_agent,
        ),
        #[cfg(feature = "auth")]
        Command::Serve {
            root,
            to,
            host,
            port,
            stdio,
            allow_open_push,
        } => {
            let root = crate::publish_dest::optional_path_remote_root(to.as_deref(), &root)?;
            if stdio {
                server_stdio::run_stdio_server(root)
            } else {
                server_listen::run_server(root, host, port, allow_open_push)
            }
        }
        Command::Confess {
            package,
            from_lock,
            version,
            accepted,
            rejected,
            note,
            url,
        } => confess_command(package, from_lock, version, accepted, rejected, note, url),
        Command::List => list_command(),
        Command::Outdated { remote } => outdated_command(remote),
        Command::RecoverUpstream { package, from } => {
            commands_upstream::recover(&package, from.as_deref())
        }
        Command::Explain { package } => explain_command(package),
        Command::Vendor => vendor_command(),
        Command::Clean { unused } => clean_command(unused),
        Command::Doctor { migrate_git_cache } => commands_doctor::doctor_command(migrate_git_cache),
        Command::Tree => tree_command(),
        Command::Sync { root, peers } => sync_command(root, peers),
        Command::Trust { arguments } => trust_command::run_trust_command(arguments),
        Command::Upgrade => cli_upgrade::upgrade_command(),
        Command::Version => cli_release::version_command(),
        Command::Completion { shell } => completion_command(&shell),
    };

    let result = parse_command(filtered.clone())
        .and_then(|command| project_paths::run_project_command(command, execute));

    if result.is_ok() {
        cli_release::maybe_print_upgrade_notice(&filtered);
    }

    if let Some(home) = ephemeral_home {
        return result.and(fs::remove_dir_all(home).map_err(Into::into));
    }
    result
}

#[cfg(all(test, not(feature = "auth")))]
#[path = "slim_build_tests.rs"]
mod slim_build_tests;
