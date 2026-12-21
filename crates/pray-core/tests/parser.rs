use pray_core::manifest::{parse_manifest, DestinationEntry};
use pray_core::package_spec::parse_package_spec;
use pray_core::PrayError;

#[test]
fn parses_minimal_manifest_example() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
source "default", "https://agents.7c3e9a1b"
target :tool_a do
  output "INSTRUCTIONS.md"
  skills ".agents/skills"
end
agent "sample/base", "~> 1.4",
  exports: ["testing-basics", "security-basics"]
local ".agents/project.md"
render mode: :managed,
  conflict: :fail,
  churn: :minimal
"#,
    )
    .expect("manifest parses");

    assert_eq!(manifest.prayfile_version, "1");
    assert_eq!(manifest.sources[0].name, "default");
    assert_eq!(manifest.targets[0].name, "tool_a");
    assert_eq!(
        manifest.targets[0].outputs,
        vec!["INSTRUCTIONS.md".to_string()]
    );
    assert_eq!(manifest.packages[0].name, "sample/base");
    assert_eq!(manifest.local[0].path, ".agents/project.md");
    assert_eq!(manifest.render.mode, "managed");
}

#[test]
fn merges_repeated_packages_without_changing_declaration_order() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
compose "AGENTS.md" do
  pray "sample/base", "*", export: "first"
  pray "sample/other", "*"
  pray "sample/base", "~> 1.0", export: "second"
end
"#,
    )
    .expect("manifest parses");

    let package_names = manifest
        .packages
        .iter()
        .map(|package| package.name.as_str())
        .collect::<Vec<_>>();
    assert_eq!(package_names, vec!["sample/base", "sample/other"]);
    assert_eq!(manifest.packages[0].constraint, "~> 1.0");
    assert_eq!(manifest.packages[0].exports, vec!["first", "second"]);
    assert_eq!(
        manifest.targets[0].entries,
        vec![
            DestinationEntry::Package {
                name: "sample/base".to_string(),
            },
            DestinationEntry::Package {
                name: "sample/other".to_string(),
            },
        ]
    );
}

#[test]
fn parses_minimal_package_spec_example() {
    let package = parse_package_spec(
        r#"
Package::Specification.new do |spec|
  spec.name = "sample/base"
  spec.version = "1.4.3"
  spec.summary = "shared guidance"
  spec.files = ["README.md", "exports/testing-basics.md"]
  spec.exports = {
    "testing-basics" => {
      type: "fragment",
      path: "exports/testing-basics.md",
      summary: "Testing guidance"
    }
  }
  spec.add_dependency "sample/common", "~> 1.0"
end
"#,
    )
    .expect("package spec parses");

    assert_eq!(package.name, "sample/base");
    assert_eq!(package.version, "1.4.3");
    assert_eq!(
        package.files,
        vec![
            "README.md".to_string(),
            "exports/testing-basics.md".to_string()
        ]
    );
    assert_eq!(
        package.exports["testing-basics"].path,
        "exports/testing-basics.md"
    );
    assert_eq!(package.dependencies[0].name, "sample/common");
}

#[test]
fn parses_package_spec_without_version() {
    let package = parse_package_spec(
        r#"
Package::Specification.new do |spec|
  spec.name = "project"
  spec.files = ["exports/project.md"]
  spec.exports = {
    "project" => {
      type: "fragment",
      path: "exports/project.md"
    }
  }
end
"#,
    )
    .expect("package spec parses");

    assert_eq!(package.name, "project");
    assert_eq!(package.version, "");
    assert_eq!(package.recorded_version(), "local");
    let value = serde_json::to_value(&package).expect("json");
    assert!(value.get("version").is_none());
}

#[test]
fn parses_package_spec_maintainers_and_pray_version_alias() {
    let package = parse_package_spec(
        r#"
Package::Specification.new do |spec|
  spec.name = "sample/base"
  spec.version = "1.4.3"
  spec.authors = ["Pat"]
  spec.maintainers = ["Kim", "Alex"]
  spec.pray_version = ">= 0.1"
  spec.files = ["README.md"]
end
"#,
    )
    .expect("package spec parses");

    assert_eq!(package.authors, vec!["Pat".to_string()]);
    assert_eq!(
        package.maintainers,
        vec!["Alex".to_string(), "Kim".to_string()]
    );
    assert_eq!(package.prayfile_version.as_deref(), Some(">= 0.1"));
}

