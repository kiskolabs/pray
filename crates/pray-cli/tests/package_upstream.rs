#[path = "install_support.rs"]
mod support;

use serde_json::Value;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Output};

use support::{create_add_fixture, run_pray, temporary_directory};

fn assert_success(output: &Output, label: &str) {
    assert!(
        output.status.success(),
        "{label} failed: {}",
        String::from_utf8_lossy(&output.stderr)
    );
}

fn git(directory: &Path, arguments: &[&str]) -> Output {
    Command::new("git")
        .current_dir(directory)
        .args(arguments)
        .output()
        .expect("run git")
}

fn init_distribution(distribution: &Path) {
    assert_success(&git(distribution, &["init", "-b", "main"]), "git init");
    assert_success(
        &git(distribution, &["config", "user.name", "Pray Test"]),
        "git user.name",
    );
    assert_success(
        &git(
            distribution,
            &["config", "user.email", "pray@pray-catalog.b90a33ce"],
        ),
        "git user.email",
    );
    assert_success(
        &git(distribution, &["config", "commit.gpgsign", "false"]),
        "git gpgsign",
    );
    assert_success(&git(distribution, &["add", "-A"]), "git add");
    assert_success(
        &git(distribution, &["commit", "-m", "initial distribution"]),
        "git commit",
    );
}

fn write_fork_package(catalog: &Path, source: &Path, upstream_constraint: &str) {
    let root = catalog.join("packages/fork-base");
    fs::create_dir_all(root.join("exports")).expect("fork directories");
    fs::copy(source.join("packages/base/LICENSE"), root.join("LICENSE")).unwrap();
    fs::copy(
        source.join("packages/base/README.md"),
        root.join("README.md"),
    )
    .expect("copy readme");
    fs::copy(
        source.join("packages/base/exports/testing-basics.md"),
        root.join("exports/testing-basics.md"),
    )
    .expect("copy testing");
    fs::write(
        root.join("fork-base.prayspec"),
        format!(
            r#"
Package::Specification.new do |spec|
  spec.name = "fork/base"
  spec.source_code_uri = "https://fork.5ce91e"
  spec.version = "1.0.0"
  spec.summary = "forked guidance"
  spec.license = "MIT"
  spec.authors = ["Test publisher"]
  spec.files = ["LICENSE", "README.md", "exports/testing-basics.md"]
  spec.exports = {{
    "testing-basics" => {{
      type: "fragment",
      path: "exports/testing-basics.md",
      summary: "Testing guidance"
    }}
  }}
  spec.upstream "sample/base", "{constraint}"
end
"#,
            constraint = upstream_constraint
        ),
    )
    .expect("write fork prayspec");
}

fn write_empty_fork_package(catalog: &Path, upstream_constraint: &str) {
    let root = catalog.join("packages/fork-base");
    fs::create_dir_all(&root).expect("fork directories");
    fs::write(
        root.join("fork-base.prayspec"),
        format!(
            r#"
Package::Specification.new do |spec|
  spec.name = "fork/base"
  spec.version = "1.0.0"
  spec.summary = "forked guidance"
  spec.files = []
  spec.upstream "sample/base", "{constraint}"
end
"#,
            constraint = upstream_constraint
        ),
    )
    .expect("write empty fork prayspec");
}

fn write_fork_prayfile(catalog: &Path, distribution: &Path) {
    fs::write(
        catalog.join("Prayfile"),
        format!(
            r#"
prayfile "1"
source "sample", "git+file://{distribution}"
target :tool_a do
  output "INSTRUCTIONS.md"
end
agent "fork/base", "~> 1.0", path: "packages/fork-base"
render mode: :managed, conflict: :fail, churn: :minimal
"#,
            distribution = distribution.display()
        ),
    )
    .expect("write fork Prayfile");
}

fn bump_upstream_version(source: &Path) {
    fs::write(
        source.join("packages/base/sample-base.prayspec"),
        r#"
Package::Specification.new do |spec|
  spec.name = "sample/base"
  spec.version = "1.4.4"
  spec.summary = "shared guidance"
  spec.license = "MIT"
  spec.authors = ["Test publisher"]
  spec.files = ["LICENSE", "README.md", "exports/testing-basics.md"]
  spec.exports = {
    "testing-basics" => {
      type: "fragment",
      path: "exports/testing-basics.md",
      summary: "Testing guidance"
    }
  }
end
"#,
    )
    .expect("rewrite upstream prayspec");
    fs::write(
        source.join("packages/base/exports/testing-basics.md"),
        "Testing guidance v2\n",
    )
    .expect("rewrite upstream export");
}

