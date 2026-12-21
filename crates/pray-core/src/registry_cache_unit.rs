use super::registry_cache_directory;
use serde::Deserialize;
use std::fs;
use std::path::Path;

#[derive(Deserialize)]
struct CacheFixture {
    source_key: String,
    package_name: String,
    version: String,
    relative_path: String,
}

#[test]
fn registry_cache_path_matches_shared_fixture() {
    let fixture_path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../testdata/shared/registry-cache/identity-first.json");
    let fixture: CacheFixture =
        serde_json::from_str(&fs::read_to_string(fixture_path).expect("fixture"))
            .expect("valid fixture");

    let path = registry_cache_directory(
        Path::new("/project"),
        &fixture.source_key,
        &fixture.package_name,
        &fixture.version,
    )
    .expect("cache path");

    assert_eq!(path, Path::new("/project").join(fixture.relative_path));
}

#[test]
fn registry_cache_path_rejects_unsafe_identity_segments() {
    for package_name in [
        "sample",
        "sample/base/extra",
        "sample//base",
        "./base",
        "../base",
        "sample/..",
        r"sample\base",
    ] {
        assert!(
            registry_cache_directory(Path::new("/project"), "source", package_name, "1.0.0")
                .is_err(),
            "{package_name:?} should be rejected"
        );
    }

    for version in ["", ".", "..", "1/2", r"1\2"] {
        assert!(
            registry_cache_directory(Path::new("/project"), "source", "sample/base", version)
                .is_err(),
            "{version:?} should be rejected"
        );
    }
}

fn with_catalog(test: impl FnOnce(&Path)) {
    use std::sync::atomic::{AtomicUsize, Ordering};
    static NEXT: AtomicUsize = AtomicUsize::new(0);
    let directory = std::env::temp_dir().join(format!(
        "pray-artifact-{}-{}-{}",
        std::process::id(),
        NEXT.fetch_add(1, Ordering::Relaxed),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos()
    ));
    fs::create_dir(&directory).unwrap();
    test(&directory);
    fs::remove_dir_all(directory).unwrap();
}

#[test]
fn local_artifact_reads_observe_edits_and_reject_oversized_input() {
    with_catalog(|root| {
        let read = || super::read_local_registry_artifact_bytes(root, "base.praypkg", true);
        let path = root.join("base.praypkg");
        assert!(matches!(read(), Err(crate::PrayError::Resolution(_))));
        fs::write(&path, "first").unwrap();
        assert_eq!(read().unwrap(), b"first");
        fs::write(&path, "other").unwrap();
        assert_eq!(read().unwrap(), b"other");
        fs::File::create(path)
            .unwrap()
            .set_len(crate::resource_limits::MAX_ARCHIVE_TOTAL_BYTES + 1)
            .unwrap();
        assert!(matches!(read(), Err(crate::PrayError::Integrity(_))));
    });
}

#[cfg(unix)]
#[test]
fn local_artifact_reads_reject_redirected_parents_and_leaves() {
    with_catalog(|root| {
        let catalog = root.join("catalog");
        fs::create_dir(&catalog).unwrap();
        fs::write(root.join("base.praypkg"), "outside").unwrap();
        std::os::unix::fs::symlink(root, catalog.join("linked")).unwrap();
        std::os::unix::fs::symlink(root.join("base.praypkg"), catalog.join("base.praypkg"))
            .unwrap();
        for path in ["linked/base.praypkg", "base.praypkg"] {
            assert!(
                matches!(
                    super::read_local_registry_artifact_bytes(&catalog, path, true),
                    Err(crate::PrayError::Integrity(_))
                ),
                "{path}"
            );
        }
    });
}

#[test]
fn rejected_archive_preserves_cache_and_discards_partial_files() {
    with_catalog(|root| {
        let cache = root.join("1.0.0");
        fs::create_dir(&cache).unwrap();
        fs::write(cache.join("old"), "original").unwrap();
        let mut archive = tar::Builder::new(Vec::new());
        for path in ["old", "partial"] {
            let mut header = tar::Header::new_gnu();
            header.set_size(3);
            archive.append_data(&mut header, path, &b"new"[..]).unwrap();
        }
        let bytes = zstd::encode_all(archive.into_inner().unwrap().as_slice(), 1).unwrap();
        let selected = super::RegistryPackageVersion {
            version: "1.0.0".into(),
            artifact_hash: Some(crate::hashing::sha256_prefixed(&bytes)),
            tree_hash: Some("missing-spec".into()),
            ..Default::default()
        };
        let result = super::validate_and_unpack_registry_package(
            &cache,
            &Default::default(),
            &selected,
            &bytes,
        );
        assert!(result.is_err());
        assert_eq!(fs::read(cache.join("old")).unwrap(), b"original");
        assert!(!cache.join("partial").exists());
        assert_eq!(fs::read_dir(root).unwrap().count(), 1);
    });
}
