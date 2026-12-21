mod session_migration_support;

use session_migration_support::*;

use pray_core::auth::RegistryAuthStore;
use serde_json::Value;
use std::fs;

#[test]
fn login_upgrades_legacy_single_session_document_and_publish_uses_latest_session() {
    let workspace = temporary_directory("pray-session-migration");
    let source_repo = workspace.join("source");
    let auth_root = workspace.join("auth");
    let registry_root = workspace.join("registry");
    fs::create_dir_all(&source_repo).expect("source workspace");
    fs::create_dir_all(&auth_root).expect("auth workspace");
    fs::create_dir_all(&registry_root).expect("registry workspace");
    write_auth_registry_fixture(&auth_root);
    create_publish_fixture(&source_repo);

    let store = RegistryAuthStore::open(&auth_root).expect("open auth store");
    let upgraded_email = "upgraded@pray-fixture.7c3e9a1b";
    let signing_key = signing_key_from_seed(41);
    let public_key = ssh_public_key_text(&signing_key);

    verify_email_registration(&store, upgraded_email);
    store
        .enroll_passkey(
            upgraded_email,
            "upgraded-passkey",
            &public_key,
            Some("desktop"),
        )
        .expect("enroll passkey");

    let legacy_email = "legacy@pray-fixture.7c3e9a1b";
    let legacy_session_path = source_repo.join(".pray/session.json");
    let user_session_path = source_repo.join(".pray-user/session.json");
    fs::create_dir_all(legacy_session_path.parent().expect("session parent")).expect("session dir");
    fs::write(
        &legacy_session_path,
        serde_json::to_string_pretty(&serde_json::json!({
            "server_url": "http://127.0.0.1:7440",
            "email": legacy_email,
            "token": "sha256:legacy-session-token",
            "kind": "passkey"
        }))
        .expect("serialize legacy session"),
    )
    .expect("write legacy session");

    let initial_publish = run_pray(
        &source_repo,
        &[
            "publish",
            "--root",
            registry_root.to_str().expect("registry path"),
        ],
    );
    assert!(
        initial_publish.status.success(),
        "initial publish failed: {}",
        String::from_utf8_lossy(&initial_publish.stderr)
    );
    let initial_metadata = published_metadata(&registry_root);
    assert_eq!(initial_metadata["versions"][0]["signer"], legacy_email);
    let initial_artifact_hash = initial_metadata["versions"][0]["artifact_hash"].clone();

    let port = find_free_port();
    let server_url = format!("http://127.0.0.1:{port}");
    let legacy: Value = serde_json::from_slice(&fs::read(&user_session_path).unwrap()).unwrap();
    let previous = serde_json::json!({
        "server_url": server_url,
        "email": "previous@rails.fi",
        "token": "",
        "kind": "passkey"
    });
    fs::write(
        &user_session_path,
        serde_json::to_vec(&serde_json::json!({"sessions": [previous, legacy]})).unwrap(),
    )
    .unwrap();
    let mut server = spawn_server(&auth_root, port);
    wait_for_server(port);

    let private_key_path =
        write_private_key_file(&source_repo, "upgraded-passkey.bin", &signing_key);
    let login = run_pray(
        &source_repo,
        &[
            "login",
            "--server",
            &server_url,
            "--email",
            upgraded_email,
            "--credential-id",
            "upgraded-passkey",
            "--passkey-key",
            private_key_path.to_str().expect("private key path"),
        ],
    );
    let _ = server.kill();
    let _ = server.wait();
    assert!(
        login.status.success(),
        "login failed after upgrade: {}",
        String::from_utf8_lossy(&login.stderr)
    );

    assert!(!legacy_session_path.exists());
    let session_text = fs::read_to_string(&user_session_path).expect("upgraded session file");
    let session_json: Value = serde_json::from_str(&session_text).expect("session json");
    let sessions = session_json
        .get("sessions")
        .and_then(Value::as_array)
        .expect("multiple sessions after upgrade");
    assert_eq!(sessions.len(), 2);
    assert!(session_emails(&session_json).contains(&legacy_email.to_string()));
    assert!(session_emails(&session_json).contains(&upgraded_email.to_string()));

    // Publish records the session that ran it only when it actually writes a row, and an
    // unchanged package is preserved rather than restamped. Change the export so the
    // upgraded session has something to publish.
    fs::write(
        source_repo.join("packages/base/exports/testing-basics.md"),
        "Testing guidance after the session upgrade\n",
    )
    .expect("change package content");
    let upgraded_publish = run_pray(
        &source_repo,
        &[
            "publish",
            "--root",
            registry_root.to_str().expect("registry path"),
        ],
    );
    assert!(
        upgraded_publish.status.success(),
        "upgraded publish failed: {}",
        String::from_utf8_lossy(&upgraded_publish.stderr)
    );
    let upgraded_metadata = published_metadata(&registry_root);
    assert_eq!(upgraded_metadata["versions"][0]["signer"], upgraded_email);
    assert_ne!(
        upgraded_metadata["versions"][0]["artifact_hash"],
        initial_artifact_hash
    );
}