#[test]
fn parses_package_spec_upstream() {
    let package = parse_package_spec(
        r#"
Package::Specification.new do |spec|
  spec.name = "fork/base"
  spec.version = "1.0.0"
  spec.files = ["README.md"]
  spec.upstream "sample/base", "~> 1.4"
end
"#,
    )
    .expect("package spec parses");

    let upstream = package.upstream.expect("upstream");
    assert_eq!(upstream.name, "sample/base");
    assert_eq!(upstream.constraint, "~> 1.4");
}

#[test]
fn canonicalizes_related_prayer_references() {
    let package = parse_package_spec(
        r#"
Package::Specification.new do |spec|
  spec.name = "sample/review"
  spec.related = ["sample/testing", " ../security ", "/shared/accessibility", "https://prayers.a403e82c/incident?view=full#response", "sample/testing"]
  spec.files = ["README.md"]
end
"#,
    )
    .expect("related prayers parse");

    assert_eq!(
        package.related,
        vec![
            "../security",
            "/shared/accessibility",
            "https://prayers.a403e82c/incident?view=full#response",
            "sample/testing",
        ]
    );
}

#[test]
fn rejects_ambiguous_related_prayer_references() {
    for reference in [
        "testing",
        "sample/testing?latest",
        "sample\\testing",
        "https://user@prayers.a403e82c/testing",
    ] {
        let text = format!(
            "Package::Specification.new do |spec|\n  spec.name = \"sample/review\"\n  spec.related = [\"{reference}\"]\n  spec.files = [\"README.md\"]\nend\n"
        );
        let error = parse_package_spec(&text).expect_err("invalid related reference should fail");
        assert!(error.to_string().contains("related prayer"));
    }
}

#[test]
fn does_not_repeat_rejected_related_reference_credentials() {
    let error = parse_package_spec(
        r#"
Package::Specification.new do |spec|
  spec.name = "sample/review"
  spec.related = ["https://private-user@prayers.a403e82c/testing"]
  spec.files = ["README.md"]
end
"#,
    )
    .expect_err("credential-bearing related reference should fail");

    assert!(!error.to_string().contains("private-user"));
}

#[test]
fn rejects_legacy_associated_prayers_field() {
    let error = parse_package_spec(
        r#"
Package::Specification.new do |spec|
  spec.name = "sample/review"
  spec.associated_prayers = ["sample/testing"]
  spec.files = ["README.md"]
end
"#,
    )
    .expect_err("legacy field should fail");

    assert!(error.to_string().contains("unsupported assignment"));
}

#[test]
fn rejects_duplicate_package_spec_upstream() {
    let error = parse_package_spec(
        r#"
Package::Specification.new do |spec|
  spec.name = "fork/base"
  spec.version = "1.0.0"
  spec.files = ["README.md"]
  spec.upstream "sample/base", "~> 1.4"
  spec.upstream "sample/other", "~> 2.0"
end
"#,
    )
    .expect_err("duplicate upstream should fail");

    assert!(error
        .to_string()
        .contains("upstream may only be declared once"));
}

#[test]
fn preserves_package_declaration_order() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
agent "sample/zebra", "~> 1.0"
agent "sample/alpha", "~> 1.0"
agent "sample/middle", "~> 1.0"
"#,
    )
    .expect("manifest parses");

    assert_eq!(
        manifest
            .packages
            .iter()
            .map(|package| package.name.as_str())
            .collect::<Vec<_>>(),
        vec!["sample/zebra", "sample/alpha", "sample/middle"]
    );
}

#[test]
fn parses_git_source_keyword_form() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
source "amkisko", git: "https://github.com/amkisko/prayers"
agent "amkisko/working-rules", "~> 1.0", source: "amkisko"
"#,
    )
    .expect("manifest parses");

    assert_eq!(manifest.sources.len(), 1);
    assert_eq!(manifest.sources[0].name, "amkisko");
    assert_eq!(manifest.sources[0].kind, "git");
    assert_eq!(
        manifest.sources[0].url,
        "git+https://github.com/amkisko/prayers"
    );
}

