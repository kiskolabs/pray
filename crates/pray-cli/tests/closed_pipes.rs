#[path = "install_support.rs"]
mod support;

use std::fs;
use std::io::{self, PipeWriter};
use std::process::Command;
use std::sync::LazyLock;
use support::{run_pray, temporary_directory};

// No test in this executable spawns a process until the only reader is closed.
// A concurrent spawn can otherwise keep a copy open while the CLI writes.
fn closed_pipe() -> PipeWriter {
    static WRITER: LazyLock<PipeWriter> = LazyLock::new(|| {
        let (reader, writer) = io::pipe().unwrap();
        drop(reader);
        writer
    });
    WRITER.try_clone().unwrap()
}

#[test]
fn closed_report_pipe_does_not_interrupt_project_writes() {
    let repo = temporary_directory("pray-closed-pipe");

    fs::write(
        repo.join("Prayfile"),
        "prayfile \"1\"\ncompose \"A.md\" do\n pray \"input.md\"\nend\n",
    )
    .unwrap();
    for args in [
        &["install"][..],
        &["apply"],
        &["update"],
        &["update", "--json"],
        &["manifest"],
        &["version"],
    ] {
        let before = fs::read(repo.join("A.md")).ok();
        let writes = !matches!(args[0], "version" | "manifest");
        if writes {
            fs::write(repo.join("input.md"), args.join(" ")).unwrap();
        }
        let output = Command::new(env!("CARGO_BIN_EXE_pray"))
            .args(args)
            .current_dir(&repo)
            .env("PRAY_NO_VERSION_CHECK", "1")
            .stdout(closed_pipe())
            .output()
            .unwrap();
        let data = args.contains(&"--json") || !writes;
        assert_eq!(
            output.status.code(),
            Some(i32::from(data)),
            "{args:?} {output:?}"
        );
        assert!(!repo.join(".pray/write-state/journal").exists());
        assert!(run_pray(&repo, &["verify", "--strict"]).status.success());
        if writes {
            assert_ne!(
                before,
                Some(fs::read(repo.join("A.md")).unwrap()),
                "{args:?}"
            );
        }
    }
}

#[test]
fn closed_error_pipe_preserves_usage_status() {
    let status = Command::new(env!("CARGO_BIN_EXE_pray"))
        .arg("unknown-command")
        .stderr(closed_pipe())
        .status()
        .unwrap();
    assert_eq!(status.code(), Some(2));
}

#[test]
fn required_output_reports_io_errors_when_the_reader_disconnects() {
    let repo = temporary_directory("pray-required-output");
    fs::create_dir_all(repo.join("v1")).unwrap();
    fs::write(
        repo.join("v1/index.json"),
        r#"{"spec":"prayfile-distribution-1","packages":[]}"#,
    )
    .unwrap();
    for args in [
        &["trust", "show"][..],
        &["trust", "list"],
        &["search", "missing", "--root", "."],
    ] {
        let status = Command::new(env!("CARGO_BIN_EXE_pray"))
            .args(args)
            .current_dir(&repo)
            .env("PRAY_HOME", &repo)
            .env("PRAY_NO_VERSION_CHECK", "1")
            .stdout(closed_pipe())
            .output()
            .unwrap()
            .status;
        assert_eq!(status.code(), Some(1), "{args:?}");
    }
}
