use super::project::{Project, DETAILS, GUIDE};
use std::fs;

#[test]
fn imports_only_mapped_files_and_preserves_a_local_file() {
    let project = Project::new();
    let spec = project
        .read("fork/fork.prayspec")
        .replace(", branch:", ",\n    branch:");
    project.write("fork/fork.prayspec", &spec);
    project.success(&["install"]);
    let history = &project.origin.history;
    assert_eq!(project.read(GUIDE), history.base["SKILL.md"]);
    assert_eq!(project.read(DETAILS), history.base["details.md"]);
    assert_eq!(
        project.read("fork/local.md"),
        "Keep this fork-specific note.\n"
    );
    assert!(!project.root.join("fork/README.md").exists());
    assert!(!project.root.join("fork/vendor/review/README.md").exists());
    project.assert_lock(&project.origin.base, &history.base);
}

#[test]
fn malformed_pins_are_rejected_before_fetching() {
    let project = Project::new();
    for (kind, value, detail) in [
        (
            "branch",
            "main:refs/heads/other",
            "invalid Git upstream branch",
        ),
        ("commit", "abcd", "full Git object ID"),
        ("tag", "../release", "invalid Git upstream branch or tag"),
    ] {
        project.pin(kind, value);
        project.failure(&["install"], &[detail]);
        assert!(!project.root.join("cache/git").exists());
    }
}

#[test]
fn initial_import_preserves_a_preexisting_edit() {
    let project = Project::new();
    fs::create_dir_all(project.root.join("fork/vendor/review")).unwrap();
    project.write(GUIDE, "Preexisting local skill.\n");
    let before = project.snapshot();
    project.failure(&["install"], &["SKILL.md"]);
    assert_eq!(project.snapshot(), before);
}

#[test]
fn branch_update_combines_independent_edits() {
    let project = Project::new();
    project.success(&["install"]);
    project.origin.branch(&project.origin.updated);
    project.write(GUIDE, &project.origin.history.independent_local_edit);
    assert!(project
        .success(&["outdated", "--remote"])
        .contains("sample/fork"));
    let output = project.success(&["update"]);
    let group = output
        .lines()
        .find(|line| line.contains("line-merged:"))
        .expect(&output);
    assert!(group.contains("vendor/review/SKILL.md"));
    assert!(!group.contains("details.md"));
    let history = &project.origin.history;
    assert_eq!(project.read(GUIDE), history.merged);
    assert_eq!(project.read(DETAILS), history.upstream["details.md"]);
    project.assert_lock(&project.origin.updated, &history.upstream);
}

#[test]
fn quiet_update_applies_a_line_merge_without_reporting_it() {
    let project = Project::new();
    project.success(&["install"]);
    project.origin.branch(&project.origin.updated);
    project.write(GUIDE, &project.origin.history.independent_local_edit);
    assert!(project.success(&["--quiet", "update"]).is_empty());
    assert_eq!(project.read(GUIDE), project.origin.history.merged);
}

#[test]
fn tag_update_uses_the_peeled_tag_commit() {
    let project = Project::new();
    project.pin("tag", "release");
    project.success(&["install"]);
    project.assert_lock(&project.origin.base, &project.origin.history.base);
    project.origin.tag(&project.origin.updated);
    project.success(&["update"]);
    project.assert_lock(&project.origin.updated, &project.origin.history.upstream);
    assert_eq!(
        project.read(GUIDE),
        project.origin.history.upstream["SKILL.md"]
    );
}

#[test]
fn full_commit_pin_stays_fixed_until_the_declaration_changes() {
    let project = Project::new();
    let origin = &project.origin;
    project.pin("commit", &origin.base);
    origin.branch(&origin.updated);
    project.success(&["install"]);
    let before = project.snapshot();
    project.success(&["update"]);
    project.assert_lock(&origin.base, &origin.history.base);
    assert_eq!(project.snapshot(), before);
    project.pin("rev", &origin.updated);
    project.success(&["update"]);
    project.assert_lock(&origin.updated, &origin.history.upstream);
}

#[test]
fn commits_outside_the_mapping_leave_the_locked_base_in_place() {
    let project = Project::new();
    project.success(&["install"]);
    project.origin.branch(&project.origin.outside_change);
    let before = project.snapshot();
    assert!(!project
        .success(&["outdated", "--remote"])
        .contains("sample/fork"));
    project.success(&["update"]);
    project.assert_lock(&project.origin.base, &project.origin.history.base);
    assert_eq!(project.snapshot(), before);
    project.write(GUIDE, &project.origin.history.independent_local_edit);
    assert!(!project
        .success(&["outdated", "--remote"])
        .contains("sample/fork"));
}

#[test]
fn plan_previews_imported_file_exports_before_materializing_the_fork() {
    let project = Project::new();
    project.write(
        "Prayfile",
        "prayfile \"1\"\npray \"sample/fork\", path: \"fork\", file: \"REVIEW.md\"\n",
    );
    let spec = project
        .read("fork/fork.prayspec")
        .replace("\"fragment\"", "\"file\"");
    project.write("fork/fork.prayspec", &spec);
    let before = project.snapshot();
    project.success(&["plan"]);
    project.failure(&["render"], &["pray install"]);
    assert_eq!(project.snapshot(), before);
    assert!(!project.root.join("REVIEW.md").exists());
    project.success(&["install"]);
    assert_eq!(
        project.read("REVIEW.md"),
        project.origin.history.base["SKILL.md"]
    );
    project.success(&["install", "--offline", "--frozen"]);
}

