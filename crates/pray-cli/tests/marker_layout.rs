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
