use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

static COUNTER: AtomicUsize = AtomicUsize::new(0);

fn run_pray(repo: &Path, arguments: &[&str]) -> std::process::Output {
    Command::new(env!("CARGO_BIN_EXE_pray"))
        .args(arguments)
        .current_dir(repo)
        .env_remove("PRAY_PATH")
        .env_remove("PRAY_FILE_PATH")
        .env_remove("PRAY_ENV")
        .output()
        .expect("run pray")
}

fn temporary_directory(prefix: &str) -> PathBuf {
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .expect("clock")
        .as_nanos();
    let suffix = COUNTER.fetch_add(1, Ordering::SeqCst);
    let path = std::env::temp_dir().join(format!("{prefix}-{stamp}-{suffix}"));
    fs::create_dir_all(&path).expect("temp dir");
    path
}

#[test]
fn missing_prayfile_exits_nonzero() {
    let repo = temporary_directory("pray-missing-manifest");
    let output = run_pray(&repo, &["install"]);
    assert!(!output.status.success());
    assert!(matches!(output.status.code(), Some(1) | Some(3)));
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(
        stderr.contains("Prayfile") || stderr.contains("manifest") || stderr.contains("No such"),
        "unexpected stderr: {stderr}"
    );
}

#[test]
fn unknown_command_exits_usage() {
    let repo = temporary_directory("pray-unknown-command");
    let output = run_pray(&repo, &["not-a-real-command"]);
    assert_eq!(output.status.code(), Some(2));
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(stderr.contains("usage error:"));
}

#[test]
fn missing_search_selector_value_exits_usage() {
    let repo = temporary_directory("pray-search-usage");
    let output = run_pray(&repo, &["search", "base", "--root"]);
    assert_eq!(output.status.code(), Some(2));
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(stderr.contains("--root requires a value"));
}

#[test]
fn search_selector_does_not_consume_the_next_flag_as_its_value() {
    let repo = temporary_directory("pray-search-adjacent-flag");
    let output = run_pray(
        &repo,
        &["search", "base", "--root", "--url", "https://example.test"],
    );
    assert_eq!(output.status.code(), Some(2));
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(stderr.contains("--root requires a value"));
}

#[test]
fn legacy_target_output_agent_emit_deprecation_warnings() {
    let repo = temporary_directory("pray-deprecation-warn");
    fs::create_dir_all(repo.join("packages/base/exports")).expect("dirs");
    fs::write(
        repo.join("packages/base/base.prayspec"),
        r#"
Package::Specification.new do |spec|
  spec.name = "sample/base"
  spec.version = "1.0.0"
  spec.files = ["README.md", "exports/basics.md"]
  spec.exports = {
    "basics" => { type: "fragment", path: "exports/basics.md", summary: "basics" }
  }
end
"#,
    )
    .expect("prayspec");
    fs::write(repo.join("packages/base/README.md"), "readme\n").expect("readme");
    fs::write(repo.join("packages/base/exports/basics.md"), "basics\n").expect("export");
    fs::write(
        repo.join("Prayfile"),
        r#"
prayfile "1"
target :tool_a do
  output "INSTRUCTIONS.md"
end
agent "sample/base", path: "packages/base"
"#,
    )
    .expect("Prayfile");

    let output = run_pray(&repo, &["tree"]);
    assert!(
        output.status.success(),
        "tree failed: {}",
        String::from_utf8_lossy(&output.stderr)
    );
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(stderr.contains("`target` is deprecated"));
    assert!(stderr.contains("`output` is deprecated"));
    assert!(stderr.contains("`agent` is deprecated"));
    assert!(stderr.contains("version 2"));
}

