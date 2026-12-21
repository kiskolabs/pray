use pray_core::{manifest::parse_manifest, package_spec::parse_package_spec};
const MANIFEST: &str = include_str!("../../../fixtures/render/inputs/Prayfile");
const SPEC: &str = include_str!("../../../fixtures/render/inputs/packages/base/base.prayspec");

#[test]
fn accepts_contract_and_typed_binds() {
    let manifest = serde_json::to_value(parse_manifest(MANIFEST).unwrap()).unwrap();
    assert_eq!(manifest["symbols"]["enabled"], false);
    assert_eq!(
        manifest["export_binds"]["sample/base"]["note"]["name"],
        "winner"
    );
    let spec = serde_json::to_value(parse_package_spec(SPEC).unwrap()).unwrap();
    let contract: serde_json::Value = serde_json::from_str(include_str!(
        "../../../testdata/shared/inputs/contract.json"
    ))
    .unwrap();
    assert_eq!(
        serde_json::json!({
            "types": spec["types"], "inputs": spec["inputs"], "exports": {"note":spec["exports"]["note"]["inputs"]}
        }),
        contract
    );
}

#[test]
fn full_render_checks_exclusive_files() {
    let path = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../fixtures/render/inputs/Prayfile");
    let mut project = pray_core::resolve::resolve_project(&path).unwrap();
    project.manifest.symbols.remove("count");
    assert!(matches!(
        pray_core::render::render_project(&project),
        Err(pray_core::PrayError::Render(_))
    ));
}

#[test]
fn rejects_bad_schemas_and_literals() {
    let cases: Vec<[String; 2]> =
        serde_json::from_str(include_str!("../../../testdata/shared/inputs/invalid.json")).unwrap();
    for [from, to] in cases {
        assert!(
            parse_package_spec(&SPEC.replace(&from, &to)).is_err(),
            "{to}"
        );
    }
    for bad in ["nil", "{}", "[[]]"] {
        assert!(parse_manifest(&MANIFEST.replace("false", bad)).is_err());
    }
    assert!(parse_manifest(&MANIFEST.replace(":declared", ":other")).is_err());
}
