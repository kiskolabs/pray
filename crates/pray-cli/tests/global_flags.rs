use std::fs;
use std::path::Path;
use std::process::{Command, Output};
use std::sync::atomic::{AtomicUsize, Ordering};

static SEQUENCE: AtomicUsize = AtomicUsize::new(0);
use std::time::{SystemTime, UNIX_EPOCH};

fn with_workspace(check: impl FnOnce(&Path) + std::panic::UnwindSafe) {
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let workspace = std::env::temp_dir().join(format!(
        "pray-global-flags-{stamp}-{}",
        SEQUENCE.fetch_add(1, Ordering::Relaxed)
    ));
    for directory in ["tmp", "persistent/trust/allowed_signers", "override"] {
        fs::create_dir_all(workspace.join(directory)).unwrap();
    }
    let result = std::panic::catch_unwind(|| check(&workspace));
    fs::remove_dir_all(&workspace).unwrap();
    if let Err(error) = result {
        std::panic::resume_unwind(error);
    }
}

fn pray(workspace: &Path) -> Command {
    let mut command = Command::new(env!("CARGO_BIN_EXE_pray"));
    command
        .current_dir(workspace)
        .env("TMPDIR", workspace.join("tmp"))
        .env("PRAY_USER_HOME", workspace.join("persistent"))
        .env("PRAY_HOME", workspace.join("override"))
        .env("PRAY_NO_VERSION_CHECK", "1")
        .env_remove("PRAY_TRUST_IMPORT")
        .env_remove("PRAY_TRUST_GLOBAL");
    command
}

fn assert_success(output: &Output) {
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
}

#[test]
fn rm_uses_copied_trust_state_and_cleans_up() {
    with_workspace(|workspace| {
        let policy = workspace.join("persistent/trust.toml");
        fs::write(
            &policy,
            "[default]\nallowed_signing_keys = ['FIXTURE-KEY']\n",
        )
        .unwrap();
        let plain = pray(workspace).args(["trust", "show"]).output().unwrap();
        assert_success(&plain);
        let ephemeral = pray(workspace)
            .args(["--rm", "trust", "show"])
            .output()
            .unwrap();
        assert_success(&ephemeral);
        assert!(String::from_utf8_lossy(&ephemeral.stdout).contains("FIXTURE-KEY"));
        assert_ne!(plain.stdout, ephemeral.stdout);
        let changed = pray(workspace)
            .args(["trust", "add-key", "TEMP-KEY", "--rm"])
            .output()
            .unwrap();
        assert_success(&changed);
        assert!(!fs::read_to_string(policy).unwrap().contains("TEMP-KEY"));
        assert!(!workspace.join("override/trust.toml").exists());
        assert_eq!(fs::read_dir(workspace.join("tmp")).unwrap().count(), 0);
    });
}

#[test]
fn global_requires_trust_and_preserves_trust_list_scope() {
    with_workspace(|workspace| {
        let invalid = pray(workspace)
            .args(["--rm", "--global", "version"])
            .output()
            .unwrap();
        assert!(!invalid.status.success());
        assert!(String::from_utf8_lossy(&invalid.stderr).contains("--global requires --trust"));
        assert_eq!(fs::read_dir(workspace.join("tmp")).unwrap().count(), 0);
        let list = pray(workspace)
            .args(["trust", "list", "--global"])
            .output()
            .unwrap();
        assert_success(&list);
    });
}

#[cfg(unix)]
#[test]
fn git_receives_trust_flags_and_private_ephemeral_home() {
    use std::os::unix::fs::PermissionsExt;

    with_workspace(|workspace| {
        fs::write(
            workspace.join("persistent/trust/allowed_signers/sample"),
            "signers\n",
        )
        .unwrap();
        fs::write(
            workspace.join("Prayfile"),
            r#"
prayfile "1"
source "dist", "git+ssh://pray-git.f1a7c92e/fixture.git"
pray "sample/base", "~> 1.0", source: "dist"
"#,
        )
        .unwrap();
        let git = workspace.join("git");
        fs::write(
            &git,
            r#"#!/bin/sh
if test -f "$PRAY_HOME/trust/allowed_signers/sample"; then
  printf '%s:%s:%s\n' "$PRAY_TRUST_IMPORT" "$PRAY_TRUST_GLOBAL" "$PRAY_HOME" > "$PRAY_TEST_OBSERVED"
fi
exit 1
"#,
        )
        .unwrap();
        fs::set_permissions(&git, fs::Permissions::from_mode(0o700)).unwrap();
        let observed = workspace.join("observed");
        let output = pray(workspace)
            .args(["--rm", "--trust", "install", "--global"])
            .env("GIT_SSH_COMMAND", &git)
            .env_remove("PRAY_CACHE")
            .env("PRAY_TEST_OBSERVED", &observed)
            .output()
            .unwrap();
        assert!(!output.status.success());
        let observed = fs::read_to_string(observed)
            .unwrap_or_else(|error| panic!("{error}: {}", String::from_utf8_lossy(&output.stderr)));
        let home = observed.trim().strip_prefix("1:1:").expect(&observed);
        assert!(Path::new(home).starts_with(workspace.join("tmp")));
        assert!(!Path::new(home).exists());
    });
}