#[test]
fn dependency_cycle_exits_resolution() {
    let repo = temporary_directory("pray-cli-cycle");
    for name in ["alpha", "beta"] {
        let other = if name == "alpha" { "beta" } else { "alpha" };
        let package_root = repo.join(format!("packages/{name}"));
        fs::create_dir_all(package_root.join("exports")).expect("dirs");
        fs::write(
            package_root.join(format!("{name}.prayspec")),
            format!(
                r#"
Package::Specification.new do |spec|
  spec.name = "sample/{name}"
  spec.version = "1.0.0"
  spec.files = ["README.md", "exports/{name}.md"]
  spec.exports = {{
    "{name}" => {{ type: "fragment", path: "exports/{name}.md", summary: "{name}" }}
  }}
  spec.add_dependency "sample/{other}", "~> 1.0"
end
"#
            ),
        )
        .expect("prayspec");
        fs::write(package_root.join("README.md"), "readme\n").expect("readme");
        fs::write(package_root.join(format!("exports/{name}.md")), "body\n").expect("export");
    }
    fs::write(
        repo.join("Prayfile"),
        r#"
prayfile "1"
target :tool_a do
  output "INSTRUCTIONS.md"
end
pray "sample/alpha", path: "packages/alpha"
pray "sample/beta", path: "packages/beta"
"#,
    )
    .expect("Prayfile");

    let output = run_pray(&repo, &["tree"]);
    assert!(!output.status.success());
    assert_eq!(output.status.code(), Some(3));
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(
        stderr.contains("dependency cycle detected"),
        "unexpected stderr: {stderr}"
    );
}

#[cfg(unix)]
#[test]
fn rejects_non_unicode_arguments_without_echoing_them() {
    use std::os::unix::ffi::OsStrExt;
    let output = Command::new(env!("CARGO_BIN_EXE_pray"))
        .arg("--path")
        .arg(std::ffi::OsStr::from_bytes(b"private-argument-\xff"))
        .arg("manifest")
        .output()
        .unwrap();
    assert_eq!(output.status.code(), Some(2));
    assert!(!String::from_utf8_lossy(&output.stderr).contains("private-argument"));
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
        let (reader, writer) = std::io::pipe().unwrap();
        drop(reader);
        let output = Command::new(env!("CARGO_BIN_EXE_pray"))
            .args(args)
            .current_dir(&repo)
            .env("PRAY_NO_VERSION_CHECK", "1")
            .stdout(writer)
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
    let (reader, writer) = std::io::pipe().unwrap();
    drop(reader);
    let status = Command::new(env!("CARGO_BIN_EXE_pray"))
        .arg("unknown-command")
        .stderr(writer)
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
        let (reader, writer) = std::io::pipe().unwrap();
        drop(reader);
        let status = Command::new(env!("CARGO_BIN_EXE_pray"))
            .args(args)
            .current_dir(&repo)
            .env("PRAY_HOME", &repo)
            .env("PRAY_NO_VERSION_CHECK", "1")
            .stdout(writer)
            .output()
            .unwrap()
            .status;
        assert_eq!(status.code(), Some(1), "{args:?}");
    }
}

#[test]
fn formatting_preserves_the_output_byte_limit() {
    let repo = temporary_directory("pray-fmt-limits");
    fs::write(repo.join("input.md"), "å".repeat(100)).unwrap();
    for target in [
        "target :test, output: [\"test.md\"], max_bytes: 150 do\nend",
        "target :test do\n  output \"test.md\"\n  max_bytes 150\nend",
    ] {
        let path = repo.join("Prayfile");
        fs::write(
            &path,
            format!("prayfile \"1\"\n{target}\nlocal \"input.md\", at: :start\n"),
        )
        .unwrap();
        assert_eq!(run_pray(&repo, &["plan"]).status.code(), Some(5));
        let formatted = run_pray(&repo, &["fmt"]);
        assert!(formatted.status.success(), "{formatted:?}");
        let once = fs::read(&path).unwrap();
        assert!(run_pray(&repo, &["fmt"]).status.success());
        assert_eq!(fs::read(&path).unwrap(), once);
        assert_eq!(run_pray(&repo, &["plan"]).status.code(), Some(5));
        fs::write(repo.join("input.md"), "ok").unwrap();
        assert!(run_pray(&repo, &["plan"]).status.success());
        fs::write(repo.join("input.md"), "å".repeat(100)).unwrap();
    }
}