#[test]
fn update_replaces_clean_fork_from_locked_upstream() {
    let workspace = temporary_directory("pray-package-upstream");
    let source_repo = workspace.join("source");
    let distribution_repo = workspace.join("distribution");
    let prayers_root = distribution_repo.join("prayers");
    let catalog_repo = workspace.join("catalog");
    fs::create_dir_all(&source_repo).expect("source workspace");
    fs::create_dir_all(&distribution_repo).expect("distribution workspace");
    fs::create_dir_all(&catalog_repo).expect("catalog workspace");

    create_add_fixture(&source_repo);
    assert_success(
        &run_pray(
            &source_repo,
            &["add", "sample/base", "--path", "packages/base"],
        ),
        "add base",
    );
    assert_success(
        &run_pray(
            &source_repo,
            &[
                "publish",
                "--root",
                prayers_root.to_str().expect("distribution path"),
            ],
        ),
        "publish base",
    );
    init_distribution(&distribution_repo);

    write_fork_package(&catalog_repo, &source_repo, "~> 1.4");
    write_fork_prayfile(&catalog_repo, &distribution_repo);
    assert_success(&run_pray(&catalog_repo, &["install"]), "install fork");
    let lockfile = fs::read_to_string(catalog_repo.join("Prayfile.lock")).expect("lockfile");
    assert!(
        lockfile.contains("sample/base"),
        "install should record upstream name:\n{lockfile}"
    );
    assert!(
        lockfile.contains("1.4.3"),
        "install should lock upstream 1.4.3:\n{lockfile}"
    );

    bump_upstream_version(&source_repo);
    assert_success(
        &run_pray(
            &source_repo,
            &[
                "publish",
                "--root",
                prayers_root.to_str().expect("distribution path"),
            ],
        ),
        "publish base 1.4.4",
    );
    assert_success(&git(&distribution_repo, &["add", "-A"]), "git add bump");
    assert_success(
        &git(&distribution_repo, &["commit", "-m", "publish 1.4.4"]),
        "git commit bump",
    );

    let update = run_pray(&catalog_repo, &["update"]);
    assert_success(&update, "update fork");
    let testing =
        fs::read_to_string(catalog_repo.join("packages/fork-base/exports/testing-basics.md"))
            .expect("fork export");
    assert_eq!(testing, "Testing guidance v2\n");
    let fork_spec = fs::read_to_string(catalog_repo.join("packages/fork-base/fork-base.prayspec"))
        .expect("spec");
    assert!(fork_spec.contains("fork/base"));
    assert!(fork_spec.contains("1.0.0"));
    let updated_lock = fs::read_to_string(catalog_repo.join("Prayfile.lock")).expect("lockfile");
    assert!(
        updated_lock.contains("1.4.4"),
        "update should lock upstream 1.4.4:\n{updated_lock}"
    );
    assert!(
        fork_spec.contains("exports/testing-basics.md"),
        "refresh should list upstream content:\n{fork_spec}"
    );
    let package = run_pray(&catalog_repo, &["package"]);
    assert_success(&package, "package after refresh");
    assert!(catalog_repo.join("fork-base-1.0.0.praypkg").is_file());
}

