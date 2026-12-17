use super::*;

#[test]
fn merges_text_content_by_line_without_changing_binary_rules() {
    let fixtures: Vec<serde_json::Value> =
        serde_json::from_str(include_str!("../../../fixtures/fork-line-merge.json")).unwrap();
    for fixture in fixtures {
        let label = fixture["label"].as_str().unwrap();
        let tree = |key: &str| {
            BTreeMap::from([(
                "SKILL.md".to_string(),
                fixture[key].as_str().unwrap().as_bytes().to_vec(),
            )])
        };
        let result = merge_content_files(&tree("base"), &tree("upstream"), &tree("local"));
        if fixture.get("merged").is_some() {
            assert_eq!(
                result.unwrap_or_else(|error| panic!("{label}: {error}")),
                tree("merged")
            );
        } else {
            let error = result.expect_err(label).to_string();
            assert!(error.contains("SKILL.md"), "{label}: {error}");
            assert!(
                error.contains(fixture["conflict"].as_str().unwrap()),
                "{label}: {error}"
            );
        }
    }
}

#[test]
fn treats_invalid_utf8_as_binary_even_when_edits_are_on_separate_lines() {
    let tree = |bytes: &[u8]| BTreeMap::from([("raw.dat".to_string(), bytes.to_vec())]);
    let base = tree(b"First\n\xff\nLast\n");
    let upstream = tree(b"First\n\xff\nUpstream last\n");
    let local = tree(b"Local first\n\xff\nLast\n");

    let conflicts = try_merge_content_files(&base, &upstream, &local).expect_err("binary conflict");
    assert_eq!(conflicts, ["raw.dat"]);
}

#[test]
fn try_merge_reports_would_conflict_paths_without_writing() {
    let old = BTreeMap::from([("README.md".to_string(), b"old".to_vec())]);
    let new = BTreeMap::from([("README.md".to_string(), b"new".to_vec())]);
    let local = BTreeMap::from([("README.md".to_string(), b"brand".to_vec())]);
    let paths = try_merge_content_files(&old, &new, &local).expect_err("conflict");
    assert_eq!(paths, vec!["README.md".to_string()]);
}

#[test]
fn clean_replica_takes_new_tree() {
    let old = BTreeMap::from([("exports/a.md".to_string(), b"old".to_vec())]);
    let new = BTreeMap::from([("exports/a.md".to_string(), b"new".to_vec())]);
    let merged = merge_content_files(&old, &new, &old).expect("merge");
    assert_eq!(
        merged.get("exports/a.md").map(Vec::as_slice),
        Some(&b"new"[..])
    );
}

#[test]
fn local_edit_against_upstream_change_conflicts() {
    let old = BTreeMap::from([("exports/a.md".to_string(), b"old".to_vec())]);
    let new = BTreeMap::from([("exports/a.md".to_string(), b"new".to_vec())]);
    let local = BTreeMap::from([("exports/a.md".to_string(), b"edit".to_vec())]);
    let error = merge_content_files(&old, &new, &local).expect_err("conflict");
    assert!(error.to_string().contains("exports/a.md"));
}

#[test]
fn merge_lists_every_conflicting_path() {
    let old = BTreeMap::from([
        ("README.md".to_string(), b"old readme".to_vec()),
        ("docs/guide.md".to_string(), b"baseline".to_vec()),
        ("exports/a.md".to_string(), b"old".to_vec()),
    ]);
    let new = BTreeMap::from([
        ("README.md".to_string(), b"new readme".to_vec()),
        ("docs/guide.md".to_string(), b"replacement".to_vec()),
        ("exports/a.md".to_string(), b"new".to_vec()),
    ]);
    let local = BTreeMap::from([
        ("README.md".to_string(), b"local readme".to_vec()),
        ("docs/guide.md".to_string(), b"baseline".to_vec()),
        ("exports/a.md".to_string(), b"edit".to_vec()),
    ]);
    let paths = try_merge_content_files(&old, &new, &local).expect_err("conflict");
    assert_eq!(paths, ["README.md", "exports/a.md"]);
    let message =
        upstream_merge_conflict_message("fork/base", "sample/base", "1.4.3", "1.4.4", &paths);
    assert!(message.contains("fork/base"));
    assert!(message.contains("sample/base 1.4.3 to 1.4.4"));
    assert!(message.contains("README.md"));
    assert!(message.contains("exports/a.md"));
    assert!(message.contains("upstream_merge_conflict"));
    assert!(message.contains("pray update --latest"));
}

#[test]
fn local_edit_kept_when_upstream_unchanged() {
    let old = BTreeMap::from([("exports/a.md".to_string(), b"old".to_vec())]);
    let local = BTreeMap::from([("exports/a.md".to_string(), b"edit".to_vec())]);
    let merged = merge_content_files(&old, &old, &local).expect("merge");
    assert_eq!(
        merged.get("exports/a.md").map(Vec::as_slice),
        Some(&b"edit"[..])
    );
}

#[test]
fn fork_deleted_file_conflicts_when_upstream_changes_it() {
    let old = BTreeMap::from([("exports/drop.md".to_string(), b"old".to_vec())]);
    let new = BTreeMap::from([("exports/drop.md".to_string(), b"new".to_vec())]);
    let local = BTreeMap::new();
    let paths = try_merge_content_files(&old, &new, &local).expect_err("conflict");
    assert!(paths.contains(&"exports/drop.md".to_string()));
}

#[test]
fn both_sides_deleted_omits_path() {
    let old = BTreeMap::from([("exports/drop.md".to_string(), b"old".to_vec())]);
    let new = BTreeMap::new();
    let local = BTreeMap::new();
    let merged = merge_content_files(&old, &new, &local).expect("merge");
    assert!(!merged.contains_key("exports/drop.md"));
}

#[test]
fn fork_deleted_stays_deleted_when_upstream_unchanged() {
    let old = BTreeMap::from([("exports/drop.md".to_string(), b"old".to_vec())]);
    let local = BTreeMap::new();
    let merged = merge_content_files(&old, &old, &local).expect("merge");
    assert!(!merged.contains_key("exports/drop.md"));
}

#[test]
fn exact_constraint_rewrites_to_new_version() {
    assert_eq!(next_upstream_constraint("= 1.4.3", "1.4.4"), "= 1.4.4");
    assert_eq!(next_upstream_constraint("1.4.3", "1.4.4"), "= 1.4.4");
    assert_eq!(next_upstream_constraint("~> 1.4", "1.4.4"), "~> 1.4");
}

#[test]
fn conflict_report_bounds_and_escapes_text_from_many_files() {
    let tree = |side: &str| {
        let line = format!("{side} escape=\u{1b}{}end", "é".repeat(8192));
        (0..25)
            .map(|index| (format!("file-{index:02}.md"), line.as_bytes().to_vec()))
            .collect()
    };
    let conflict = merge_content_files(&tree("base"), &tree("upstream"), &tree("local"))
        .unwrap_err()
        .to_string();
    assert!(conflict.len() < 8 * 1024 + 128);
    assert!(conflict.contains("file-00.md"));
    assert!(conflict.contains("conflicts omitted"));
    assert!(conflict.contains("escape=\\u001b"));
    assert!(!conflict.contains('\u{1b}'));
    assert!(!conflict.contains("éend"));
}
