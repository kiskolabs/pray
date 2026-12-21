use pray_core::client_trust::{
    add_allowed_signing_key, list_policy, load_policy, persistent_pray_home, save_policy,
    show_policy_toml, ClientTrustPolicy, ClientTrustRule, TrustListScope,
};
use std::fs;
use std::path::PathBuf;
use std::process::Command;

#[test]
fn trust_show_and_list_round_trip_policy() {
    let home = temp_trust_home();
    add_allowed_signing_key(&home, "sha256:example", Some("https://github.com/example/"))
        .expect("add key");

    let shown = show_policy_toml(&home).expect("show");
    assert!(shown.contains("SHA256:EXAMPLE"));

    let listed = list_policy(
        &home,
        TrustListScope::All,
        Some("https://github.com/example/repo.git"),
    )
    .expect("list");
    assert!(listed.contains("scope: local"));
    assert!(listed.contains("SHA256:EXAMPLE"));

    let _ = fs::remove_dir_all(&home);
}

#[test]
fn trust_policy_persists_via_toml_round_trip() {
    let home = temp_trust_home();
    let policy = ClientTrustPolicy {
        default: ClientTrustRule {
            require_signed_commit: true,
            ..ClientTrustRule::default()
        },
        rules: Vec::new(),
    };
    save_policy(&home, &policy).expect("save");
    let loaded = load_policy(&home).expect("load").expect("policy file");
    assert!(loaded.default.require_signed_commit);

    let _ = fs::remove_dir_all(&home);
}

#[test]
fn persistent_pray_home_uses_userprofile_when_home_is_missing() {
    if std::env::var_os("PRAY_TEST_HOME_FALLBACK").is_some() {
        let expected =
            PathBuf::from(std::env::var_os("USERPROFILE").expect("USERPROFILE")).join(".pray");
        assert_eq!(persistent_pray_home().expect("home"), expected);
        return;
    }

    let profile = temp_trust_home();
    let status = Command::new(std::env::current_exe().expect("test binary"))
        .args([
            "--exact",
            "persistent_pray_home_uses_userprofile_when_home_is_missing",
            "--nocapture",
        ])
        .env_remove("HOME")
        .env_remove("PRAY_HOME")
        .env_remove("PRAY_USER_HOME")
        .env("USERPROFILE", &profile)
        .env("PRAY_TEST_HOME_FALLBACK", "1")
        .status()
        .expect("spawn");
    let _ = fs::remove_dir_all(&profile);
    assert!(status.success());
}

fn temp_trust_home() -> PathBuf {
    static NEXT_DIRECTORY: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
    let home = std::env::temp_dir().join(format!(
        "pray-trust-test-{}-{}-{}",
        std::process::id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .expect("clock")
            .as_nanos(),
        NEXT_DIRECTORY.fetch_add(1, std::sync::atomic::Ordering::Relaxed)
    ));
    fs::create_dir_all(&home).expect("home");
    home
}

#[test]
fn persistent_home_requires_both_windows_path_components_without_a_profile() {
    const CASE: &str = "PRAY_TEST_WINDOWS_HOME_CASE";
    if let Ok(case) = std::env::var(CASE) {
        let home = persistent_pray_home();
        if case == "complete" {
            assert_eq!(
                home.unwrap(),
                PathBuf::from(r"D:\Users\local").join(".pray")
            );
        } else {
            assert!(home.is_err());
        }
        return;
    }
    for (case, drive, path) in [
        ("complete", "D:", r"\Users\local"),
        ("drive only", "D:", ""),
        ("path only", "", r"\Users\local"),
    ] {
        let status = Command::new(std::env::current_exe().unwrap())
            .args([
                "--exact",
                "persistent_home_requires_both_windows_path_components_without_a_profile",
            ])
            .env_remove("HOME")
            .env_remove("PRAY_USER_HOME")
            .env_remove("PRAY_HOME")
            .env_remove("USERPROFILE")
            .env("HOMEDRIVE", drive)
            .env("HOMEPATH", path)
            .env(CASE, case)
            .status()
            .unwrap();
        assert!(status.success(), "{case}");
    }
}