fn catalog_after_upstream_bump(constraint: &str) -> PathBuf {
    let workspace = temporary_directory("pray-package-upstream");
    let source_repo = workspace.join("source");
    let distribution_repo = workspace.join("distribution");
    let prayers_root = distribution_repo.join("prayers");
    let catalog_repo = workspace.join("catalog");
    fs::create_dir_all(&source_repo).expect("source workspace");
    fs::create_dir_all(&distribution_repo).expect("distribution workspace");
    fs::create_dir_all(&catalog_repo).expect("catalog workspace");

    create_add_fixture(&source_repo);
    assert_success(
        &run_pray(
            &source_repo,
            &["add", "sample/base", "--path", "packages/base"],
        ),
        "add base",
    );
    assert_success(
        &run_pray(
            &source_repo,
            &[
                "publish",
                "--root",
                prayers_root.to_str().expect("distribution path"),
            ],
        ),
        "publish base",
    );
    init_distribution(&distribution_repo);

    write_fork_package(&catalog_repo, &source_repo, constraint);
    write_fork_prayfile(&catalog_repo, &distribution_repo);
    assert_success(&run_pray(&catalog_repo, &["install"]), "install fork");

    bump_upstream_version(&source_repo);
    assert_success(
        &run_pray(
            &source_repo,
            &[
                "publish",
                "--root",
                prayers_root.to_str().expect("distribution path"),
            ],
        ),
        "publish base 1.4.4",
    );
    assert_success(&git(&distribution_repo, &["add", "-A"]), "git add bump");
    assert_success(
        &git(&distribution_repo, &["commit", "-m", "publish 1.4.4"]),
        "git commit bump",
    );
    catalog_repo
}

#[test]
fn update_keeps_exact_upstream_pin_until_latest() {
    let catalog = catalog_after_upstream_bump("= 1.4.3");
    let update = run_pray(&catalog, &["update"]);
    assert_success(&update, "update exact pin");
    let testing = fs::read_to_string(catalog.join("packages/fork-base/exports/testing-basics.md"))
        .expect("fork export");
    assert_eq!(testing, "Testing guidance\n");
    let spec =
        fs::read_to_string(catalog.join("packages/fork-base/fork-base.prayspec")).expect("spec");
    assert!(spec.contains("= 1.4.3"), "exact pin should stay:\n{spec}");
    let lockfile = fs::read_to_string(catalog.join("Prayfile.lock")).expect("lockfile");
    assert!(
        lockfile.contains("1.4.3"),
        "update should keep upstream 1.4.3:\n{lockfile}"
    );
    assert!(
        !lockfile.contains("1.4.4"),
        "update should not lock 1.4.4:\n{lockfile}"
    );

    let latest = run_pray(&catalog, &["update", "--latest"]);
    assert_success(&latest, "update --latest exact pin");
    let testing = fs::read_to_string(catalog.join("packages/fork-base/exports/testing-basics.md"))
        .expect("fork export");
    assert_eq!(testing, "Testing guidance v2\n");
    let spec =
        fs::read_to_string(catalog.join("packages/fork-base/fork-base.prayspec")).expect("spec");
    assert!(
        spec.contains("= 1.4.4"),
        "latest should rewrite pin:\n{spec}"
    );
    let lockfile = fs::read_to_string(catalog.join("Prayfile.lock")).expect("lockfile");
    assert!(
        lockfile.contains("1.4.4"),
        "update --latest should lock upstream 1.4.4:\n{lockfile}"
    );
}

#[test]
fn update_latest_dry_run_does_not_rewrite_upstream_pin() {
    let catalog = catalog_after_upstream_bump("= 1.4.3");
    let preview = run_pray(&catalog, &["update", "--latest", "--dry-run", "--diff"]);
    assert_success(&preview, "update --latest --dry-run");
    let stdout = String::from_utf8_lossy(&preview.stdout);
    assert!(
        stdout.contains("fork/base upstream"),
        "dry-run should name the fork pin:\n{stdout}"
    );
    let spec =
        fs::read_to_string(catalog.join("packages/fork-base/fork-base.prayspec")).expect("spec");
    assert!(
        spec.contains("= 1.4.3"),
        "dry-run should not write spec:\n{spec}"
    );
    let testing = fs::read_to_string(catalog.join("packages/fork-base/exports/testing-basics.md"))
        .expect("fork export");
    assert_eq!(testing, "Testing guidance\n");
    assert!(stdout.contains("+Testing guidance v2"));
    let id = stdout
        .lines()
        .last()
        .unwrap()
        .strip_prefix("plan: ")
        .unwrap();
    assert_success(
        &run_pray(&catalog, &["update", "--latest", "--expect", id]),
        "apply reviewed latest",
    );
}

