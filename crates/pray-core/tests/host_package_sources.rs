use pray_core::lockfile::build_lockfile;
use pray_core::resolve::resolve_project_with_options;
use pray_core::resolve_context::ResolveOptions;
use pray_core::source_root_locator::HostPackageLocation;
use std::collections::BTreeMap;
use std::fs;

mod host_package_fixture;
use host_package_fixture::{unique_temp_dir, write_host_prayer};

#[test]
fn resolves_host_package_sources_via_locator_overrides() {
    let root = unique_temp_dir("pray-host-overrides");
    let project = root.join("project");
    fs::create_dir_all(&project).expect("project");

    let mut host_packages = BTreeMap::new();
    for (kind, package_name, handle, prayer) in [
        ("gem", "kisko-guidance", "kisko", "working-rules"),
        ("npm", "@acme/agent-rules", "acme", "security-basics"),
        ("crate", "acme-pray-ops", "ops", "runbooks"),
        ("hex", "acme_guidance", "team", "notes"),
        ("pypi", "acme-agent-rules", "ml", "prompts"),
    ] {
        let install_root = root.join(format!("host-{kind}"));
        write_host_prayer(&install_root, handle, prayer);
        host_packages.insert(
            (kind.to_string(), package_name.to_string()),
            HostPackageLocation {
                install_root,
                version: Some(format!("1.0.0-{kind}")),
            },
        );
    }

    fs::write(
        project.join("Prayfile"),
        r#"
prayfile "1"
source "kisko", gem: "kisko-guidance"
source "acme", npm: "@acme/agent-rules"
source "ops", crate: "acme-pray-ops"
source "team", hex: "acme_guidance"
source "ml", pypi: "acme-agent-rules"
compose "AGENTS.md" do
  pray "kisko/working-rules"
  pray "acme/security-basics"
  pray "ops/runbooks"
  pray "team/notes"
  pray "ml/prompts"
end
"#,
    )
    .expect("prayfile");

    let options = ResolveOptions {
        host_packages,
        ..ResolveOptions::default()
    };
    let resolved = resolve_project_with_options(&project.join("Prayfile"), &options)
        .expect("resolve host sources");
    assert_eq!(resolved.packages.len(), 5);
    assert_eq!(
        resolved.source_revisions.get("kisko").map(String::as_str),
        Some("1.0.0-gem")
    );
    assert_eq!(
        resolved.source_revisions.get("acme").map(String::as_str),
        Some("1.0.0-npm")
    );

    let lockfile = build_lockfile(
        resolved.manifest_hash.clone(),
        None,
        &project,
        &resolved.manifest.sources,
        &resolved.manifest.targets,
        &[],
        &resolved.packages,
        &resolved.source_revisions,
        &resolved.source_host_keys,
    );
    let gem_source = lockfile
        .source
        .iter()
        .find(|source| source.name == "kisko")
        .expect("gem source");
    assert_eq!(gem_source.kind, "gem");
    assert_eq!(gem_source.url, "kisko-guidance");
    assert_eq!(gem_source.revision.as_deref(), Some("1.0.0-gem"));
    let gem_prayer = lockfile
        .package
        .iter()
        .find(|package| package.name == "kisko/working-rules")
        .unwrap();
    assert_eq!(
        gem_prayer.artifact,
        "host:gem:kisko-guidance/prayers/working-rules"
    );
}

#[test]
fn missing_host_package_names_manager_and_package() {
    let project = unique_temp_dir("pray-host-missing");
    fs::write(
        project.join("Prayfile"),
        r#"
prayfile "1"
source "kisko", gem: "missing-guidance"
compose "AGENTS.md" do
  pray "kisko/working-rules"
end
"#,
    )
    .expect("prayfile");
    let error = resolve_project_with_options(&project.join("Prayfile"), &ResolveOptions::default())
        .expect_err("missing gem");
    let message = error.to_string();
    assert!(message.contains("gem"));
    assert!(message.contains("missing-guidance"));
}

#[test]
fn npm_probe_finds_node_modules_package() {
    let project = unique_temp_dir("pray-host-npm");
    let install_root = project
        .join("node_modules")
        .join("@acme")
        .join("agent-rules");
    write_host_prayer(&install_root, "acme", "security-basics");
    fs::write(
        install_root.join("package.json"),
        r#"{"name":"@acme/agent-rules","version":"2.3.4"}"#,
    )
    .expect("package.json");
    fs::write(
        project.join("Prayfile"),
        r#"
prayfile "1"
source "acme", npm: "@acme/agent-rules"
compose "AGENTS.md" do
  pray "acme/security-basics"
end
"#,
    )
    .expect("prayfile");
    let resolved =
        resolve_project_with_options(&project.join("Prayfile"), &ResolveOptions::default())
            .expect("npm probe");
    assert_eq!(resolved.packages.len(), 1);
    assert_eq!(
        resolved.source_revisions.get("acme").map(String::as_str),
        Some("2.3.4")
    );
}
