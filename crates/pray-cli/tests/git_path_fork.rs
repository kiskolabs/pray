#[path = "git_path_fork/adoption.rs"]
mod adoption;
#[path = "support/git_trace.rs"]
mod git_trace;
#[path = "install_support.rs"]
mod install_support;
#[path = "git_path_fork/lifecycle.rs"]
mod lifecycle;
#[path = "support/git_fork_origin.rs"]
mod origin;
#[path = "support/git_fork_project.rs"]
mod project;
#[path = "git_path_fork/protection.rs"]
mod protection;

use origin::{MAPPED, SOURCE};
use project::Project;

#[test]
fn fixture_has_named_refs_distinct_histories_and_unsafe_entry_types() {
    let project = Project::new();
    let origin = &project.origin;
    assert_eq!(
        origin.git(&["rev-parse", "refs/heads/main^{commit}"]),
        origin.base
    );
    assert_eq!(
        origin.git(&["rev-parse", "refs/tags/release^{commit}"]),
        origin.base
    );
    assert_ne!(origin.git(&["rev-parse", "refs/tags/release"]), origin.base);
    origin.git(&["merge-base", "--is-ancestor", &origin.base, &origin.updated]);
    assert_eq!(
        origin.git(&[
            "diff",
            "--name-only",
            &origin.base,
            &origin.outside_change,
            "--",
            MAPPED
        ]),
        ""
    );
    assert_ne!(
        origin.git(&[
            "diff",
            "--name-only",
            &origin.base,
            &origin.updated,
            "--",
            MAPPED
        ]),
        ""
    );
    assert_eq!(
        origin.git(&["rev-list", "--max-parents=0", &origin.unrelated]),
        origin.unrelated
    );
    for (kind, mode) in [
        ("symlink", "120000"),
        ("submodule", "160000"),
        ("prayspec", "100644"),
    ] {
        let (revision, filename) = origin.rejected_entry(kind);
        let entry = origin.git(&[
            "ls-tree",
            "-r",
            &revision,
            "--",
            &format!("{MAPPED}/{filename}"),
        ]);
        assert_eq!(entry.split_whitespace().next(), Some(mode));
    }

    project.policy("[default]\nrequire_signed_commit = true\n");
    let result = pray_core::client_trust::enforce_source_trust(
        &project.root.join("home"),
        SOURCE,
        &origin.path,
        Some(&origin.base),
    );
    assert!(result
        .unwrap_err()
        .to_string()
        .contains("requires signed commit"));
}

#[test]
fn fixture_retains_the_base_through_git_gc_and_recovers_it_from_a_bundle() {
    let project = Project::new();
    let origin = &project.origin;
    let bundle = project.root.join("base.bundle");
    let bundle_path = bundle.to_str().unwrap();
    origin.git(&["bundle", "create", bundle_path, "refs/heads/main"]);
    let reference = format!("refs/pray/fork-bases/{}", origin.base);
    origin.git(&["update-ref", &reference, &origin.base]);
    origin.branch(&origin.unrelated);
    origin.tag(&origin.unrelated);
    origin.git(&["reflog", "expire", "--expire=now", "--all"]);
    origin.git(&["gc", "--prune=now"]);
    let skill = origin.git(&["show", &format!("{reference}:{MAPPED}/SKILL.md")]);
    assert_eq!(
        skill,
        origin.history.base["SKILL.md"].trim_end_matches('\n')
    );

    std::fs::remove_dir_all(&origin.path).unwrap();
    origin::git(
        &project.root,
        &["clone", "--bare", bundle_path, "restored.git"],
        None,
    );
    assert_eq!(
        origin::git(
            &project.root.join("restored.git"),
            &["rev-parse", "refs/heads/main^{commit}"],
            None,
        ),
        origin.base
    );
}

#[test]
fn fixture_signed_commit_is_allowed_by_the_source_policy() {
    let project = Project::new();
    let signed = project.select_trusted_signed_commit();
    pray_core::client_trust::enforce_source_trust(
        &project.root.join("home"),
        SOURCE,
        &project.origin.path,
        Some(&signed),
    )
    .unwrap();
}

#[test]
fn fixture_git_blobs_exercise_the_existing_three_way_merge() {
    let project = Project::new();
    let origin = &project.origin;
    let read = |commit: &str| {
        origin
            .history
            .base
            .keys()
            .map(|name| {
                (
                    name.clone(),
                    origin.blob(commit, &format!("{MAPPED}/{name}")),
                )
            })
            .collect::<std::collections::BTreeMap<_, _>>()
    };
    let base = read(&origin.base);
    let upstream = read(&origin.updated);
    let mut local = base.clone();
    local.insert(
        "SKILL.md".to_string(),
        origin.history.independent_local_edit.as_bytes().to_vec(),
    );
    let merged =
        pray_core::package_upstream::merge_content_files(&base, &upstream, &local).unwrap();
    assert_eq!(merged["SKILL.md"], origin.history.merged.as_bytes());
    assert_eq!(merged["details.md"], upstream["details.md"]);

    local.insert(
        "SKILL.md".to_string(),
        origin.history.conflicting_local_edit.as_bytes().to_vec(),
    );
    let error =
        pray_core::package_upstream::merge_content_files(&base, &upstream, &local).unwrap_err();
    assert!(error
        .to_string()
        .contains("base lines 5, upstream lines 5, local lines 5"));
}

#[test]
fn latest_selects_the_branch_once_for_both_passes() {
    let project = Project::new();
    project.success(&["install"]);
    project.origin.branch(&project.origin.updated);
    let events = git_trace::run(
        &project.root,
        project.command(&["-v", "update", "--latest"]),
    );
    project.assert_lock(&project.origin.updated, &project.origin.history.upstream);
    let fetch = events.iter().position(|line| line == "fetch").unwrap();
    assert!(events[..fetch].iter().any(|line| line.contains("Fetching")));
    assert_eq!(events.iter().filter(|event| *event == "fetch").count(), 1);
}
