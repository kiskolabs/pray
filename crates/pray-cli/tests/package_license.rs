#[path = "install_support.rs"]
mod support;

use std::fs;
use std::path::{Path, PathBuf};
use support::{read_package_archive, run_pray, temporary_directory};

fn fixture(fields: &str, files: &str) -> PathBuf {
    let root = temporary_directory("pray-license");
    fs::create_dir(root.join("pkg")).unwrap();
    fs::write(
        root.join("Prayfile"),
        "prayfile \"1\"\npray \"test/rules\", path: \"pkg\"\n",
    )
    .unwrap();
    fs::write(root.join("LICENSE"), "repository only").unwrap();
    fs::write(root.join("pkg/rules.md"), "Shared rules").unwrap();
    fs::write(root.join("pkg/LICENSE"), "Permission text").unwrap();
    if files.contains("LICENSE-extra") {
        fs::write(root.join("pkg/LICENSE-extra"), "Additional text").unwrap();
    }
    fs::write(root.join("pkg/NOTICE"), "Original credit").unwrap();
    fs::write(
        root.join("pkg/rules.prayspec"),
        format!(
            r#"Package::Specification.new do |spec|
  spec.name = "test/rules"
  spec.version = "1.0.0"
  {fields}
  spec.files = ["rules.md"{files}]
  spec.exports = {{ "rules" => {{ type: "fragment", path: "rules.md" }} }}
end
"#
        ),
    )
    .unwrap();
    root
}

fn ok(root: &Path, args: &[&str]) -> String {
    let output = run_pray(root, args);
    assert!(
        output.status.success(),
        "{args:?} {}",
        String::from_utf8_lossy(&output.stderr)
    );
    String::from_utf8(output.stdout).unwrap()
}

fn refuses(root: &Path, args: &[&str], reason: &str) {
    let output = run_pray(root, args);
    let error = String::from_utf8_lossy(&output.stderr);
    assert!(
        !output.status.success() && error.contains(reason),
        "{args:?} expected {reason}, got {error}"
    );
}

const MIT: &str = "spec.license = \"MIT\"\n  spec.authors = [\"Team\"]";
const LICENSE: &str = ", \"LICENSE\"";

#[test]
fn release_checks_declared_files_before_writing() {
    let root = fixture(MIT, "");
    for command in ["package", "publish"] {
        let mut args = vec![command];
        if command == "publish" {
            args.extend(["--root", "dist"]);
        }
        refuses(&root, &args, "LICENSE");
        args.push("--strict");
        refuses(&root, &args, "LICENSE");
        args.push("--metadata-only");
        refuses(&root, &args, "--strict");
    }
    assert!(!root.join("dist/v1").exists());
    assert!(!root.join("test-rules-1.0.0.praypkg").exists());
    ok(&root, &["package", "--metadata-only"]);
    let archive = read_package_archive(&root.join("test-rules-1.0.0.praypkg"));
    assert!(!archive.contains_key("LICENSE"));
    ok(&root, &["publish", "--root", "dist", "--metadata-only"]);
}

#[test]
fn checks_author_license_and_conversion_source() {
    for (fields, reason) in [
        ("", "spec.license"),
        (
            "spec.license = \"MIT\"\nspec.authors = [\"  \"]",
            "spec.authors",
        ),
        (
            &format!("{MIT}\nspec.modified = \"Condensed\""),
            "spec.source_code_uri",
        ),
        (&format!("{MIT}\nspec.notice = \"NOTICE\""), "NOTICE"),
    ] {
        let root = fixture(fields, LICENSE);
        refuses(&root, &["publish", "--root", "dist", "--dry-run"], reason);
        refuses(&root, &["package", "--strict"], reason);
    }
    let root = fixture(MIT, LICENSE);
    fs::write(root.join("pkg/LICENSE"), "  \n").unwrap();
    refuses(&root, &["publish", "--root", "dist"], "LICENSE");
}

#[test]
fn catalog_search_and_yank_preserve_release_details() {
    let root = fixture(
        &format!(
            r#"{MIT}
  spec.homepage = "https://docs.5ce91e"
  spec.source_code_uri = "https://src.5ce91e"
  spec.changelog_uri = "https://log.5ce91e""#
        ),
        ", \"LICENSE-extra\"",
    );
    ok(&root, &["publish", "--root", "dist"]);
    assert!(ok(&root, &["search", "rules", "--root", "dist"]).contains("MIT"));
    ok(&root, &["yank", "test/rules", "1.0.0", "--root", "dist"]);
    assert!(!ok(&root, &["search", "rules", "--root", "dist"]).contains("MIT"));
    let metadata: serde_json::Value =
        serde_json::from_slice(&fs::read(root.join("dist/v1/packages/test/rules.json")).unwrap())
            .unwrap();
    let version = &metadata["versions"][0];
    assert_eq!(version["license"], "MIT");
    assert_eq!(version["homepage"], "https://docs.5ce91e");
    assert_eq!(version["source_code_uri"], "https://src.5ce91e");
    assert_eq!(version["changelog_uri"], "https://log.5ce91e");
}