#[test]
fn a_catalog_consumer_can_install_the_published_fork_without_the_git_origin() {
    let project = Project::new();
    project.success(&["install"]);
    project.write("fork/LICENSE", include_str!("../../LICENSE.md"));
    let metadata = r#"  spec.license = "MIT"
  spec.authors = ["Test publisher"]
  spec.source_code_uri = "https://fork.5ce91e"
  spec.name"#;
    let spec = project
        .read("fork/fork.prayspec")
        .replace("spec.files = [", "spec.files = [\"LICENSE\", ")
        .replace("  spec.name", metadata);
    project.write("fork/fork.prayspec", &spec);
    project.success(&["publish", "--root", "catalog"]);
    let metadata = project.read("catalog/v1/packages/sample/fork.json");
    let row: serde_json::Value = serde_json::from_str(&metadata).unwrap();
    assert!(row["versions"][0].get("git_upstream").is_none());
    let artifact = row["versions"][0]["artifact"].as_str().unwrap();
    let artifact = fs::File::open(project.root.join("catalog").join(artifact)).unwrap();
    let decoder = zstd::stream::read::Decoder::new(artifact).unwrap();
    let mut archive = tar::Archive::new(decoder);
    let mut specification = String::new();
    for mut entry in archive.entries().unwrap().map(Result::unwrap) {
        if entry.path().unwrap().ends_with("fork.prayspec") {
            std::io::Read::read_to_string(&mut entry, &mut specification).unwrap();
        }
    }
    let spec = pray_core::package_spec::parse_package_spec(&specification).unwrap();
    let local =
        pray_core::package_spec::parse_package_spec(&project.read("fork/fork.prayspec")).unwrap();
    assert!(local.git_upstream.is_some());
    assert_eq!(spec.git_upstream, local.git_upstream);

    fs::remove_dir_all(&project.origin.path).unwrap();
    fs::remove_dir_all(project.root.join("cache")).unwrap();
    fs::remove_file(project.root.join("Prayfile.lock")).unwrap();
    fs::remove_file(project.root.join("AGENTS.md")).unwrap();
    project.write("Prayfile", "prayfile \"1\"\nsource \"sample\", \"./catalog\"\ncompose \"AGENTS.md\" do\n  pray \"sample/fork\"\nend\n");
    project.success(&["install"]);
    project.success(&["install", "--offline", "--frozen"]);
    assert!(project.read("AGENTS.md").contains("Check the spelling."));
    assert!(!project
        .read("Prayfile.lock")
        .contains("[package.git_upstream]"));
}

#[test]
fn a_branch_moved_to_unrelated_history_leaves_the_fork_and_lock_unchanged() {
    let project = Project::new();
    project.success(&["install"]);
    project.origin.branch(&project.origin.unrelated);
    let before = project.snapshot();
    project.failure(&["update"], &["sample/fork", &project.origin.base]);
    assert_eq!(project.snapshot(), before);
}

#[test]
fn preview_binds_reviewed_content_before_writing() {
    let project = Project::new();
    project.failure(&["update", "--diff"], &["requires --dry-run"]);
    project.failure(
        &["update", "--expect", "AAAAAAAAAAAAAAAAAAAAAAAA"],
        &["24 lowercase"],
    );
    project.success(&["install"]);
    project.origin.branch(&project.origin.updated);
    let before = project.snapshot();
    let output = project.success(&["update", "--dry-run", "--diff"]);
    assert!(output.contains("--- a/vendor/review/details.md"));
    assert!(output.contains("-Original details.\n+Revised details."));
    let id = output
        .lines()
        .last()
        .unwrap()
        .strip_prefix("plan: ")
        .unwrap();
    assert_eq!(id.len(), 24);
    assert_eq!(
        project.success(&["--quiet", "update", "--dry-run", "--expect", id]),
        format!("plan: {id}\n")
    );
    assert_eq!(project.snapshot(), before);
    project.write(GUIDE, &project.origin.history.independent_local_edit);
    let edited = project.snapshot();
    let preview = project.success(&["update", "--dry-run"]);
    let next = preview
        .lines()
        .last()
        .unwrap()
        .strip_prefix("plan: ")
        .unwrap();
    assert_ne!(id, next);
    project.failure(&["update", "--expect", id], &[id, next]);
    project.failure(&["update", "--expect", id, "--dry-run"], &[id, next]);
    assert_eq!(project.snapshot(), edited);
    project.success(&["update", "--expect", next]);
    assert_eq!(project.read(GUIDE), project.origin.history.merged);
}

#[test]
fn unchanged_git_upstream_still_binds_local_bytes() {
    let project = Project::new();
    project.success(&["install"]);
    let original = project.success(&["update", "--dry-run"]);
    let id = original
        .lines()
        .last()
        .unwrap()
        .strip_prefix("plan: ")
        .unwrap();
    let local = project.read("fork/local.md");
    project.write("fork/local.md", "Fork-specific edit.\n");
    project.failure(&["update", "--dry-run", "--expect", id], &[id, "computed"]);
    project.write("fork/local.md", &local);
    project.write(DETAILS, "Local note.\n");
    let edited = project.snapshot();
    project.failure(&["update", "--expect", id], &[id, "computed"]);
    assert_eq!(project.snapshot(), edited);
}

#[test]
fn unchanged_git_fork_preserves_local_absence() {
    let project = Project::new();
    project.success(&["install"]);
    fs::remove_file(project.root.join(DETAILS)).unwrap();
    let before = project.snapshot();
    let output = project.success(&["update", "--dry-run", "--diff"]);
    assert_eq!(project.snapshot(), before);
    assert!(!output.contains("+++ b/"));
    let id = output
        .lines()
        .last()
        .unwrap()
        .strip_prefix("plan: ")
        .unwrap();
    project.success(&["update", "--expect", id]);
    assert!(!project.root.join(DETAILS).exists());
}
