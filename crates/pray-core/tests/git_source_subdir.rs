use pray_core::embed::{resolve_project_with_options, ResolveOptions};
use pray_core::hashing::sha256_prefixed;
use pray_core::package_spec::PackageSpec;
use pray_core::registry::{RegistryPackageMetadata, RegistryPackageVersion};
use pray_core::resolve::git_source_cache_directory;
use std::collections::BTreeMap;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::{Mutex, MutexGuard};
use std::time::{SystemTime, UNIX_EPOCH};

static PRAY_CACHE_LOCK: Mutex<()> = Mutex::new(());

struct CacheEnv {
    _lock: MutexGuard<'static, ()>,
    previous: Option<String>,
}

impl Drop for CacheEnv {
    fn drop(&mut self) {
        match self.previous.take() {
            Some(value) => std::env::set_var("PRAY_CACHE", value),
            None => std::env::remove_var("PRAY_CACHE"),
        }
    }
}

#[test]
fn same_git_url_with_different_subdirs_resolves_both_distributions() {
    let root = unique_temp("pray-git-shared-url-subdir");
    let lock = PRAY_CACHE_LOCK
        .lock()
        .unwrap_or_else(|poison| poison.into_inner());
    let previous = std::env::var("PRAY_CACHE").ok();
    let cache = root.join("cache");
    fs::create_dir_all(&cache).expect("cache");
    std::env::set_var("PRAY_CACHE", &cache);
    let _cache_env = CacheEnv {
        _lock: lock,
        previous,
    };

    let repo = write_two_subdir_catalog(&root.join("catalog"));
    fs::write(
        root.join("Prayfile"),
        format!(
            "prayfile \"1\"\n\
             source \"left\", \"git+file://{repo}\", subdir: \"left\"\n\
             source \"right\", \"git+file://{repo}\", subdir: \"right\"\n\
             pray \"sample/one\", \"~> 1.0\", source: \"left\"\n\
             pray \"sample/two\", \"~> 1.0\", source: \"right\"\n\
             pray \"sample/three\", \"~> 1.0\", source: \"left\"\n"
        ),
    )
    .expect("Prayfile");

    let options = ResolveOptions {
        refresh_source_revisions: true,
        ignore_locked_versions: true,
        ..ResolveOptions::default()
    };
    resolve_project_with_options(&root.join("Prayfile"), &options).expect("cold clone");
    let cached_right = pray_core::resolve::git_source_cache_directory_with_subdir(
        &root,
        &format!("file://{repo}"),
        Some("right"),
    );
    fs::write(
        cached_right.join("right/v1/packages/sample/two.json"),
        b"broken",
    )
    .unwrap();
    let trace = root.join("git-trace.jsonl");
    std::env::set_var("GIT_TRACE2_EVENT", &trace);
    let project = resolve_project_with_options(&root.join("Prayfile"), &options);
    std::env::remove_var("GIT_TRACE2_EVENT");
    let project = project.expect("resolve both subdirs");
    let fetches = fs::read_to_string(trace)
        .unwrap()
        .lines()
        .map(|line| serde_json::from_str::<serde_json::Value>(line).unwrap())
        .filter(|event| {
            event["event"] == "start"
                && event["argv"]
                    .as_array()
                    .unwrap()
                    .iter()
                    .any(|arg| arg == "fetch")
        })
        .count();
    assert_eq!(fetches, 1);
    pray_core::resolve::confirm_git_source_revisions_materializable(&project)
        .expect("update can commit both catalog revisions");

    let mut names: Vec<_> = project
        .packages
        .iter()
        .map(|package| package.declaration.name.as_str())
        .collect();
    names.sort_unstable();
    assert_eq!(names, ["sample/one", "sample/three", "sample/two"]);

    let clone_url = format!("file://{repo}");
    let shared = git_source_cache_directory(&root, &clone_url);
    let left =
        pray_core::resolve::git_source_cache_directory_with_subdir(&root, &clone_url, Some("left"));
    let right = pray_core::resolve::git_source_cache_directory_with_subdir(
        &root,
        &clone_url,
        Some("right"),
    );
    assert!(
        left.join("left/v1/packages").is_dir(),
        "left subdir should materialize its distribution prefix"
    );
    assert!(
        right.join("right/v1/packages").is_dir(),
        "right subdir should materialize its distribution prefix"
    );
    assert!(
        !left.join(".git").exists() && !right.join(".git").exists(),
        "subdir catalogs must not keep a git object store"
    );
    assert_ne!(
        left, right,
        "different subdirs of the same URL must not share a catalog tree"
    );
    assert_ne!(
        left, shared,
        "a subdir catalog must not reuse the URL-only cache key"
    );
    let cached = pray_core::resolve::git_source_cached_repository(&root, &clone_url)
        .expect("trust import-repo should find the global object db");
    assert!(
        cached.join("HEAD").is_file(),
        "import-repo should use the global bare db"
    );
    let _ = fs::remove_dir_all(&root);
}

