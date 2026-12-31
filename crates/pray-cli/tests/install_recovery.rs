#[path = "install_support.rs"]
mod support;

use std::fs;
use support::{create_fixture, run_pray, temporary_directory};

#[test]
fn install_requires_ownership_before_repairing_corrupted_output() {
    let repo = temporary_directory("pray-install-repair");
    create_fixture(&repo);

    let install = run_pray(&repo, &["install"]);
    assert!(
        install.status.success(),
        "install failed: {}",
        String::from_utf8_lossy(&install.stderr)
    );

    let original_lockfile = fs::read_to_string(repo.join("Prayfile.lock")).expect("lockfile");
    let original_rendered = fs::read_to_string(repo.join("INSTRUCTIONS.md")).expect("rendered");

    fs::write(repo.join("Prayfile.lock"), "this is not a valid lockfile\n")
        .expect("corrupt lockfile");
    fs::write(repo.join("INSTRUCTIONS.md"), "broken rendered output\n").expect("corrupt rendered");

    let refused = run_pray(&repo, &["install"]);
    assert!(!refused.status.success());
    assert_eq!(
        fs::read(repo.join("INSTRUCTIONS.md")).unwrap(),
        b"broken rendered output\n"
    );
    assert_eq!(
        fs::read(repo.join("Prayfile.lock")).unwrap(),
        b"this is not a valid lockfile\n"
    );
    fs::write(repo.join("Prayfile.lock"), &original_lockfile).expect("restore ownership");

    let refused = run_pray(&repo, &["install"]);
    assert_eq!(refused.status.code(), Some(5));
    assert_eq!(
        fs::read(repo.join("INSTRUCTIONS.md")).unwrap(),
        b"broken rendered output\n"
    );
    assert_eq!(
        fs::read_to_string(repo.join("Prayfile.lock")).unwrap(),
        original_lockfile
    );

    let backup = temporary_directory("pray-backup").join("local.md");
    fs::rename(repo.join("INSTRUCTIONS.md"), &backup).unwrap();
    let reinstall = run_pray(&repo, &["install"]);
    assert!(
        reinstall.status.success(),
        "reinstall failed: {}",
        String::from_utf8_lossy(&reinstall.stderr)
    );

    assert_eq!(
        fs::read_to_string(repo.join("Prayfile.lock")).expect("restored lockfile"),
        original_lockfile
    );
    assert_eq!(
        fs::read_to_string(repo.join("INSTRUCTIONS.md")).expect("restored rendered"),
        original_rendered
    );

    assert_eq!(fs::read(backup).unwrap(), b"broken rendered output\n");
    let verify = run_pray(&repo, &["verify", "--strict"]);
    assert!(
        verify.status.success(),
        "verify failed after repair: {}",
        String::from_utf8_lossy(&verify.stderr)
    );
}

#[test]
fn verify_reports_missing_managed_span_with_package_context_and_recovery_guidance() {
    let repo = temporary_directory("pray-verify-missing-span");
    create_fixture(&repo);
    assert!(run_pray(&repo, &["install"]).status.success());

    let rendered_path = repo.join("INSTRUCTIONS.md");
    let rendered = fs::read_to_string(&rendered_path).expect("rendered file exists");
    let rendered = rendered.replace("<!-- pray:", "<!-- removed pray:");
    fs::write(&rendered_path, rendered).expect("rendered file rewritten");

    let verify = run_pray(&repo, &["verify"]);
    assert!(!verify.status.success());
    assert_eq!(verify.status.code(), Some(6));
    let stderr = String::from_utf8_lossy(&verify.stderr);
    assert!(stderr.contains("removed_prayer"));
    assert!(stderr.contains("INSTRUCTIONS.md"));
    assert!(stderr.contains("sample/base::testing-basics"));
    assert!(stderr.contains("outside the project"));
}

#[test]
fn write_rechecks_the_destination_after_a_successful_layout() {
    use pray_core::render::{
        layout_rendered_targets_with_previous_lockfile, render_project,
        write_rendered_targets_with_previous_lockfile,
    };

    let repo = temporary_directory("pray-marker-loss-after-layout");
    create_fixture(&repo);
    assert!(run_pray(&repo, &["install"]).status.success());
    assert!(run_pray(&repo, &["verify", "--strict"]).status.success());

    let project = pray_core::resolve::resolve_project(&repo.join("Prayfile")).unwrap();
    let rendered = render_project(&project).unwrap();
    let lock = &pray_core::lockfile::read_lockfile(&repo.join("Prayfile.lock")).unwrap();
    layout_rendered_targets_with_previous_lockfile(&project, &rendered, Some(lock)).unwrap();

    let path = repo.join("INSTRUCTIONS.md");
    let edit = "Local heading\nLocal footer\n";
    fs::write(&path, edit).unwrap();
    let result = write_rendered_targets_with_previous_lockfile(&project, &rendered, Some(lock));
    assert!(matches!(result, Err(pray_core::PrayError::Render(_))));
    assert_eq!(fs::read_to_string(path).unwrap(), edit);
}