#[test]
fn update_latest_dry_run_lists_would_conflict_path_fork_paths() {
    let catalog = catalog_after_upstream_bump("~> 1.4");
    fs::write(
        catalog.join("packages/fork-base/README.md"),
        "branded readme\n",
    )
    .expect("brand readme");
    fs::write(
        catalog.join("packages/fork-base/exports/testing-basics.md"),
        "branded testing\n",
    )
    .expect("brand testing");
    let json = run_pray(&catalog, &["update", "--latest", "--dry-run", "--json"]);
    assert!(!json.status.success());
    let report: serde_json::Value = serde_json::from_slice(&json.stdout).unwrap();
    assert_eq!(report["conflicts"], true);
    assert!(report["plan_id"].is_null());
    let preview = run_pray(&catalog, &["update", "--latest", "--dry-run"]);
    assert!(
        !preview.status.success(),
        "dry-run should fail closed on would-conflict"
    );
    let stdout = String::from_utf8_lossy(&preview.stdout);
    let stderr = String::from_utf8_lossy(&preview.stderr);
    assert!(
        stdout.contains("would-conflict") || stderr.contains("upstream_merge_conflict"),
        "dry-run should list would-conflict paths:\nstdout={stdout}\nstderr={stderr}"
    );
    assert!(
        stderr.contains("exports/testing-basics.md")
            || stdout.contains("exports/testing-basics.md"),
        "dry-run should name conflicting paths:\nstdout={stdout}\nstderr={stderr}"
    );
    let testing = fs::read_to_string(catalog.join("packages/fork-base/exports/testing-basics.md"))
        .expect("fork export");
    assert_eq!(testing, "branded testing\n");
}

#[test]
fn publish_omits_upstream_from_registry_metadata() {
    let catalog = catalog_after_upstream_bump("~> 1.4");
    let registry_root = catalog.join("published");
    let publish = run_pray(
        &catalog,
        &[
            "publish",
            "--root",
            registry_root.to_str().expect("registry path"),
        ],
    );
    assert_success(&publish, "publish fork");
    let metadata_text = fs::read_to_string(registry_root.join("v1/packages/fork/base.json"))
        .expect("package metadata");
    let metadata: Value = serde_json::from_str(&metadata_text).expect("package metadata json");
    assert_eq!(metadata["name"], "fork/base");
    assert!(
        metadata["versions"][0].get("upstream").is_none(),
        "catalog JSON must not echo spec.upstream:\n{metadata_text}"
    );
    let spec = fs::read_to_string(catalog.join("packages/fork-base/fork-base.prayspec"))
        .expect("fork spec");
    assert!(
        spec.contains("sample/base"),
        "packaged spec still holds the pin:\n{spec}"
    );
}

fn publish_upstream_catalog() -> (PathBuf, PathBuf) {
    let workspace = temporary_directory("pray-package-upstream-empty");
    let source_repo = workspace.join("source");
    let distribution_repo = workspace.join("distribution");
    let prayers_root = distribution_repo.join("prayers");
    let catalog_repo = workspace.join("catalog");
    fs::create_dir_all(&source_repo).expect("source workspace");
    fs::create_dir_all(&distribution_repo).expect("distribution workspace");
    fs::create_dir_all(&catalog_repo).expect("catalog workspace");

    create_add_fixture(&source_repo);
    assert_success(
        &run_pray(
            &source_repo,
            &["add", "sample/base", "--path", "packages/base"],
        ),
        "add base",
    );
    assert_success(
        &run_pray(
            &source_repo,
            &[
                "publish",
                "--root",
                prayers_root.to_str().expect("distribution path"),
            ],
        ),
        "publish base",
    );
    init_distribution(&distribution_repo);
    write_fork_prayfile(&catalog_repo, &distribution_repo);
    (catalog_repo, source_repo)
}

#[test]
fn install_copies_empty_path_fork_from_upstream() {
    let (catalog, _) = publish_upstream_catalog();
    write_empty_fork_package(&catalog, "~> 1.4");
    assert_success(&run_pray(&catalog, &["install"]), "install empty fork");
    let testing = fs::read_to_string(catalog.join("packages/fork-base/exports/testing-basics.md"))
        .expect("fork export");
    assert_eq!(testing, "Testing guidance\n");
    let spec =
        fs::read_to_string(catalog.join("packages/fork-base/fork-base.prayspec")).expect("spec");
    assert!(spec.contains("fork/base"));
    assert!(spec.contains("exports/testing-basics.md"));
}

