use super::{
    build_lockfile, lockfile_hash, lockfiles_equivalent, normalize_lockfile_artifact,
    parse_lockfile, relative_lockfile_path, serialize_lockfile, LockSource, LockedPackage,
    Lockfile,
};
use std::collections::BTreeMap;
use std::path::Path;

#[test]
fn build_lockfile_records_git_source_revision() {
    let mut source_revisions = BTreeMap::new();
    source_revisions.insert(
        "dist".to_string(),
        "abc123def4567890abc123def4567890abc123de".to_string(),
    );
    let lockfile = build_lockfile(
        "sha256:manifest".to_string(),
        None,
        Path::new("."),
        &[crate::manifest::ManifestSource {
            name: "dist".to_string(),
            kind: "git".to_string(),
            url: "git+https://pray-catalog.b90a33ce/dist.git".to_string(),
            subdir: None,
            rev: None,
            tag: None,
        }],
        &[],
        &[],
        &[],
        &source_revisions,
        &BTreeMap::new(),
    );
    assert_eq!(
        lockfile.source,
        vec![LockSource {
            name: "dist".to_string(),
            kind: "git".to_string(),
            url: "git+https://pray-catalog.b90a33ce/dist.git".to_string(),
            revision: Some("abc123def4567890abc123def4567890abc123de".to_string()),
            host_key_fingerprint: None,
        }]
    );
    let serialized = lockfile.serialized().expect("serialize lockfile");
    assert!(serialized.contains("revision ="));
}

#[test]
fn build_lockfile_records_package_upstream() {
    let lockfile = Lockfile {
        package: vec![LockedPackage {
            name: "fork/base".to_string(),
            version: "1.0.0".to_string(),
            source: None,
            path: "./packages/base".to_string(),
            tree_hash: "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
                .to_string(),
            artifact_hash:
                "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
                    .to_string(),
            artifact: "path:./packages/base".to_string(),
            exports: Vec::new(),
            dependencies: Vec::new(),
            signer_fingerprint: None,
            git_upstream: None,
            upstream: Some(crate::package_upstream::LockedUpstream {
                name: "sample/base".to_string(),
                version: "1.4.3".to_string(),
                source: Some("sample".to_string()),
                tree_hash:
                    "sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"
                        .to_string(),
                artifact_hash:
                    "sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"
                        .to_string(),
            }),
        }],
        ..Lockfile::default()
    };
    let serialized = lockfile.serialized().expect("serialize lockfile");
    assert!(serialized.contains("sample/base"));
    assert!(serialized.contains("1.4.3"));
}

#[test]
fn parse_lockfile_round_trips_serialized_bytes() {
    let lockfile = Lockfile {
        prayfile_lock: "1".to_string(),
        spec: "0.1".to_string(),
        generated_by: "pray 1.15.0".to_string(),
        manifest_hash: "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
            .to_string(),
        ..Lockfile::default()
    };
    let serialized = serialize_lockfile(&lockfile).expect("serialize");
    let parsed = parse_lockfile(&serialized).expect("parse");
    assert!(lockfiles_equivalent(&lockfile.canonicalized(), &parsed));
    let digest = lockfile_hash(&parsed).expect("hash");
    assert!(digest.starts_with("sha256:"));
}

#[test]
fn parse_lockfile_rejects_invalid_toml() {
    let error = parse_lockfile("not = [lockfile").expect_err("invalid");
    assert!(error.to_string().contains("lockfile parse error"));
}

#[test]
fn lockfiles_equivalent_compares_both_orders_and_requires_a_producer() {
    let original = parse_lockfile(include_str!(
        "../../../examples/simple-project/Prayfile.lock"
    ))
    .expect("fixture");
    let mut reordered = original.clone();
    reordered.managed_span.reverse();
    reordered.generated_by = "another client".into();
    assert_ne!(original.managed_span, reordered.managed_span);
    assert!(lockfiles_equivalent(&original, &reordered));
    assert!(lockfiles_equivalent(&reordered, &original));
    reordered.managed_span[0].silenced = true;
    assert!(!lockfiles_equivalent(&original, &reordered));
    reordered.managed_span[0].silenced = false;
    reordered.generated_by.clear();
    assert!(!lockfiles_equivalent(&original, &reordered));
    assert!(!lockfiles_equivalent(&reordered, &original));
}

#[test]
fn relative_lockfile_path_strips_absolute_project_prefix() {
    let project_root = Path::new("/tmp/project");
    let package_root = Path::new("/tmp/project/./packages/base");
    assert_eq!(
        relative_lockfile_path(project_root, package_root),
        "./packages/base"
    );
}

#[test]
fn normalize_lockfile_artifact_relativizes_path_artifacts() {
    let project_root = Path::new("/tmp/project");
    let package_root = Path::new("/tmp/project/packages/base");
    let relative = relative_lockfile_path(project_root, package_root);
    for artifact in ["path:base", "path:/tmp/project/packages/base"] {
        assert_eq!(
            normalize_lockfile_artifact(project_root, artifact, package_root, &relative),
            "path:./packages/base"
        );
    }
    if project_root.is_absolute() {
        assert_eq!(
            normalize_lockfile_artifact(
                project_root,
                "path:/tmp/project/other",
                package_root,
                &relative
            ),
            "path:./other"
        );
    }
    assert_eq!(
        normalize_lockfile_artifact(
            project_root,
            "path:/tmp/project/./packages/base",
            package_root,
            "./packages/base",
        ),
        "path:./packages/base"
    );
    assert_eq!(
        normalize_lockfile_artifact(
            project_root,
            "v1/artifacts/sample/base/1.0.0/package.praypkg",
            package_root,
            "./packages/base",
        ),
        "v1/artifacts/sample/base/1.0.0/package.praypkg"
    );
}

#[test]
fn parse_lockfile_requires_ordered_one_based_marker_lines() {
    let mut lock = parse_lockfile(include_str!(
        "../../../examples/simple-project/Prayfile.lock"
    ))
    .expect("fixture");
    for (open, close) in [(0, 1), (2, 1), (2, 2)] {
        lock.managed_span[0].open_line = open;
        lock.managed_span[0].close_line = close;
        assert!(parse_lockfile(&lock.serialized().unwrap()).is_err());
    }
}
