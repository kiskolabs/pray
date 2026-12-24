use jsonschema::Validator;
use pray_core::lockfile::read_lockfile;
use pray_core::manifest::parse_manifest;
use pray_core::package_spec::parse_package_spec;
use pray_core::registry::{RegistryIndex, RegistryPackageMetadata, RegistryPackageVersion};
use std::fs;
use std::path::{Path, PathBuf};

fn workspace_root() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..")
}

fn schema_path(name: &str) -> PathBuf {
    workspace_root().join("schema").join(name)
}

fn load_validator(schema_name: &str) -> Validator {
    let path = schema_path(schema_name);
    let schema_text = fs::read_to_string(&path).unwrap_or_else(|error| {
        panic!("read schema {}: {error}", path.display());
    });
    let schema_json: serde_json::Value =
        serde_json::from_str(&schema_text).expect("parse schema json");
    Validator::new(&schema_json).expect("compile schema")
}

fn assert_valid(validator: &Validator, value: &serde_json::Value, label: &str) {
    let errors: Vec<String> = validator
        .iter_errors(value)
        .map(|error| error.to_string())
        .collect();
    assert!(
        errors.is_empty(),
        "schema validation failed for {label}: {errors:?}"
    );
}

fn lockfile_to_json(path: &Path) -> serde_json::Value {
    let lockfile = read_lockfile(path).expect("read lockfile");
    serde_json::to_value(lockfile).expect("serialize lockfile to json")
}

#[test]
fn example_lockfiles_validate_against_lockfile_schema() {
    let validator = load_validator("lockfile.schema.json");
    for relative_path in [
        "examples/simple-project/Prayfile.lock",
        "examples/team-workflow/Prayfile.lock",
        "examples/customized-render/Prayfile.lock",
        "Prayfile.lock",
    ] {
        let path = workspace_root().join(relative_path);
        if !path.exists() {
            continue;
        }
        let value = lockfile_to_json(&path);
        assert_valid(&validator, &value, relative_path);
    }
}

#[test]
fn parsed_example_manifests_validate_against_manifest_schema() {
    let validator = load_validator("manifest.schema.json");
    for relative_path in [
        "examples/simple-project/Prayfile",
        "examples/team-workflow/Prayfile",
        "examples/customized-render/Prayfile",
        "Prayfile",
    ] {
        let path = workspace_root().join(relative_path);
        if !path.exists() {
            continue;
        }
        let manifest_text = fs::read_to_string(&path).expect("read prayfile");
        let manifest = parse_manifest(&manifest_text).expect("parse prayfile");
        let value = serde_json::to_value(manifest.canonicalized()).expect("serialize manifest");
        assert_valid(&validator, &value, relative_path);
    }
}

#[test]
fn exclusive_local_file_is_rejected_by_the_parser() {
    let error = parse_manifest(
        r#"
prayfile "1"
pray ".agents/zshrc", file: ".zshrc"
"#,
    )
    .expect_err("local file:");
    assert!(error.to_string().contains("file:"));
}

#[test]
fn manifest_schema_rejects_non_fail_conflict() {
    let validator = load_validator("manifest.schema.json");
    let path = workspace_root().join("examples/simple-project/Prayfile");
    let manifest_text = fs::read_to_string(&path).expect("read prayfile");
    let manifest = parse_manifest(&manifest_text).expect("parse prayfile");
    let mut value = serde_json::to_value(manifest.canonicalized()).expect("serialize manifest");
    value["render"]["conflict"] = serde_json::json!("warn");
    assert!(
        !validator.is_valid(&value),
        "manifest schema should reject conflict warn"
    );
}

#[test]
fn parsed_example_package_spec_validates_against_package_schema() {
    let validator = load_validator("package.schema.json");
    let path = workspace_root().join("examples/simple-project/prayers/base/sample-base.prayspec");
    let package_text = fs::read_to_string(&path).expect("read prayspec");
    let package_spec = parse_package_spec(&package_text).expect("parse prayspec");
    let value = serde_json::to_value(package_spec.canonicalized()).expect("serialize package spec");
    assert_valid(&validator, &value, path.to_str().expect("utf-8 path"));
}

#[test]
fn package_schema_accepts_omitted_version() {
    let validator = load_validator("package.schema.json");
    let package_spec = parse_package_spec(
        r#"
Package::Specification.new do |spec|
  spec.name = "project"
  spec.files = ["exports/project.md"]
end
"#,
    )
    .expect("parse");
    let value = serde_json::to_value(package_spec.canonicalized()).expect("serialize");
    assert!(value.get("version").is_none());
    assert_valid(&validator, &value, "unversioned path package");
}