#[cfg(unix)]
#[test]
fn rm_copies_existing_trust_policy_from_a_symbolic_link() {
    with_workspace(|workspace| {
        let policy = workspace.join("configured-trust.toml");
        fs::write(
            &policy,
            "[default]\nallowed_signing_keys = ['LINKED-KEY']\n",
        )
        .unwrap();
        std::os::unix::fs::symlink(&policy, workspace.join("persistent/trust.toml")).unwrap();

        let output = pray(workspace)
            .args(["--rm", "trust", "show"])
            .output()
            .unwrap();
        assert_success(&output);
        assert!(String::from_utf8_lossy(&output.stdout).contains("LINKED-KEY"));
        assert_eq!(fs::read_dir(workspace.join("tmp")).unwrap().count(), 0);
    });
}

#[cfg(unix)]
#[test]
fn rm_cleans_up_after_invalid_trust_state() {
    with_workspace(|workspace| {
        std::os::unix::fs::symlink(
            workspace.join("override"),
            workspace.join("persistent/trust/allowed_signers/link"),
        )
        .unwrap();
        let output = pray(workspace).args(["--rm", "version"]).output().unwrap();
        assert!(!output.status.success());
        assert_eq!(fs::read_dir(workspace.join("tmp")).unwrap().count(), 0);
    });
}

#[test]
fn trust_requires_consent_for_the_selected_git_revision() {
    with_workspace(|workspace| {
        let origin = workspace.join("origin");
        fs::create_dir(&origin).unwrap();
        let key = workspace.join("fixture-key");
        assert_success(
            &Command::new("ssh-keygen")
                .args(["-q", "-t", "ed25519", "-N", "", "-f"])
                .arg(&key)
                .output()
                .unwrap(),
        );
        let git = |arguments: &[&str]| {
            let output = Command::new("git")
                .current_dir(&origin)
                .env(
                    "GIT_CONFIG_GLOBAL",
                    if cfg!(windows) { "NUL" } else { "/dev/null" },
                )
                .args([
                    "-c",
                    "user.name=Pray",
                    "-c",
                    "user.email=pray@pray-git.f1a7c92e",
                ])
                .args(arguments)
                .output()
                .unwrap();
            assert_success(&output);
            String::from_utf8(output.stdout).unwrap().trim().to_owned()
        };
        git(&["init", "--template=", "-b", "main"]);
        git(&[
            "-c",
            "gpg.format=ssh",
            "-c",
            "gpg.ssh.program=ssh-keygen",
            "-c",
            &format!("user.signingkey={}", key.display()),
            "commit",
            "-S",
            "--allow-empty",
            "-m",
            "signed selection",
        ]);
        let revision = git(&["rev-parse", "HEAD"]);
        git(&[
            "commit",
            "--no-gpg-sign",
            "--allow-empty",
            "-m",
            "unsigned tip",
        ]);
        fs::write(
            workspace.join("Prayfile"),
            format!(
                "prayfile \"1\"\nsource \"dist\", \"git+file://{}\", rev: \"{revision}\"\npray \"sample/base\", \"~> 1.0\", source: \"dist\"\n",
                origin.display()
            ),
        ).unwrap();

        let output = pray(workspace)
            .args(["--trust", "--no-input", "install"])
            .env_remove("PRAY_CACHE")
            .output()
            .unwrap();
        let error = String::from_utf8_lossy(&output.stderr);
        assert!(
            error.contains("--trust requires interactive consent"),
            "{error}"
        );
        let policy = workspace.join("override/trust.toml");
        assert!(!policy.exists());
        fs::write(&policy, "[default]\nallow = false\n").unwrap();
        let blocked = pray(workspace)
            .args(["--trust", "--no-input", "install"])
            .env_remove("PRAY_CACHE")
            .output()
            .unwrap();
        let error = String::from_utf8_lossy(&blocked.stderr);
        assert!(
            error.contains("source is blocked by trust policy"),
            "{error}"
        );
    });
}
