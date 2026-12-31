mod install_support;

use install_support::{run_pray, temporary_directory};
use serde_json::Value;
use std::fs;
use std::path::{Path, PathBuf};

fn installed() -> PathBuf {
    let root = temporary_directory("pray-layout");
    fs::write(root.join("note.md"), "Ääni soi.\n").unwrap();
    fs::write(
        root.join("Prayfile"),
        "prayfile \"1\"\ncompose \"AGENTS.md\" do\n  pray \"./note.md\"\nend\n",
    )
    .unwrap();
    let result = run_pray(&root, &["install", "--offline"]);
    assert!(
        result.status.success(),
        "{}",
        String::from_utf8_lossy(&result.stderr)
    );
    root
}

fn report(root: &Path, args: &[&str]) -> Value {
    let result = run_pray(root, args);
    assert!(
        result.status.success(),
        "{}",
        String::from_utf8_lossy(&result.stderr)
    );
    let json: Value = serde_json::from_slice(&result.stdout).unwrap();
    assert_eq!(json["schema"], "pray.layout/1");
    assert!(!json.to_string().contains("Ääni"));
    json["documents"][0].clone()
}

#[test]
fn physical_bytes_and_budget_follow_actual_marker_lines() {
    let root = installed();
    let file = root.join("AGENTS.md");
    let raw = fs::read_to_string(&file).unwrap();
    let start = raw.find("Ääni").unwrap();
    let stop = raw[start..].find("<!--").unwrap() + start;
    let doc = report(&root, &["analyze", "--markers"]);
    assert_eq!(doc["bytes"], raw.len());
    assert_eq!(doc["marker_bytes"], 46);
    assert_eq!(doc["directive_bytes"], 32);
    assert_eq!(doc["reader_bytes"], raw.len() - 78);
    let span = &doc["fragments"][0];
    assert_eq!(span["package"], "local");
    assert_eq!(span["body"], serde_json::json!([start, stop]));
    assert_eq!(span["edited"], false);
    assert_eq!(span["moved"], false);
    for (limit, expected) in [
        (start, "outside"),
        (start + 1, "partial"),
        (stop, "complete"),
    ] {
        let doc = report(&root, &["analyze", "--budget", &format!("{limit}b")]);
        assert_eq!(doc["fragments"][0]["fit"], expected);
        assert_eq!(doc["fragments"][0]["reader_fit"], "complete");
    }
    assert_eq!(fs::read_to_string(&file).unwrap(), raw);
    let changed =
        format!("local\n{}", raw.trim_end().replace("Ääni", "Édit")).replace('\n', "\r\n");
    fs::write(&file, &changed).unwrap();
    let doc = report(&root, &["analyze", "--layout", "--json"]);
    assert_eq!(doc["marker_bytes"], 46);
    assert_eq!(doc["directive_bytes"], 33);
    assert_eq!(doc["fragments"][0]["edited"], true);
    assert_eq!(doc["fragments"][0]["moved"], true);
}

#[test]
fn invalid_budget_or_broken_pair_never_emits_a_partial_report() {
    let root = installed();
    for args in [
        vec!["analyze", "--budget", "8192t"],
        vec!["analyze", "--budget", "0b"],
        vec!["analyze", "--budget", "12"],
        vec!["analyze", "--base"],
        vec!["analyze", "--base", ".", "--base", "."],
        vec!["analyze", "--base", ".", "--frequency"],
        vec!["analyze", "--layout", "--format", "counts"],
        vec!["analyze", "--markers", "--frequency"],
    ] {
        let result = run_pray(&root, &args);
        assert_eq!(result.status.code(), Some(2));
        assert!(result.stdout.is_empty());
    }
    let file = root.join("AGENTS.md");
    let raw = fs::read_to_string(&file).unwrap();
    fs::write(file, &raw[..raw.rfind("<!--").unwrap()]).unwrap();
    let result = run_pray(&root, &["analyze", "--layout"]);
    assert_eq!(result.status.code(), Some(6));
    assert!(result.stdout.is_empty());
}

fn backup(root: &Path) -> PathBuf {
    let dir = temporary_directory("layout-base");
    for name in ["Prayfile.lock", "AGENTS.md"] {
        fs::copy(root.join(name), dir.join(name)).unwrap();
    }
    dir
}

#[test]
fn edit_guidance_is_locked_and_does_not_infer_history() {
    let root = temporary_directory("layout-package");
    install_support::create_fixture(&root);
    assert!(run_pray(&root, &["install", "--offline"]).status.success());
    let doc = report(&root, &["analyze", "--layout"]);
    assert_eq!(doc["history"], "unavailable");
    assert!(doc["project_regions"].is_null());
    let span = doc["fragments"]
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["export"] == "testing-basics")
        .unwrap();
    assert_eq!(span["package"], "sample/base");
    assert_eq!(span["edit_at"], "sample/base::testing-basics");
    assert_eq!(span["action"], "keep");
    assert_eq!(span["current_lines"], span["locked_lines"]);
    assert!(!doc.to_string().contains("guidance"));
}

