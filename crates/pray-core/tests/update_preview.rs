use pray_core::update_preview::UpdatePlan;

#[test]
fn canonical_update_plan_vectors() {
    let root =
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../fixtures/update-preview");
    for case in ["actions", "empty"] {
        let read = |file: &str| std::fs::read_to_string(root.join(case).join(file)).unwrap();
        let mut plan: UpdatePlan = serde_json::from_str(&read("input.json")).unwrap();
        assert_eq!(plan.canonical_json(), read("canonical.json"));
        assert_eq!(plan.id(), read("plan").trim());
    }
}