#[test]
fn consumer_inspects_locked_notices_and_detects_missing_license() {
    let root = fixture(
        r#"spec.license = "MIT"
  spec.copyright = "Rights holder"
  spec.upstream_uri = "https://original.5ce91e"
  spec.upstream_license = "MIT"
  spec.source_code_uri = "https://src.5ce91e"
  spec.modified = "Reformatted guides"
  spec.notice = "NOTICE""#,
        ", \"LICENSE\", \"NOTICE\"",
    );
    ok(&root, &["package", "--strict"]);
    let archive = read_package_archive(&root.join("test-rules-1.0.0.praypkg"));
    assert_eq!(archive["LICENSE"], "Permission text");
    assert_eq!(archive["NOTICE"], "Original credit");
    ok(&root, &["publish", "--strict", "--root", "dist"]);
    let consumer = format!(
        r#"prayfile "1"
source "dist", "git+file://{}/dist"
compose "RULES.md" do
  pray "test/rules", source: "dist"
end
"#,
        root.display()
    );
    fs::write(root.join("Prayfile"), consumer).unwrap();
    assert!(ok(&root, &["plan"]).contains("MIT"));
    assert!(!root.join("RULES.md").exists());
    assert!(ok(&root, &["install"]).contains("MIT"));
    assert!(!fs::read_to_string(root.join("RULES.md"))
        .unwrap()
        .contains("Original credit"));
    let lock = fs::read_to_string(root.join("Prayfile.lock")).unwrap();
    assert!(lock.contains("artifact_hash") && !lock.contains("Permission text"));
    let report = ok(&root, &["license"]);
    for value in [
        "test/rules",
        "1.0.0",
        "MIT",
        "https://src.5ce91e",
        "https://original.5ce91e",
        "Reformatted guides",
        "Rights holder",
        "NOTICE",
        "LICENSE",
    ] {
        assert!(report.contains(value), "{report}");
    }
    ok(&root, &["verify"]);
    let cache = fs::read_dir(root.join(".pray/cache/registry/test/rules/1.0.0"))
        .unwrap()
        .next()
        .unwrap()
        .unwrap()
        .path();
    assert_eq!(
        fs::read_to_string(cache.join("NOTICE")).unwrap(),
        "Original credit"
    );
    let receipt = cache.join(".pray-artifact-hash");
    let hash = fs::read(&receipt).unwrap();
    fs::write(&receipt, "wrong").unwrap();
    refuses(&root, &["license"], "artifact receipt");
    fs::write(receipt, hash).unwrap();
    fs::remove_file(cache.join("LICENSE")).unwrap();
    refuses(&root, &["verify"], "LICENSE");
    refuses(&root, &["license"], "LICENSE");
}

#[test]
fn strict_refuses_an_omitted_notice_and_unsafe_source_metadata() {
    let root = fixture(MIT, LICENSE);
    refuses(&root, &["publish", "--strict", "--root", "dist"], "NOTICE");
    assert!(!root.join("dist/v1").exists());
    let root = fixture(
        &format!("{MIT}\nspec.source_code_uri = \"https://user@source.5ce91e\""),
        LICENSE,
    );
    refuses(&root, &["publish", "--root", "dist"], "source_code_uri");
}

#[test]
fn preflight_covers_all_packages_and_accepts_per_package_licenses() {
    let root = fixture(MIT, LICENSE);
    let mut manifest = fs::read_to_string(root.join("Prayfile")).unwrap();
    manifest.push_str("pray \"test/other\", path: \"other\"\n");
    fs::write(root.join("Prayfile"), manifest).unwrap();
    fs::create_dir(root.join("other")).unwrap();
    fs::write(root.join("other/rules.md"), "Other guidance").unwrap();
    let spec = fs::read_to_string(root.join("pkg/rules.prayspec"))
        .unwrap()
        .replace("test/rules", "test/other")
        .replace("MIT", "Apache-2.0");
    let path = root.join("other/other.prayspec");
    fs::write(&path, spec.replace(", \"LICENSE\"", "")).unwrap();
    refuses(&root, &["publish", "--root", "dist"], "test/other");
    assert!(!root.join("dist/v1").exists());
    fs::write(&path, spec).unwrap();
    fs::write(root.join("other/LICENSE"), "Terms").unwrap();
    ok(&root, &["publish", "--root", "dist"]);
    let hits = ok(&root, &["search", "test", "--root", "dist"]);
    assert!(hits.contains("MIT") && hits.contains("Apache-2.0"));
}

#[test]
fn license_rejects_mismatched_trees_and_outside_lock_paths() {
    let root = fixture(MIT, LICENSE);
    ok(&root, &["install"]);
    assert!(ok(&root, &["license"]).contains("Source: ./pkg"));
    fs::write(root.join("pkg/LICENSE"), "changed").unwrap();
    refuses(&root, &["license"], "tree hash");
    let path = root.join("Prayfile.lock");
    let mut lock = pray_core::lockfile::read_lockfile(&path).unwrap();
    lock.package[0].path = "../outside".into();
    pray_core::lockfile::write_lockfile(&path, &lock).unwrap();
    refuses(&root, &["license"], "escapes");
}

#[test]
fn explicit_license_export_keeps_the_packaged_bytes() {
    let root = fixture(MIT, LICENSE);
    let path = root.join("pkg/rules.prayspec");
    let spec = fs::read_to_string(&path).unwrap().replace(
        "spec.exports = {",
        r#"spec.exports = { "terms" => { type: "file", path: "LICENSE" },"#,
    );
    fs::write(path, spec).unwrap();
    fs::write(
        root.join("Prayfile"),
        r#"prayfile "1"
pray "test/rules", path: "pkg", export: "terms", file: ".pray/licenses/rules/LICENSE"
"#,
    )
    .unwrap();
    ok(&root, &["install"]);
    assert_eq!(
        fs::read(root.join(".pray/licenses/rules/LICENSE")).unwrap(),
        fs::read(root.join("pkg/LICENSE")).unwrap()
    );
    ok(&root, &["verify"]);
}
