use super::*;

#[test]
fn target_verb_uses_past_tense_for_apply() {
    assert_eq!(
        target_verb(TargetChange::Updated, MaterializationMode::Apply),
        "updated"
    );
    assert_eq!(
        target_verb(TargetChange::Written, MaterializationMode::Apply),
        "written"
    );
}

#[test]
fn target_verb_uses_plan_tense_for_dry_run() {
    assert_eq!(
        target_verb(TargetChange::Updated, MaterializationMode::Plan),
        "would be updated"
    );
    assert_eq!(
        target_verb(TargetChange::Written, MaterializationMode::Plan),
        "would be written"
    );
}

#[test]
fn plan_lists_each_provisioned_path() {
    let preview = MaterializationPreview {
        package_lines: Vec::new(),
        lockfile: LockfileChange::Unchanged,
        targets: Vec::new(),
        provisioned: vec![
            (
                PathBuf::from(".agents/skills/audit/SKILL.md"),
                TargetChange::Written,
            ),
            (
                PathBuf::from(".agents/skills/audit/details.md"),
                TargetChange::Written,
            ),
        ],
        warnings: Vec::new(),
    };
    assert_eq!(
        preview
            .provisioned
            .iter()
            .filter(|(_, change)| *change != TargetChange::Unchanged)
            .count(),
        2
    );
    assert_eq!(
        target_verb(TargetChange::Written, MaterializationMode::Plan),
        "would be written"
    );
}
