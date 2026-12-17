#[path = "install_support.rs"]
mod support;

use std::fs;
use support::{create_fixture, run_pray, temporary_directory};

#[test]
fn locked_and_frozen_accept_installed_compose_layout() {
    let repo = temporary_directory("pray-install-lock-layout");
    create_fixture(&repo);
    fs::write(
        repo.join("Prayfile"),
        r#"prayfile "1"
compose "INSTRUCTIONS.md" do
  pray ".agents/project.md"
  pray "sample/base", path: "packages/base", export: "testing-basics"
end
"#,
    )
    .expect("write Prayfile");
    let destination = repo.join("INSTRUCTIONS.md");
    let installed = run_pray(&repo, &["install"]);
    assert!(installed.status.success(), "{installed:?}");
    let rendered = fs::read_to_string(&destination).expect("read rendered instructions");
    fs::write(
        &destination,
        format!("# Existing project notes\n{rendered}"),
    )
    .expect("write unmanaged text");
    let installed = run_pray(&repo, &["install"]);
    assert!(installed.status.success(), "{installed:?}");
    let check = run_pray(&repo, &["render", "--check"]);
    assert!(check.status.success(), "{check:?}");

    let lockfile = repo.join("Prayfile.lock");
    let original_lock = fs::read(&lockfile).expect("read installed lockfile");
    let original_destination = fs::read(&destination).expect("read installed destination");
    for flag in ["--frozen", "--locked"] {
        let output = run_pray(&repo, &["install", flag]);
        assert!(output.status.success(), "{flag}: {output:?}");
        assert_eq!(fs::read(&lockfile).unwrap(), original_lock);
        assert_eq!(fs::read(&destination).unwrap(), original_destination);
    }

    fs::remove_file(&destination).expect("remove destination");
    let output = run_pray(&repo, &["install", "--frozen"]);
    assert!(!output.status.success());
    assert!(!destination.exists());
    assert_eq!(fs::read(&lockfile).unwrap(), original_lock);
}

#[test]
fn frozen_install_rejects_missing_or_edited_provisioned_files_without_repairing_them() {
    let repo = temporary_directory("pray-frozen-provisioned");
    create_fixture(&repo);
    fs::write(
        repo.join("Prayfile"),
        r#"prayfile "1"
pray "sample/base", path: "packages/base", export: "testing-basics", file: "RULES.md"
"#,
    )
    .expect("write Prayfile");
    let spec = repo.join("packages/base/sample-base.prayspec");
    let content = fs::read_to_string(&spec).unwrap();
    fs::write(
        &spec,
        content.replacen("type: \"fragment\"", "type: \"file\"", 1),
    )
    .unwrap();
    let installed = run_pray(&repo, &["install"]);
    assert!(installed.status.success(), "{installed:?}");
    let frozen = run_pray(&repo, &["install", "--frozen"]);
    assert!(frozen.status.success(), "{frozen:?}");
    let output = repo.join("RULES.md");
    let lock = repo.join("Prayfile.lock");
    let original_lock = fs::read(&lock).unwrap();
    fs::remove_file(&output).unwrap();
    let frozen = run_pray(&repo, &["install", "--frozen"]);
    assert!(
        !frozen.status.success(),
        "missing provisioned file was accepted"
    );
    assert!(!output.exists());

    fs::write(&output, "Local edit\n").unwrap();
    let frozen = run_pray(&repo, &["install", "--frozen"]);
    assert!(
        !frozen.status.success(),
        "edited provisioned file was accepted"
    );
    assert_eq!(fs::read(&output).unwrap(), b"Local edit\n");
    assert_eq!(fs::read(&lock).unwrap(), original_lock);
}