#[test]
fn publishing_with_the_same_session_home_preserves_the_session() {
    let source = temporary_directory("pray-same-session-home");
    create_publish_fixture(&source);
    let home = source.join(".pray");
    fs::create_dir_all(&home).unwrap();
    let path = home.join("session.json");
    let bytes = serde_json::to_vec(&serde_json::json!({
        "server_url": "http://127.0.0.1:0",
        "email": "local@rails.fi",
        "kind": "passkey",
        "token": ""
    }))
    .unwrap();
    fs::write(&path, &bytes).unwrap();
    let output = std::process::Command::new(env!("CARGO_BIN_EXE_pray"))
        .args(["publish", "--root", "registry"])
        .env("PRAY_HOME", &home)
        .current_dir(&source)
        .output()
        .unwrap();
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
    assert_eq!(fs::read(path).unwrap(), bytes);
    assert_eq!(
        published_metadata(&source.join("registry"))["versions"][0]["signer"],
        "local@rails.fi"
    );
}

#[cfg(unix)]
#[test]
fn migration_does_not_remove_a_session_through_a_linked_project_directory() {
    let source = temporary_directory("pray-linked-session-home");
    create_publish_fixture(&source);
    let outside = temporary_directory("pray-unrelated-session");
    let path = outside.join("session.json");
    let bytes = br#"{"server_url":"http://127.0.0.1:0","email":"local@rails.fi","kind":"passkey","token":""}"#;
    fs::write(&path, bytes).unwrap();
    std::os::unix::fs::symlink(&outside, source.join(".pray")).unwrap();
    let output = run_pray(&source, &["publish", "--root", "registry"]);
    assert_eq!(fs::read(path).unwrap(), bytes);
    assert!(!source.join(".pray-user/session.json").exists());
    assert!(!output.status.success());
}

#[test]
fn unreadable_session_does_not_get_overwritten_by_migration() {
    let source = temporary_directory("pray-invalid-session");
    create_publish_fixture(&source);
    let home = source.join(".pray-user");
    fs::create_dir_all(&home).unwrap();
    let path = home.join("session.json");
    fs::write(&path, [0xff]).unwrap();
    let legacy = source.join(".pray/session.json");
    fs::create_dir_all(legacy.parent().unwrap()).unwrap();
    fs::write(&legacy, br#"{"server_url":"http://127.0.0.1:0","email":"local@rails.fi","kind":"passkey","token":""}"#).unwrap();
    let output = run_pray(&source, &["publish", "--root", "registry"]);
    assert!(!output.status.success());
    assert_eq!(fs::read(path).unwrap(), [0xff]);
    assert!(legacy.is_file());
}

#[test]
fn legacy_project_session_cannot_displace_the_current_publisher() {
    let source = temporary_directory("pray-publisher-migration");
    create_publish_fixture(&source);
    for (directory, port, email) in [
        (".pray-user", 7600, "current@rails.fi"),
        (".pray", 7601, "old@rails.fi"),
    ] {
        let home = source.join(directory);
        fs::create_dir_all(&home).unwrap();
        fs::write(
            home.join("session.json"),
            serde_json::to_vec(&serde_json::json!({
                "server_url": format!("http://127.0.0.1:{port}"),
                "email": email,
                "token": "",
                "kind": "passkey"
            }))
            .unwrap(),
        )
        .unwrap();
    }
    let output = run_pray(&source, &["publish", "--root", "registry"]);
    assert!(output.status.success());
    assert_eq!(
        published_metadata(&source.join("registry"))["versions"][0]["signer"],
        "current@rails.fi"
    );
    let sessions: Value =
        serde_json::from_slice(&fs::read(source.join(".pray-user/session.json")).unwrap()).unwrap();
    assert_eq!(session_emails(&sessions).len(), 2);
}
