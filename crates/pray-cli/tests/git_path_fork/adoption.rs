use super::project::{Project, DETAILS, GUIDE};
use std::fs;

const EDITED: &str = "Preexisting local skill.\n";

#[test]
fn initial_import_refuses_a_preexisting_edit_and_names_the_adoption_steps() {
    let project = Project::new();
    fs::create_dir_all(project.root.join("fork/vendor/review")).unwrap();
    project.write(GUIDE, EDITED);
    let before = project.snapshot();
    project.failure(
        &["install"],
        &[
            "SKILL.md",
            "To adopt an edited copy, pin `commit:` to the revision it came from",
            "move fork/vendor/review aside, run `pray install`",
            "replace fork/vendor/review with your copy",
            "remove the files it lacks from `spec.files`, and run `pray install` again",
        ],
    );
    assert_eq!(project.snapshot(), before);
}

#[test]
fn adoption_steps_keep_an_edited_copy_that_dropped_a_file() {
    let project = Project::new();
    let mapped = project.root.join("fork/vendor/review");
    let copy = project.root.join("edited-copy");
    fs::create_dir_all(&mapped).unwrap();
    project.write(GUIDE, EDITED);
    fs::rename(&mapped, &copy).unwrap();
    project.success(&["install"]);
    fs::remove_dir_all(&mapped).unwrap();
    fs::rename(&copy, &mapped).unwrap();
    let spec = project.read("fork/fork.prayspec");
    let trimmed = spec.replace(", \"vendor/review/details.md\"", "");
    assert_ne!(trimmed, spec);
    project.write("fork/fork.prayspec", &trimmed);
    project.success(&["install"]);
    project.success(&["verify"]);
    assert_eq!(project.read(GUIDE), EDITED);
    assert!(!project.root.join(DETAILS).exists());
    project.assert_lock(&project.origin.base, &project.origin.history.base);
}
