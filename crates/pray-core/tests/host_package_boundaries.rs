mod host_package_fixture;

use host_package_fixture::{unique_temp_dir, write_host_prayer};
use pray_core::resolve::resolve_project_with_options;
use pray_core::resolve_context::ResolveOptions;
use std::fs;
use std::process::Command;

#[test]
fn skips_unused_host_sources() {
    let project = unique_temp_dir("pray-host-boundary");
    let manifest = project.join("Prayfile");
    fs::write(
        &manifest,
        "prayfile \"1\"\nsource \"unused\", npm: \"missing-guidance\"\n",
    )
    .unwrap();
    let resolved = resolve_project_with_options(&manifest, &ResolveOptions::default()).unwrap();
    assert!(resolved.source_revisions.is_empty());
}

#[test]
fn rejects_missing_host_prayers_directory_with_source_identity() {
    let project = unique_temp_dir("pray-host-boundary");
    fs::create_dir_all(project.join("node_modules/guidance")).unwrap();
    let manifest = project.join("Prayfile");
    fs::write(
        &manifest,
        "prayfile \"1\"\nsource \"rules\", npm: \"guidance\"\npray \"rules/notes\"\n",
    )
    .unwrap();
    let error = resolve_project_with_options(&manifest, &ResolveOptions::default()).unwrap_err();
    assert!(error.to_string().contains("npm package guidance"));
}

#[cfg(unix)]
#[test]
fn rejects_a_link_in_the_host_prayers_path() {
    let project = unique_temp_dir("pray-host-boundary");
    let install_root = project.join("node_modules/guidance");
    write_host_prayer(&install_root, "rules", "notes");
    fs::rename(
        install_root.join("prayers"),
        install_root.join("local-prayers"),
    )
    .unwrap();
    std::os::unix::fs::symlink("local-prayers", install_root.join("prayers")).unwrap();
    let manifest = project.join("Prayfile");
    fs::write(
        &manifest,
        "prayfile \"1\"\nsource \"rules\", npm: \"guidance\"\npray \"rules/notes\"\n",
    )
    .unwrap();
    let error = resolve_project_with_options(&manifest, &ResolveOptions::default()).unwrap_err();
    assert!(error.to_string().contains("symbolic link"));
}

#[test]
fn resolves_a_host_crate_from_the_cargo_lock() {
    let project = unique_temp_dir("pray-host-boundary");
    let root = project.as_path();
    let dependency = root.join("guide");
    for package in [root, &dependency] {
        fs::create_dir_all(package.join("src")).unwrap();
        fs::write(package.join("src/lib.rs"), "").unwrap();
    }
    fs::write(root.join("Cargo.toml"), "[package]\nname = 'consumer'\nversion = '0.1.0'\n[dependencies]\nguide = {path = 'guide'}\n").unwrap();
    fs::write(
        dependency.join("Cargo.toml"),
        "[package]\nname = 'guide'\nversion = '1.2.3'\n",
    )
    .unwrap();
    assert!(Command::new("cargo")
        .args(["generate-lockfile", "--offline"])
        .current_dir(root)
        .output()
        .unwrap()
        .status
        .success());
    write_host_prayer(&dependency, "rules", "notes");
    let manifest = root.join("Prayfile");
    fs::write(
        &manifest,
        "prayfile \"1\"\nsource \"rules\", crate: \"guide\"\npray \"rules/notes\"\n",
    )
    .unwrap();
    let resolved = resolve_project_with_options(&manifest, &ResolveOptions::default()).unwrap();
    assert_eq!(resolved.source_revisions["rules"], "1.2.3");
}