#[test]
fn parses_git_source_subdir_keyword() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
source "dist", git: "https://github.com/example/prayers", subdir: "prayers"
"#,
    )
    .expect("manifest parses");

    assert_eq!(manifest.sources[0].subdir.as_deref(), Some("prayers"));
}

#[test]
fn parses_git_source_distribution_alias() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
source "amkisko", git: "https://github.com/amkisko/prayers", distribution: "prayers/v1"
"#,
    )
    .expect("manifest parses");

    assert_eq!(manifest.sources[0].subdir.as_deref(), Some("prayers/v1"));
}

#[test]
fn parses_git_source_rev_and_tag() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
source "pinned", git: "https://github.com/example/prayers", rev: "abc123def456"
source "tagged", git: "https://github.com/example/prayers", tag: "v1.0.0"
"#,
    )
    .expect("manifest parses");

    assert_eq!(manifest.sources[0].rev.as_deref(), Some("abc123def456"));
    assert_eq!(manifest.sources[0].tag, None);
    assert_eq!(manifest.sources[1].tag.as_deref(), Some("v1.0.0"));
    assert_eq!(manifest.sources[1].rev, None);
}

#[test]
fn bare_package_version_is_exact_pin() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
agent "sample/base", "1.0.0"
"#,
    )
    .expect("manifest parses");

    assert_eq!(manifest.packages[0].constraint, "=1.0.0");
}

#[test]
fn package_declaration_round_trips_through_formatter() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
agent "sample/base", "~> 1.0", source: "amkisko", exports: ["testing-basics", "security-basics"]
"#,
    )
    .expect("manifest parses");

    let formatted = pray_core::manifest::format_package_declaration(&manifest.packages[0]);
    assert_eq!(
        formatted,
        r#"pray "sample/base", "~> 1.0", source: "amkisko", exports: ["testing-basics", "security-basics"]"#
    );
    let reparsed = parse_manifest(&format!("prayfile \"1\"\n{formatted}\n")).expect("reparses");
    assert_eq!(reparsed.packages[0], manifest.packages[0]);
}

#[test]
fn parses_pray_ssh_source_url() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
source "team", "pray+ssh://pray@prayers.internal:2222/var/lib/pray"
agent "sample/base", "1.0.0", source: :team
"#,
    )
    .expect("manifest parses");

    assert_eq!(manifest.sources.len(), 1);
    assert_eq!(manifest.sources[0].name, "team");
    assert_eq!(manifest.sources[0].kind, "pray_ssh");
    assert_eq!(
        manifest.sources[0].url,
        "pray+ssh://pray@prayers.internal:2222/var/lib/pray"
    );
}

#[test]
fn parses_pray_symbol_block() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
pray do
  support_email "contact@pray-fixture.7c3e9a1b"
  security_email "security@pray-fixture.7c3e9a1b"
end
pray "sample/base", "~> 1.0"
"#,
    )
    .expect("manifest parses");

    assert_eq!(
        manifest
            .symbols
            .get("support_email")
            .and_then(serde_json::Value::as_str),
        Some("contact@pray-fixture.7c3e9a1b")
    );
    assert_eq!(
        manifest
            .symbols
            .get("security_email")
            .and_then(serde_json::Value::as_str),
        Some("security@pray-fixture.7c3e9a1b")
    );
}

#[test]
fn rejects_duplicate_pray_symbols() {
    let error = parse_manifest(
        r#"
prayfile "1"
pray do
  support_email "a@pray-fixture.7c3e9a1b"
  support_email "b@pray-fixture.7c3e9a1b"
end
"#,
    )
    .expect_err("duplicate symbols should fail");

    match error {
        PrayError::Parse { message, .. } => {
            assert!(message.contains("duplicate pray symbol"));
        }
        other => panic!("unexpected error: {other:?}"),
    }
}

