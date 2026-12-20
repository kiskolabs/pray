use std::{cell::Cell, fs, path::PathBuf, process::Command};

thread_local! {
    static AFTER_WRITE: Cell<Option<fn()>> = const { Cell::new(None) };
}

pub(crate) fn after_write() {
    if let Some(action) = AFTER_WRITE.take() {
        action();
    }
}

struct Project(PathBuf);

impl Project {
    fn new() -> Self {
        use std::sync::atomic::{AtomicUsize, Ordering};
        static NEXT: AtomicUsize = AtomicUsize::new(0);
        let root = std::env::temp_dir().join(format!(
            "pray-interrupt-{}-{}-{}",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir(&root).unwrap();
        let project = Self(root);
        fs::create_dir_all(project.0.join("package/files")).unwrap();
        fs::write(
            project.0.join("Prayfile"),
            r#"prayfile "1"
tree "skills" do
  pray "sample/files", "~> 1.0", path: "package"
end
"#,
        )
        .unwrap();
        fs::write(
            project.0.join("package/files.prayspec"),
            r#"Package::Specification.new do |spec|
  spec.name = "sample/files"
  spec.version = "1.0.0"
  spec.files = ["files/a.md", "files/b.md"]
  spec.exports = { "files" => { type: "folder", path: "files" } }
end
"#,
        )
        .unwrap();
        project.source("old");
        project.run("install").unwrap();
        project.source("candidate");
        project
    }

    fn source(&self, bytes: &str) {
        for name in ["a.md", "b.md"] {
            fs::write(self.0.join("package/files").join(name), bytes).unwrap();
        }
    }

    fn run(&self, command: &str) -> pray_core::PrayResult<()> {
        crate::run(
            vec![
                "--path".into(),
                self.0.to_str().unwrap().into(),
                command.into(),
            ],
            &mut false,
        )
    }

    fn locked(&self) -> pray_core::PrayResult<()> {
        crate::run(
            vec![
                "--path".into(),
                self.0.to_str().unwrap().into(),
                "install".into(),
                "--locked".into(),
            ],
            &mut false,
        )
    }

    fn outputs(&self) -> [String; 2] {
        ["a.md", "b.md"]
            .map(|name| fs::read_to_string(self.0.join("skills/files").join(name)).unwrap())
    }
}

impl Drop for Project {
    fn drop(&mut self) {
        fs::remove_dir_all(&self.0).unwrap();
    }
}

#[test]
fn crash_child() {
    let Some(root) = std::env::var_os("PRAY_INSTALL_TEST_ROOT") else {
        return;
    };
    AFTER_WRITE.set(Some(|| std::process::exit(91)));
    crate::run(
        vec![
            "--path".into(),
            root.into_string().unwrap(),
            "install".into(),
        ],
        &mut false,
    )
    .unwrap();
    panic!("install missed interruption");
}

#[test]
fn interrupted_install_preserves_edits_and_retries_from_exact_source() {
    let project = Project::new();
    let lock = project.0.join("Prayfile.lock");
    let original = fs::read(&lock).unwrap();
    let result = Command::new(std::env::current_exe().unwrap())
        .args([
            "--exact",
            "commands_materialize::tests::crash_child",
            "--nocapture",
        ])
        .env("PRAY_INSTALL_TEST_ROOT", &project.0)
        .output()
        .unwrap();
    assert_eq!(result.status.code(), Some(91), "{result:?}");
    assert_eq!(project.outputs(), ["candidate", "candidate"]);
    assert_eq!(fs::read(&lock).unwrap(), original);
    let edited = project.0.join("skills/files/a.md");
    fs::write(&edited, "operator").unwrap();
    #[cfg(windows)]
    {
        assert!(project
            .run("plan")
            .unwrap_err()
            .to_string()
            .contains("another pray command"));
        // Only this fixture's child has exited and been reaped. Windows cannot reclaim it yet.
        fs::remove_file(project.0.join(".pray/write-state/owner")).unwrap();
    }
    for command in ["plan", "install"] {
        assert!(project
            .run(command)
            .unwrap_err()
            .to_string()
            .contains("changed"));
        assert_eq!(project.outputs(), ["operator", "candidate"]);
        assert_eq!(fs::read(&lock).unwrap(), original);
    }
    let saved = project.0.join("saved");
    fs::rename(edited, &saved).unwrap();
    project.run("plan").unwrap();
    assert_eq!(project.outputs(), ["old", "old"]);
    assert_eq!(fs::read(&lock).unwrap(), original);
    assert!(project.locked().is_err());
    assert_eq!(project.outputs(), ["old", "old"]);
    assert_eq!(fs::read(&lock).unwrap(), original);
    project.run("install").unwrap();
    assert_eq!(project.outputs(), ["candidate", "candidate"]);
    assert_ne!(fs::read(&lock).unwrap(), original);
    project.run("verify").unwrap();
    assert_eq!(fs::read(saved).unwrap(), b"operator");
}

fn refuses_changed_inputs(command: &str) {
    for name in ["Prayfile", "Prayfile.lock", "package/files/a.md"] {
        let project = Project::new();
        let lock = project.0.join("Prayfile.lock");
        let original = fs::read(&lock).unwrap();
        let path = project.0.join(name);
        let mut edited = fs::read(&path).unwrap();
        edited.extend_from_slice(b"\n# concurrent edit\n");
        AFTER_WRITE.set(Some(match name {
            "Prayfile" => || edit("Prayfile"),
            "Prayfile.lock" => || edit("Prayfile.lock"),
            _ => || edit("package/files/a.md"),
        }));
        let error = project.run(command).expect_err(name);
        assert!(error.to_string().contains("changed"), "{error}");
        assert_eq!(fs::read(&path).unwrap(), edited);
        if path != lock {
            assert_eq!(fs::read(lock).unwrap(), original);
        }
        assert_eq!(project.outputs(), ["old", "old"]);
    }
}

fn edit(name: &str) {
    use std::io::Write;
    fs::OpenOptions::new()
        .append(true)
        .open(crate::invocation::project_root().join(name))
        .unwrap()
        .write_all(b"\n# concurrent edit\n")
        .unwrap();
}

#[test]
fn update_refuses_concurrent_input_edits() {
    refuses_changed_inputs("update");
}

#[test]
fn install_refuses_concurrent_input_edits() {
    refuses_changed_inputs("install");
}

#[test]
fn late_lock_edit_restores_replaced_and_pruned_files() {
    let project = Project::new();
    let spec = project.0.join("package/files.prayspec");
    let contents = fs::read_to_string(&spec).unwrap();
    fs::write(&spec, contents.replace(r#", "files/b.md""#, "")).unwrap();
    let lock = project.0.join("Prayfile.lock");
    let mut edited = fs::read(&lock).unwrap();
    edited.extend_from_slice(b"\n# concurrent edit\n");
    AFTER_WRITE.set(Some(|| {
        let files = crate::invocation::project_root().join("skills/files");
        assert_eq!(fs::read(files.join("a.md")).unwrap(), b"candidate");
        assert!(!files.join("b.md").exists());
        edit("Prayfile.lock");
    }));
    let error = project.run("install").unwrap_err();
    assert!(error.to_string().contains("changed"), "{error}");
    assert_eq!(fs::read(lock).unwrap(), edited);
    assert_eq!(project.outputs(), ["old", "old"]);
}

#[cfg(unix)]
#[test]
fn install_refuses_a_redirected_spec_even_with_identical_bytes() {
    let project = Project::new();
    let lock = project.0.join("Prayfile.lock");
    let original = fs::read(&lock).unwrap();
    AFTER_WRITE.set(Some(|| {
        let directory = crate::invocation::project_root().join("package");
        let spec = directory.join("files.prayspec");
        fs::rename(&spec, directory.join("saved")).unwrap();
        std::os::unix::fs::symlink("saved", spec).unwrap();
    }));
    assert!(project.run("install").is_err());
    assert_eq!(fs::read(lock).unwrap(), original);
    assert_eq!(project.outputs(), ["old", "old"]);
}

#[test]
fn locked_install_checks_the_source_again_after_recreating_a_leaf() {
    let project = Project::new();
    project.source("old");
    let missing = project.0.join("skills/files/b.md");
    fs::remove_file(&missing).unwrap();
    let lock = project.0.join("Prayfile.lock");
    let original = fs::read(&lock).unwrap();
    AFTER_WRITE.set(Some(|| edit("package/files/a.md")));
    assert!(project
        .locked()
        .unwrap_err()
        .to_string()
        .contains("changed"));
    assert!(!missing.exists());
    assert_eq!(fs::read(&lock).unwrap(), original);
    assert_eq!(
        fs::read(project.0.join("package/files/a.md")).unwrap(),
        b"old\n# concurrent edit\n"
    );
}