#[test]
fn registry_metadata_validates_against_registry_schema() {
    let validator = load_validator("registry.schema.json");
    let metadata = RegistryPackageMetadata {
        name: "sample/base".to_string(),
        versions: vec![RegistryPackageVersion {
            version: "1.0.0".to_string(),
            artifact: "v1/artifacts/sample/base/1.0.0/package.praypkg".to_string(),
            artifact_hash: Some(
                "sha256:0000000000000000000000000000000000000000000000000000000000000000"
                    .to_string(),
            ),
            tree_hash: Some(
                "sha256:1111111111111111111111111111111111111111111111111111111111111111"
                    .to_string(),
            ),
            yanked: false,
            targets: vec!["tool_a".to_string()],
            exports: vec!["testing-basics".to_string()],
            signer: None,
            signer_fingerprint: None,
            signer_public_key: None,
            published_at: None,
            signature: None,
            links: pray_core::registry::PackageLinks {
                license: Some("MIT".into()),
                ..Default::default()
            },
            derived_metadata: None,
        }],
    };
    let value = serde_json::to_value(metadata).expect("serialize registry metadata");
    assert_valid(&validator, &value, "registry package metadata");

    let index = RegistryIndex {
        spec: "pray-registry-v1".to_string(),
        packages: vec!["sample/base".to_string()],
    };
    let index_value = serde_json::to_value(index).expect("serialize registry index");
    assert!(
        !validator.is_valid(&index_value),
        "registry package schema should not accept registry index documents"
    );
}

#[test]
fn registry_schema_requires_canonical_publish_timestamp() {
    let validator = load_validator("registry.schema.json");
    let base = serde_json::json!({
        "name": "sample/base",
        "versions": [{
            "version": "1.0.0",
            "artifact": "v1/artifacts/sample/base/1.0.0/package.praypkg"
        }]
    });

    for timestamp in [serde_json::json!(0), serde_json::json!(253_402_300_799_u64)] {
        let mut value = base.clone();
        value["versions"][0]["published_at"] = timestamp;
        assert!(validator.is_valid(&value), "valid timestamp: {value}");
    }
    for timestamp in [
        serde_json::json!("1"),
        serde_json::json!(1.5),
        serde_json::json!(-1),
        serde_json::Value::Null,
        serde_json::json!(253_402_300_800_u64),
    ] {
        let mut value = base.clone();
        value["versions"][0]["published_at"] = timestamp;
        assert!(!validator.is_valid(&value), "invalid timestamp: {value}");
    }
}

#[test]
fn registry_schema_rejects_upstream_on_package_version() {
    let validator = load_validator("registry.schema.json");
    let mut value = serde_json::json!({
        "name": "fork/base",
        "versions": [{
            "version": "1.0.0",
            "artifact": "v1/artifacts/fork/base/1.0.0/package.praypkg"
        }]
    });
    assert_valid(&validator, &value, "fork metadata without upstream");
    value["versions"][0]["upstream"] = serde_json::json!({
        "name": "sample/base",
        "constraint": "~> 1.4"
    });
    assert!(
        !validator.is_valid(&value),
        "catalog JSON must not echo spec.upstream: {value}"
    );
}

#[test]
fn distribution_config_validates_against_schema() {
    let validator = load_validator("distribution.schema.json");
    let empty = serde_json::json!({
        "spec": "pray-distribution-config-1",
        "protocols": []
    });
    assert_valid(&validator, &empty, "empty protocols");
    let torrent = serde_json::json!({
        "spec": "pray-distribution-config-1",
        "protocols": ["torrent"]
    });
    assert_valid(&validator, &torrent, "torrent protocol");
    let unknown = serde_json::json!({
        "spec": "pray-distribution-config-1",
        "protocols": ["ipfs"]
    });
    assert!(
        !validator.is_valid(&unknown),
        "schema should reject unknown protocol names"
    );
}

#[test]
fn input_contract_models_validate() {
    let root = workspace_root().join("fixtures/render/inputs");
    let manifest = parse_manifest(&fs::read_to_string(root.join("Prayfile")).unwrap()).unwrap();
    let spec =
        parse_package_spec(&fs::read_to_string(root.join("packages/base/base.prayspec")).unwrap())
            .unwrap();
    assert_valid(
        &load_validator("manifest.schema.json"),
        &serde_json::to_value(manifest).unwrap(),
        "input manifest",
    );
    let validator = load_validator("package.schema.json");
    let mut model = serde_json::to_value(spec).unwrap();
    assert_valid(&validator, &model, "input package");
    for (field, invalid) in [
        ("max_length", serde_json::json!(2147483648u64)),
        ("min_length", serde_json::json!(2147483648u64)),
        ("pattern", serde_json::json!("ä")),
    ] {
        let mut bad = model.clone();
        bad["types"]["Code"][field] = invalid;
        assert!(!validator.is_valid(&bad), "{field}");
    }
    model["exports"]["note"]
        .as_object_mut()
        .unwrap()
        .remove("inputs");
    assert!(!validator.is_valid(&model));
}
