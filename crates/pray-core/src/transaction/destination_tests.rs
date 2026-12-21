use crate::{lockfile::build_lockfile, render, resolve::resolve_project};
use std::{cell::Cell, fs, path::Path};

thread_local! {
    pub(super) static AT_MUTATION: Cell<Option<Option<&'static str>>> = const { Cell::new(None) };
    pub(super) static AT_PUBLICATION: Cell<bool> = const { Cell::new(false) };
    static EDIT_NEXT: Cell<bool> = const { Cell::new(false) };
}

pub(super) fn edit_after_ownership_check(path: &Path) {
    if EDIT_NEXT.take() {
        fs::write(path, "operator").unwrap();
    }
}

#[test]
fn replace_and_prune_refuse_changed_leaves() {
    exercise_edit(false);
}

#[test]
fn replace_and_prune_preserve_edits_at_mutation() {
    exercise_edit(true);
}

fn exercise_edit(late: bool) {
    for prune in [false, true] {
        let root = std::env::temp_dir().join(format!(
            "pray-race-{late}-{prune}-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir(&root).unwrap();
        fs::create_dir(root.join("package")).unwrap();
        let manifest = root.join("Prayfile");
        fs::write(
            &manifest,
            "prayfile \"1\"\npray \"sample/base\", path: \"package\", file: \"output\"\n",
        )
        .unwrap();
        fs::write(
            root.join("package/base.prayspec"),
            r#"Package::Specification.new do |spec|
  spec.name = "sample/base"
  spec.version = "1.0.0"
  spec.files = ["note"]
  spec.exports = { "note" => { type: "file", path: "note" } }
end
"#,
        )
        .unwrap();
        fs::write(root.join("package/note"), "old").unwrap();
        let project = resolve_project(&manifest).unwrap();
        render::write_rendered_targets(&project, &[]).unwrap();
        let mut previous = build_lockfile(
            project.manifest_hash.clone(),
            None,
            &root,
            &project.manifest.sources,
            &project.manifest.targets,
            &[],
            &project.packages,
            &project.source_revisions,
            &project.source_host_keys,
        );
        previous.provisioned = render::provisioned_lock_records(&project).unwrap();
        let lock = root.join("Prayfile.lock");
        let bytes = previous.serialized().unwrap();
        fs::write(&lock, &bytes).unwrap();
        if prune {
            fs::write(&manifest, "prayfile \"1\"\n").unwrap();
        } else {
            fs::write(root.join("package/note"), "candidate").unwrap();
        }
        let project = resolve_project(&manifest).unwrap();
        EDIT_NEXT.set(!late);
        AT_MUTATION.set(late.then_some(Some("operator")));
        let error = super::run(&root, || {
            render::write_rendered_targets_with_previous_lockfile(&project, &[], Some(&previous))?;
            super::write_file(&lock, "advanced")
        })
        .unwrap_err();
        assert!(error.to_string().contains("changed"), "{error}");
        assert_eq!(fs::read(root.join("output")).unwrap(), b"operator");
        assert_eq!(fs::read_to_string(lock).unwrap(), bytes);
        fs::remove_dir_all(root).unwrap();
    }
}

#[test]
fn rollback_preserves_matching_bytes_or_deletion_by_another_writer() {
    for (edit, at_link) in [
        (None, false),
        (Some("candidate"), false),
        (Some("candidate"), true),
    ] {
        let root = std::env::temp_dir().join(format!(
            "pray-publish-{}-{}",
            std::process::id(),
            super::owner::token().unwrap()
        ));
        fs::create_dir(&root).unwrap();
        let path = root.join("output");
        fs::write(&path, "original").unwrap();
        let result = super::run(&root, || {
            super::write_file(&root.join("earlier"), "must roll back")?;
            AT_MUTATION.set((!at_link).then_some(edit));
            AT_PUBLICATION.set(at_link);
            super::write_file(&path, "candidate")
        });
        assert!(result.is_err());
        assert_eq!(fs::read_to_string(path).ok().as_deref(), edit);
        assert!(!root.join("earlier").exists());
        fs::remove_dir_all(root).unwrap();
    }
}