#[test]
fn parses_ruby_surface_pray_brace_and_call_parens() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
pray{support_email("contact@pray-fixture.7c3e9a1b");security_email("security@pray-fixture.7c3e9a1b")}
compose("AGENTS.md"){
  pray "sample/base", "~> 1.0"
}
"#,
    )
    .expect("manifest parses");

    assert_eq!(
        manifest
            .symbols
            .get("support_email")
            .and_then(serde_json::Value::as_str),
        Some("contact@pray-fixture.7c3e9a1b")
    );
    assert_eq!(
        manifest
            .symbols
            .get("security_email")
            .and_then(serde_json::Value::as_str),
        Some("security@pray-fixture.7c3e9a1b")
    );
    assert_eq!(manifest.targets.len(), 1);
    assert_eq!(manifest.targets[0].name, "compose:AGENTS.md");
    assert_eq!(manifest.targets[0].outputs, vec!["AGENTS.md".to_string()]);
    assert_eq!(manifest.packages[0].name, "sample/base");
}

#[test]
fn parses_ruby_surface_semicolon_do_end_one_liner() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
pray do; support_email("a@pray-fixture.7c3e9a1b"); security_email("b@pray-fixture.7c3e9a1b"); end
"#,
    )
    .expect("manifest parses");

    assert_eq!(
        manifest
            .symbols
            .get("support_email")
            .and_then(serde_json::Value::as_str),
        Some("a@pray-fixture.7c3e9a1b")
    );
    assert_eq!(
        manifest
            .symbols
            .get("security_email")
            .and_then(serde_json::Value::as_str),
        Some("b@pray-fixture.7c3e9a1b")
    );
}

#[test]
fn rejects_manifest_without_prayfile_version() {
    let error = parse_manifest(
        r#"
target :tool_a do
  output "INSTRUCTIONS.md"
end
"#,
    )
    .expect_err("manifest should reject missing version");

    match error {
        PrayError::Manifest(message) => {
            assert!(message.contains("missing prayfile version"));
        }
        other => panic!("unexpected error: {other:?}"),
    }
}

#[test]
fn rejects_package_spec_without_end() {
    let error = parse_package_spec(
        r#"
Package::Specification.new do |spec|
  spec.name = "sample/base"
"#,
    )
    .expect_err("package spec should reject missing end");

    match error {
        PrayError::Parse { kind, message } => {
            assert_eq!(kind, "prayspec");
            assert!(message.contains("missing 'end'"));
        }
        other => panic!("unexpected error: {other:?}"),
    }
}

#[test]
fn parses_compose_tree_and_file_keyword_forms() {
    use pray_core::manifest::{DestinationEntry, DestinationMode, ExportRole};

    let manifest = parse_manifest(
        r#"
prayfile "1"
source "amkisko", git: "https://github.com/amkisko/prayers", distribution: "prayers"

compose "AGENTS.md" do
  pray ".agents/project.md"
  pray "amkisko/working-rules", "~> 2.0"
  use "amkisko/docs-conventions", "~> 2.0"
end

tree ".agents/skills" do
  pray "amkisko/engineering-audit", "~> 2.0"
  pray "amkisko/dependency-policy", "~> 2.0"
end

pray "amkisko/community-security", "~> 1.0", file: "SECURITY.md"
file "CODE_OF_CONDUCT.md" do
  pray "amkisko/community-code-of-conduct", "~> 1.0"
end

render mode: :managed, conflict: :fail, churn: :minimal
"#,
    )
    .expect("manifest parses");

    assert_eq!(manifest.targets.len(), 2);
    assert_eq!(manifest.targets[0].mode, DestinationMode::Compose);
    assert!(manifest.targets[0].scoped);
    assert_eq!(manifest.targets[0].outputs, vec!["AGENTS.md".to_string()]);
    assert_eq!(
        manifest.targets[0].entries,
        vec![
            DestinationEntry::Local {
                path: ".agents/project.md".to_string()
            },
            DestinationEntry::Package {
                name: "amkisko/working-rules".to_string()
            },
            DestinationEntry::Package {
                name: "amkisko/docs-conventions".to_string()
            },
        ]
    );
    assert_eq!(manifest.targets[1].mode, DestinationMode::Tree);
    assert_eq!(
        manifest.targets[1].skills,
        vec![".agents/skills".to_string()]
    );

    let security = manifest
        .packages
        .iter()
        .find(|package| package.name == "amkisko/community-security")
        .expect("security package");
    assert_eq!(security.file.as_deref(), Some("SECURITY.md"));
    assert!(security.bound);
    assert!(security.roles.contains(&ExportRole::File));

    let conduct = manifest
        .packages
        .iter()
        .find(|package| package.name == "amkisko/community-code-of-conduct")
        .expect("conduct package");
    assert_eq!(conduct.file.as_deref(), Some("CODE_OF_CONDUCT.md"));

    let local = manifest
        .local
        .iter()
        .find(|entry| entry.path == ".agents/project.md")
        .expect("local path");
    assert!(local.bound);

    let shared = manifest
        .packages
        .iter()
        .find(|package| package.name == "amkisko/dependency-policy")
        .expect("dependency-policy");
    assert!(shared.roles.contains(&ExportRole::Folder));
}

