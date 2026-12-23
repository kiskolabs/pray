use super::project::{Project, DETAILS, GUIDE};
use std::fs;

const SPEC: &str = "fork/fork.prayspec";

fn edited_copy(project: &Project, details: Option<&str>) {
    fs::create_dir_all(project.root.join("fork/vendor/review")).unwrap();
    project.write(GUIDE, &project.origin.history.independent_local_edit);
    if let Some(details) = details {
        project.write(DETAILS, details);
    }
}

#[test]
fn initial_import_refuses_a_preexisting_edit_and_names_adopt() {
    let project = Project::new();
    edited_copy(&project, None);
    let before = project.snapshot();
    project.failure(
        &["install"],
        &[
            "SKILL.md",
            "To adopt an edited copy, pin `commit:` to the revision it came from and run `pray install --adopt`",
        ],
    );
    assert_eq!(project.snapshot(), before);
}

#[test]
fn adopt_keeps_an_edited_copy_and_its_deleted_file() {
    let project = Project::new();
    project.pin("commit", &project.origin.base);
    edited_copy(&project, None);
    project.success(&["install", "--adopt"]);
    project.success(&["verify"]);
    let history = &project.origin.history;
    assert_eq!(project.read(GUIDE), history.independent_local_edit);
    assert!(!project.root.join(DETAILS).exists());
    assert!(!project.read(SPEC).contains("details.md"));
    project.assert_lock(&project.origin.base, &history.base);
}

#[test]
fn adopted_edit_line_merges_into_a_later_upstream() {
    let project = Project::new();
    let history = &project.origin.history;
    project.pin("commit", &project.origin.base);
    edited_copy(&project, Some(&history.base["details.md"]));
    project.success(&["install", "--adopt"]);
    project.pin("branch", "main");
    project.origin.branch(&project.origin.updated);
    project.success(&["update"]);
    assert_eq!(project.read(GUIDE), history.merged);
    assert_eq!(project.read(DETAILS), history.upstream["details.md"]);
    project.assert_lock(&project.origin.updated, &history.upstream);
}

#[test]
fn adopt_refuses_a_branch_pin_with_preexisting_files() {
    let project = Project::new();
    edited_copy(&project, None);
    let before = project.snapshot();
    project.failure(
        &["install", "--adopt"],
        &["`--adopt` needs a `commit:` pin for sample/fork"],
    );
    assert_eq!(project.snapshot(), before);
}

#[test]
fn adopt_without_preexisting_files_imports_the_branch() {
    let project = Project::new();
    project.success(&["install", "--adopt"]);
    project.assert_lock(&project.origin.base, &project.origin.history.base);
}