#[test]
fn cached_repository_ignores_a_leftover_full_clone_when_shared_bare_is_missing() {
    let root = unique_temp("pray-git-cached-repo-no-legacy");
    let clone_url = "file://repo-from-prayfile";
    let leftover =
        pray_core::resolve::git_source_cache_directory_with_subdir(&root, clone_url, Some("left"));
    fs::create_dir_all(&leftover).expect("leftover");
    git(&leftover, &["init", "-b", "main"]);
    git(&leftover, &["remote", "add", "origin", clone_url]);
    assert_eq!(
        pray_core::resolve::git_source_cached_repository(&root, clone_url),
        None,
        "legacy project full clones must not satisfy trust/object lookup"
    );
    let _ = fs::remove_dir_all(&root);
}

fn write_two_subdir_catalog(path: &Path) -> String {
    write_distribution(path, "left", "sample/one");
    write_distribution(path, "left", "sample/three");
    write_distribution(path, "right", "sample/two");
    commit_git(path)
}

fn write_distribution(repo: &Path, subdir: &str, name: &str) {
    let root = repo.join(subdir);
    let slug = name.replace('/', "-");
    let prayspec = format!(
        "Package::Specification.new do |spec|\n  spec.name = \"{name}\"\n  spec.version = \"1.0.0\"\n  spec.files = [\"package.prayspec\"]\nend\n"
    );
    let prayspec_bytes = prayspec.into_bytes();
    let artifact = pack_praypkg("package.prayspec", &prayspec_bytes);
    let mut files = BTreeMap::new();
    files.insert("package.prayspec".to_string(), prayspec_bytes);
    let tree_hash = PackageSpec::tree_hash_from_file_bytes(&files).expect("tree hash");
    let artifact_path = format!("v1/artifacts/{name}/1.0.0/{slug}-1.0.0.praypkg");
    let metadata = RegistryPackageMetadata {
        name: name.to_string(),
        versions: vec![RegistryPackageVersion {
            version: "1.0.0".to_string(),
            artifact: artifact_path.clone(),
            artifact_hash: Some(sha256_prefixed(&artifact)),
            tree_hash: Some(tree_hash),
            ..RegistryPackageVersion::default()
        }],
    };
    let metadata_path = root.join(format!("v1/packages/{name}.json"));
    if let Some(parent) = metadata_path.parent() {
        fs::create_dir_all(parent).expect("metadata dir");
    }
    fs::write(
        metadata_path,
        serde_json::to_vec(&metadata).expect("metadata"),
    )
    .expect("metadata file");
    let artifact_file = root.join(&artifact_path);
    if let Some(parent) = artifact_file.parent() {
        fs::create_dir_all(parent).expect("artifact dir");
    }
    fs::write(artifact_file, artifact).expect("artifact");
}

fn pack_praypkg(path: &str, contents: &[u8]) -> Vec<u8> {
    let mut tar_bytes = Vec::new();
    {
        let mut builder = tar::Builder::new(&mut tar_bytes);
        let mut header = tar::Header::new_gnu();
        header.set_entry_type(tar::EntryType::Regular);
        header.set_mode(0o644);
        header.set_size(contents.len() as u64);
        header.set_cksum();
        builder
            .append_data(&mut header, path, contents)
            .expect("tar entry");
        builder.finish().expect("tar");
    }
    let mut encoder = zstd::stream::write::Encoder::new(Vec::new(), 0).expect("zstd");
    encoder.write_all(&tar_bytes).expect("compress");
    encoder.finish().expect("zstd finish")
}

fn commit_git(path: &Path) -> String {
    git(path, &["init", "-b", "main"]);
    git(path, &["add", "-A"]);
    git(
        path,
        &[
            "-c",
            "commit.gpgsign=false",
            "-c",
            "core.hooksPath=/dev/null",
            "commit",
            "-m",
            "catalog",
        ],
    );
    path.canonicalize()
        .expect("canonicalize")
        .to_string_lossy()
        .into_owned()
}

fn git(directory: &Path, arguments: &[&str]) {
    let output = Command::new("git")
        .current_dir(directory)
        .env("GIT_AUTHOR_NAME", "pray")
        .env("GIT_AUTHOR_EMAIL", "pray@pray-fixture.7c3e9a1b")
        .env("GIT_COMMITTER_NAME", "pray")
        .env("GIT_COMMITTER_EMAIL", "pray@pray-fixture.7c3e9a1b")
        .args(arguments)
        .output()
        .expect("git");
    assert!(
        output.status.success(),
        "git {arguments:?} failed: {}",
        String::from_utf8_lossy(&output.stderr)
    );
}

fn unique_temp(prefix: &str) -> PathBuf {
    let path = std::env::temp_dir().join(format!(
        "{prefix}-{}-{}",
        std::process::id(),
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .expect("clock")
            .as_nanos()
    ));
    fs::create_dir_all(&path).expect("temp");
    path
}