#[test]
fn parses_legacy_consumer_shape_unchanged() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
source "amkisko", git: "https://github.com/amkisko/prayers", distribution: "prayers"

target :cursor do
  output "AGENTS.md"
  skills ".agents/skills"
end

agent "amkisko/working-rules", "~> 2.0", export: "working-rules"
local ".agents/project.md", at: :start
render mode: :managed, conflict: :fail, churn: :minimal
"#,
    )
    .expect("legacy manifest parses");

    assert_eq!(manifest.targets[0].name, "cursor");
    assert!(!manifest.targets[0].scoped);
    assert_eq!(manifest.targets[0].outputs, vec!["AGENTS.md".to_string()]);
    assert_eq!(
        manifest.targets[0].skills,
        vec![".agents/skills".to_string()]
    );
    assert_eq!(
        manifest.packages[0].exports,
        vec!["working-rules".to_string()]
    );
    assert!(!manifest.packages[0].bound);
    assert_eq!(manifest.local[0].position, "start");
    assert!(!manifest.local[0].bound);
}

#[test]
fn merges_duplicate_package_roles_across_compose_and_tree() {
    use pray_core::manifest::ExportRole;

    let manifest = parse_manifest(
        r#"
prayfile "1"
compose "AGENTS.md" do
  pray "amkisko/dependency-policy", "~> 2.0"
end
tree ".agents/skills" do
  pray "amkisko/dependency-policy", "~> 2.0"
end
"#,
    )
    .expect("manifest parses");

    assert_eq!(manifest.packages.len(), 1);
    assert!(manifest.packages[0].roles.contains(&ExportRole::Fragment));
    assert!(manifest.packages[0].roles.contains(&ExportRole::Folder));
}

#[test]
fn rejects_render_section_markers_and_line_endings() {
    for field in ["section_markers: false", "line_endings: :lf"] {
        let error = parse_manifest(&format!(
            r#"
prayfile "1"
compose "AGENTS.md" do
end
render {field}
"#
        ))
        .expect_err(field);
        assert!(
            error.to_string().contains("does not accept"),
            "{field}: {error}"
        );
    }
}

#[test]
fn rejects_render_mode_other_than_managed() {
    let error = parse_manifest(
        r#"
prayfile "1"
compose "AGENTS.md" do
end
render mode: :check
"#,
    )
    .expect_err("mode");
    assert!(error.to_string().contains("not implemented"));
}

#[test]
fn parses_compose_header_override() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
compose "CONTRIBUTING.md", header: false do
  pray "sample/community", "~> 1.0"
end
"#,
    )
    .expect("manifest parses");
    assert_eq!(manifest.targets[0].header, Some(false));
}

#[test]
fn rejects_unknown_compose_keyword() {
    let error = parse_manifest(
        r#"
prayfile "1"
compose "AGENTS.md", markers: :html do
end
"#,
    )
    .expect_err("markers");
    assert!(error.to_string().contains("does not accept"));
}

