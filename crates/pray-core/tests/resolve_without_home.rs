use pray_core::resolve::resolve_project_in_context;
use pray_core::resolve_context::ResolveOptions;
use std::fs;
use std::path::PathBuf;
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};

#[test]
fn local_resolve_does_not_require_a_home_directory() {
    if std::env::var_os("PRAY_TEST_RESOLVE_WITHOUT_HOME").is_some() {
        let root = unique_temp_dir("pray-resolve-no-home");
        write_local_package(&root);
        resolve_project_in_context(&root.join("Prayfile"), &root, &ResolveOptions::default())
            .expect("resolve");
        return;
    }

    let status = Command::new(std::env::current_exe().expect("test binary"))
        .args([
            "--exact",
            "local_resolve_does_not_require_a_home_directory",
            "--nocapture",
        ])
        .env_remove("HOME")
        .env_remove("USERPROFILE")
        .env_remove("HOMEDRIVE")
        .env_remove("HOMEPATH")
        .env_remove("PRAY_HOME")
        .env_remove("PRAY_USER_HOME")
        .env("PRAY_TEST_RESOLVE_WITHOUT_HOME", "1")
        .status()
        .expect("spawn");
    assert!(status.success());
}

fn unique_temp_dir(label: &str) -> PathBuf {
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .expect("clock")
        .as_nanos();
    std::env::temp_dir().join(format!("{label}-{}-{stamp}", std::process::id()))
}

fn write_local_package(root: &std::path::Path) {
    let package_root = root.join("packages/base");
    fs::create_dir_all(&package_root).expect("dirs");
    fs::write(
        package_root.join("base.prayspec"),
        r#"
Package::Specification.new do |spec|
  spec.name = "sample/base"
  spec.version = "1.0.0"
  spec.summary = "fixture"
  spec.files = []
  spec.exports = {}
end
"#,
    )
    .expect("prayspec");
    fs::write(
        root.join("Prayfile"),
        r#"
prayfile "1"
pray "sample/base", "~> 1.0", path: "packages/base"
"#,
    )
    .expect("prayfile");
}
