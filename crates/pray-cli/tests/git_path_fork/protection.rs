use super::project::{Project, GUIDE};
use std::fs;

#[test]
fn rejects_embedded_git_credentials_before_reading_the_origin() {
    let project = Project::new();
    let spec_path = "fork/fork.prayspec";
    let spec = project.read(spec_path);
    for url in [
        "https://placeholder@pray-git.f1a7c92e/skills.git",
        "ssh://git:placeholder@pray-git.f1a7c92e/skills.git",
        "https://pray-git.f1a7c92e/skills.git?token=placeholder",
    ] {
        project.write(spec_path, &spec.replace(super::SOURCE, url));
        let output = project.run(&["install"]);
        assert!(!output.status.success());
        let message = String::from_utf8_lossy(&output.stderr);
        assert!(
            message.contains("Git upstream URL must omit credentials"),
            "{message}"
        );
        assert!(!message.contains("placeholder"));
        assert!(!project.root.join("cache/git").exists());
    }
}

#[test]
fn rejects_symlinks_submodules_and_upstream_identity_files() {
    let project = Project::new();
    project.success(&["install"]);
    let before = project.snapshot();
    for kind in ["symlink", "submodule", "prayspec"] {
        let (revision, filename) = project.origin.rejected_entry(kind);
        project.origin.branch(&revision);
        project.failure(&["update"], &[&filename]);
        assert_eq!(project.snapshot(), before);
        assert!(!project
            .root
            .join("fork/vendor/review")
            .join(filename)
            .exists());
    }
}

#[test]
fn reapplies_current_trust_policy_to_a_cached_unsigned_commit() {
    let project = Project::new();
    project.success(&["install"]);
    let before = project.snapshot();
    project.policy("[default]\nrequire_signed_commit = true\n");
    project.failure(&["install", "--offline", "--locked"], &["signed commit"]);
    assert_eq!(project.snapshot(), before);
    project.policy("[default]\nallow = false\n");
    project.failure(&["update"], &["blocked by trust policy"]);
    assert_eq!(project.snapshot(), before);
}

#[test]
fn trusts_a_signed_commit_matching_the_source_policy() {
    let project = Project::new();
    let signed = project.select_trusted_signed_commit();
    project.success(&["install"]);
    project.assert_lock(&signed, &project.origin.history.base);
    project.success(&["install", "--offline", "--frozen"]);
}

#[test]
fn conflict_preserves_the_lock_prayspec_other_files_and_rendered_output() {
    let project = Project::new();
    project.success(&["install"]);
    project.origin.branch(&project.origin.updated);
    project.write(GUIDE, &project.origin.history.conflicting_local_edit);
    let before = project.snapshot();
    let output = project.run(&["update", "--dry-run", "--json"]);
    assert!(!output.status.success());
    let report: serde_json::Value = serde_json::from_slice(&output.stdout).unwrap();
    assert_eq!(report["conflicts"], true);
    assert!(report["plan_id"].is_null());
    assert!(!String::from_utf8_lossy(&output.stdout).contains("release notes"));
    assert!(!String::from_utf8_lossy(&output.stderr).contains("release notes"));
    assert_eq!(project.snapshot(), before);
    for arguments in [&["update", "--dry-run"][..], &["update"][..]] {
        project.failure(
            arguments,
            &[
                "SKILL.md",
                "base lines 5",
                "upstream lines 5",
                "local lines 5",
                "base: \"Check the spelling.",
                "upstream: \"Check the syntax.",
                "local: \"Check the release notes.",
            ],
        );
        assert_eq!(project.snapshot(), before);
    }
}

#[test]
fn recovers_exact_base_from_local_git_after_the_cache_and_origin_disappear() {
    let project = Project::new();
    project.success(&["install"]);
    let before = project.snapshot();
    let bundle = project.root.join("base.bundle");
    let wrong_bundle = project.root.join("wrong.bundle");
    let bundle_path = bundle.to_str().unwrap();
    let wrong_bundle_path = wrong_bundle.to_str().unwrap();
    project
        .origin
        .git(&["bundle", "create", bundle_path, "refs/heads/main"]);
    project
        .origin
        .git(&["update-ref", "refs/heads/other", &project.origin.unrelated]);
    project
        .origin
        .git(&["bundle", "create", wrong_bundle_path, "refs/heads/other"]);
    let backup = project.root.join("offline-backup");
    fs::rename(&project.origin.path, &backup).unwrap();
    project.success(&["install", "--offline", "--frozen"]);
    fs::remove_dir_all(project.root.join("cache")).unwrap();
    project.failure(
        &["install", "--offline", "--locked"],
        &["upstream recover sample/fork", &project.origin.base],
    );
    assert_eq!(project.snapshot(), before);
    project.failure(
        &[
            "upstream",
            "recover",
            "sample/fork",
            "--from",
            wrong_bundle_path,
        ],
        &[&project.origin.base],
    );
    assert_eq!(project.snapshot(), before);
    let recover = [
        "upstream",
        "recover",
        "sample/fork",
        "--from",
        backup.to_str().unwrap(),
    ];
    project.success(&recover);
    project.success(&recover);
    project.failure(
        &[
            "upstream",
            "recover",
            "sample/fork",
            "--from",
            wrong_bundle_path,
        ],
        &[&project.origin.base],
    );
    project.success(&["install", "--offline", "--frozen"]);
    assert_eq!(project.snapshot(), before);
    fs::remove_dir_all(project.root.join("cache")).unwrap();
    project.success(&["upstream", "recover", "sample/fork", "--from", bundle_path]);
    project.success(&["install", "--offline", "--frozen"]);
    assert_eq!(project.snapshot(), before);
}

#[test]
fn recovers_from_the_original_source_without_advancing_to_its_tip() {
    let project = Project::new();
    project.success(&["install"]);
    let before = project.snapshot();
    project.origin.branch(&project.origin.updated);
    fs::remove_dir_all(project.root.join("cache")).unwrap();
    project.success(&["upstream", "recover", "sample/fork"]);
    project.success(&["install", "--offline", "--frozen"]);
    assert_eq!(project.snapshot(), before);
    project.assert_lock(&project.origin.base, &project.origin.history.base);
}

#[test]
fn changed_mapping_cannot_reuse_the_locked_base() {
    let project = Project::new();
    project.success(&["install"]);
    let spec = project
        .read("fork/fork.prayspec")
        .replace("into: \"vendor/review\"", "into: \"other/review\"");
    project.write("fork/fork.prayspec", &spec);
    let before = project.snapshot();
    for args in [&["update"][..], &["upstream", "recover", "sample/fork"]] {
        project.failure(args, &["mapping differs from the lock"]);
        assert_eq!(project.snapshot(), before);
    }
}

#[test]
fn retained_base_survives_clean_and_git_garbage_collection() {
    let project = Project::new();
    project.success(&["install"]);
    project.origin.branch(&project.origin.updated);
    project.success(&["update"]);
    project.success(&["clean"]);
    let mut repositories = fs::read_dir(project.root.join("cache/git")).unwrap();
    let repository = repositories.next().unwrap().unwrap().path();
    assert!(repositories.next().is_none());
    let git = |arguments: &[&str]| super::origin::git(&repository, arguments, None);
    git(&["gc", "--prune=now"]);
    for base in [&project.origin.base, &project.origin.updated] {
        assert_eq!(
            git(&["rev-parse", &format!("refs/pray/fork-bases/{base}")]),
            *base
        );
    }
}