#[test]
fn explicit_base_distinguishes_project_edits_position_and_body_drift() {
    let root = temporary_directory("layout-regions");
    for name in ["a.md", "b.md"] {
        fs::write(root.join(name), "Ääni\n").unwrap();
    }
    fs::write(root.join("Prayfile"), "prayfile \"1\"\ncompose \"AGENTS.md\", header: false do\n  pray \"./a.md\"\n  pray \"./b.md\"\nend\n").unwrap();
    assert!(run_pray(&root, &["install", "--offline"]).status.success());
    let file = root.join("AGENTS.md");
    let raw = fs::read_to_string(&file).unwrap();
    let second = raw.match_indices("<!-- pray:").nth(2).unwrap().0;
    let original = format!("{}Gap!\r\n{}", &raw[..second], &raw[second..]);
    fs::write(&file, &original).unwrap();
    let base = backup(&root);
    let args = ["analyze", "--markers", "--base", base.to_str().unwrap()];
    let doc = report(&root, &args);
    assert_eq!(doc["history"], "compared");
    assert_eq!(doc["project_regions"], serde_json::json!([]));
    let changed = format!(
        "Heading\n{}Footer",
        original
            .replacen("Ääni", "SecretBody", 1)
            .replace("Gap!", "Gap?")
    );
    fs::write(&file, &changed).unwrap();
    let doc = report(&root, &args);
    for secret in ["Heading", "Footer", "SecretBody", "Gap!", "Gap?"] {
        assert!(!doc.to_string().contains(secret));
    }
    let a = &doc["fragments"][0];
    let b = &doc["fragments"][1];
    assert_eq!(a["current_lines"], serde_json::json!([2, 4]));
    assert_eq!(a["locked_lines"], serde_json::json!([1, 3]));
    assert_eq!(a["edit_at"], "./a.md");
    assert_eq!(a["action"], "reconcile_body");
    assert_eq!(a["edited"], true);
    assert_eq!(a["moved"], true);
    assert_eq!(b["moved"], true);
    assert_eq!(b["edited"], false);
    assert_eq!(b["action"], "review_position");
    let gaps = doc["project_regions"].as_array().unwrap();
    assert_eq!(gaps.len(), 3);
    assert_eq!(gaps[0]["current"], serde_json::json!([0, 8]));
    assert_eq!(gaps[1]["after"], a["id"]);
    assert_eq!(gaps[1]["before"], b["id"]);
    let start = raw
        .split_inclusive('\n')
        .take(3)
        .map(str::len)
        .sum::<usize>();
    assert_eq!(
        gaps[1]["base"],
        serde_json::json!([start, second + "Gap!\r\n".len()])
    );
    assert_eq!(gaps[2]["after"], b["id"]);
    assert!(gaps[2]["before"].is_null());
    assert_eq!(fs::read_to_string(&file).unwrap(), changed);
    fs::write(&file, original.replacen("Ääni", "Changed", 1)).unwrap();
    let doc = report(&root, &args);
    assert_eq!(doc["fragments"][0]["moved"], false);
    assert_eq!(doc["project_regions"], serde_json::json!([]));
    let reversed = format!("{}\n{}", &raw[second..], &raw[..second]);
    fs::write(&file, reversed).unwrap();
    let result = run_pray(&root, &args);
    assert_eq!(result.status.code(), Some(6));
    assert!(result.stdout.is_empty());
    assert!(String::from_utf8_lossy(&result.stderr).contains("order"));
}

#[test]
fn comparison_never_authorizes_recovery_or_conceals_marker_loss() {
    let root = installed();
    let base = backup(&root);
    let lock = fs::read(root.join("Prayfile.lock")).unwrap();
    let args = ["analyze", "--layout", "--base", base.to_str().unwrap()];
    let file = root.join("AGENTS.md");
    let intact = fs::read(&file).unwrap();
    report(&root, &args);
    for path in [base.join("AGENTS.md"), file.clone()] {
        fs::write(&path, "Only project text").unwrap();
        let result = run_pray(&root, &args);
        assert_eq!(result.status.code(), Some(6));
        assert!(result.stdout.is_empty());
        if path == file {
            for command in ["plan", "install"] {
                assert!(!run_pray(&root, &[command, "--offline"]).status.success());
                assert_eq!(fs::read_to_string(&file).unwrap(), "Only project text");
                assert_eq!(fs::read(root.join("Prayfile.lock")).unwrap(), lock);
            }
        }
        fs::write(path, &intact).unwrap();
    }
    let other = installed();
    fs::write(other.join("note.md"), "Unrelated\n").unwrap();
    assert!(run_pray(&other, &["install", "--offline"]).status.success());
    let result = run_pray(
        &root,
        &["analyze", "--layout", "--base", other.to_str().unwrap()],
    );
    assert_eq!(result.status.code(), Some(6));
    assert!(result.stdout.is_empty());
}

#[test]
fn unreadable_locked_text_cannot_disappear_into_skipped_files() {
    let root = installed();
    fs::write(root.join("AGENTS.md"), [0xff]).unwrap();
    let result = run_pray(&root, &["analyze", "--layout", "--base", "missing"]);
    assert_eq!(result.status.code(), Some(6));
    assert!(result.stdout.is_empty());
    assert!(String::from_utf8_lossy(&result.stderr).contains("AGENTS.md"));
}

#[cfg(unix)]
#[test]
fn comparison_rejects_redirected_files_and_excess_lines() {
    let root = installed();
    let base = backup(&root);
    let path = base.join("AGENTS.md");
    let args = ["analyze", "--base", base.to_str().unwrap()];
    fs::write(&path, "\n".repeat(250_001)).unwrap();
    let result = run_pray(&root, &args);
    assert!(!result.status.success());
    assert!(String::from_utf8_lossy(&result.stderr).contains("analysis limit"));
    assert!(result.stdout.is_empty());
    fs::remove_file(&path).unwrap();
    std::os::unix::fs::symlink(root.join("AGENTS.md"), &path).unwrap();
    let result = run_pray(&root, &args);
    assert!(!result.status.success());
    assert!(result.stdout.is_empty());
}