#[test]
fn update_keeps_overlay_file_and_independent_line_edit_when_upstream_moves() {
    let (catalog, source) = publish_upstream_catalog();
    write_empty_fork_package(&catalog, "~> 1.4");
    assert_success(&run_pray(&catalog, &["install"]), "install empty fork");
    fs::create_dir_all(catalog.join("packages/fork-base/overlays")).expect("overlay dir");
    fs::write(
        catalog.join("packages/fork-base/overlays/note.md"),
        "local overlay\n",
    )
    .expect("overlay file");
    fs::write(
        catalog.join("packages/fork-base/exports/testing-basics.md"),
        "Testing guidance\n\nLocal testing notes.\n",
    )
    .expect("edit another part of upstream export");
    let spec_path = catalog.join("packages/fork-base/fork-base.prayspec");
    let spec = fs::read_to_string(&spec_path).expect("spec");
    let spec = spec.replace("\"README.md\"", "\"README.md\", \"overlays/note.md\"");
    fs::write(&spec_path, spec).expect("list overlay");
    assert_success(&run_pray(&catalog, &["install"]), "reinstall overlay");

    bump_upstream_version(&source);
    let prayers_root = catalog
        .parent()
        .expect("workspace")
        .join("distribution/prayers");
    assert_success(
        &run_pray(
            &source,
            &[
                "publish",
                "--root",
                prayers_root.to_str().expect("distribution path"),
            ],
        ),
        "publish bump",
    );
    let distribution = catalog.parent().expect("workspace").join("distribution");
    assert_success(&git(&distribution, &["add", "-A"]), "git add bump");
    assert_success(
        &git(&distribution, &["commit", "-m", "publish 1.4.4"]),
        "git commit bump",
    );
    let output = run_pray(&catalog, &["update", "--latest"]);
    assert_success(&output, "update fork");
    let stdout = String::from_utf8_lossy(&output.stdout);
    let group = stdout
        .lines()
        .find(|line| line.contains("line-merged:"))
        .expect(&stdout);
    assert!(group.contains("exports/testing-basics.md"));
    assert!(!group.contains("overlays/note.md"));
    assert_eq!(
        fs::read_to_string(catalog.join("packages/fork-base/overlays/note.md")).expect("overlay"),
        "local overlay\n"
    );
    assert_eq!(
        fs::read_to_string(catalog.join("packages/fork-base/exports/testing-basics.md"))
            .expect("export"),
        "Testing guidance v2\n\nLocal testing notes.\n"
    );
}

#[test]
fn outdated_lists_path_fork_file_drift() {
    let (catalog, _) = publish_upstream_catalog();
    write_empty_fork_package(&catalog, "~> 1.4");
    assert_success(&run_pray(&catalog, &["install"]), "install empty fork");
    fs::write(
        catalog.join("packages/fork-base/README.md"),
        "edited readme\n",
    )
    .expect("edit");
    let outdated = run_pray(&catalog, &["outdated"]);
    assert_success(&outdated, "outdated");
    let stdout = String::from_utf8_lossy(&outdated.stdout);
    assert!(
        stdout.contains("README.md") && stdout.contains("differs"),
        "outdated should list fork drift:\n{stdout}"
    );
}

#[test]
fn latest_without_lock_updates_only_the_constraint_of_a_populated_fork() {
    let catalog = catalog_after_upstream_bump("= 1.4.3");
    fs::remove_file(catalog.join("Prayfile.lock")).unwrap();
    let preview = run_pray(&catalog, &["update", "--latest", "--dry-run"]);
    assert_success(&preview, "preview without lock");
    let stdout = String::from_utf8_lossy(&preview.stdout);
    let id = stdout
        .lines()
        .last()
        .unwrap()
        .strip_prefix("plan: ")
        .unwrap();
    assert_success(
        &run_pray(&catalog, &["update", "--latest", "--expect", id]),
        "apply without lock",
    );
    let spec = fs::read_to_string(catalog.join("packages/fork-base/fork-base.prayspec")).unwrap();
    assert!(spec.contains("= 1.4.4"));
    assert_eq!(
        fs::read_to_string(catalog.join("packages/fork-base/exports/testing-basics.md")).unwrap(),
        "Testing guidance\n"
    );
}