#[test]
fn rejects_local_path_inside_tree() {
    let error = parse_manifest(
        r#"
prayfile "1"
tree ".agents/skills" do
  pray "sample/audit", "~> 2.0"
  pray ".agents/local-skills"
end
"#,
    )
    .expect_err("tree local");
    assert!(error.to_string().contains("compose"));
}

#[test]
fn rejects_local_exclusive_file() {
    let error = parse_manifest(
        r#"
prayfile "1"
pray ".agents/zshrc", file: ".zshrc"
"#,
    )
    .expect_err("local file:");
    assert!(
        error.to_string().contains("file:"),
        "expected file: refusal, got: {error}"
    );
}

#[test]
fn rejects_file_block_with_a_local_path() {
    let error = parse_manifest(
        r#"
prayfile "1"
file ".gitignore" do
  pray ".agents/gitignore"
end
"#,
    )
    .expect_err("file block local");
    assert!(
        error.to_string().contains("package"),
        "expected package requirement, got: {error}"
    );
}

#[test]
fn rejects_a_file_block_without_a_pray_declaration() {
    let error = parse_manifest(
        r#"
prayfile "1"
file "SECURITY.md" do
end
"#,
    )
    .expect_err("empty file block");
    assert!(
        error.to_string().contains("requires a pray package"),
        "expected package requirement, got: {error}"
    );
}

#[test]
fn rejects_bare_local_path_outside_compose() {
    let error = parse_manifest(
        r#"
prayfile "1"
pray ".agents/project.md"
"#,
    )
    .expect_err("top-level local");
    assert!(error.to_string().contains("compose"));
    assert!(!error.to_string().contains("tree"));
}

#[test]
fn unqualified_pray_name_is_a_package() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
source "local", path: "prayers"
compose "AGENTS.md" do
  pray "project"
  pray ".agents/project.md"
end
pray "notes"
"#,
    )
    .expect("manifest parses");
    assert!(manifest
        .packages
        .iter()
        .any(|package| package.name == "project"));
    assert!(manifest
        .packages
        .iter()
        .any(|package| package.name == "notes"));
    assert!(manifest
        .local
        .iter()
        .any(|entry| entry.path == ".agents/project.md"));
}

#[test]
fn parses_host_package_source_keywords() {
    let manifest = parse_manifest(
        r#"
prayfile "1"
source "kisko", gem: "kisko-guidance"
source "acme", npm: "@acme/agent-rules", subdir: "guidance"
source "ops", crate: "acme-pray-ops"
source "team", hex: "acme_guidance"
source "ml", pypi: "acme-agent-rules"
"#,
    )
    .expect("manifest parses");
    assert_eq!(manifest.sources[0].kind, "gem");
    assert_eq!(manifest.sources[0].url, "kisko-guidance");
    assert_eq!(manifest.sources[1].kind, "npm");
    assert_eq!(manifest.sources[1].url, "@acme/agent-rules");
    assert_eq!(manifest.sources[1].subdir.as_deref(), Some("guidance"));
    assert_eq!(manifest.sources[2].kind, "crate");
    assert_eq!(manifest.sources[3].kind, "hex");
    assert_eq!(manifest.sources[4].kind, "pypi");
}

#[test]
fn rejects_host_source_combined_with_path() {
    let error = parse_manifest(
        r#"
prayfile "1"
source "kisko", gem: "kisko-guidance", path: "prayers"
"#,
    )
    .expect_err("combined");
    assert!(error.to_string().contains("cannot combine"));
}

#[test]
fn rejects_invalid_host_sources() {
    for declaration in [
        r#"source "rules", "https://registry.7c3e9a1b", npm: "guidance""#,
        r#"source "rules", npm: "guidance", subdir: """#,
        r#"source "rules", npm: "guidance", subdir: "C:\guidance""#,
        r#"source "rules", npm: "guidance", subdir: "C:guidance""#,
        r#"source "rules", npm: "@acme""#,
        r#"source "rules", pypi: "" "#,
        r#"source "rules", gem: :guidance"#,
    ] {
        assert!(
            parse_manifest(&format!("prayfile \"1\"\n{declaration}")).is_err(),
            "{declaration}"
        );
    }
}
