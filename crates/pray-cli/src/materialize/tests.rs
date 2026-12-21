use super::*;
use pray_core::resolve::{resolve_project, ResolvedPackage};

fn with_package(check: impl FnOnce(&ResolvedPackage, &Path)) {
    use std::sync::atomic::{AtomicUsize, Ordering};
    static NEXT: AtomicUsize = AtomicUsize::new(0);
    let root = std::env::temp_dir().join(format!(
        "pray-package-check-{}-{}-{}",
        std::process::id(),
        NEXT.fetch_add(1, Ordering::Relaxed),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos()
    ));
    fs::create_dir(&root).unwrap();
    let package = root.join("base");
    fs::create_dir_all(package.join("exports")).unwrap();
    fs::write(
        root.join("Prayfile"),
        "prayfile \"1\"\ncompose \"A.md\" do\n pray \"sample/base\", path: \"base\"\nend\n",
    )
    .unwrap();
    fs::write(
        package.join("base.prayspec"),
        r#"Package::Specification.new do |spec|
  spec.name = "sample/base"
  spec.version = "1.0.0"
  spec.files = ["exports/a.md"]
  spec.exports = { "a" => { type: "fragment", path: "exports/a.md" } }
end
"#,
    )
    .unwrap();
    fs::write(package.join("exports/a.md"), "first").unwrap();
    let project = resolve_project(&root.join("Prayfile")).unwrap();
    check(&project.packages[0], &root);
    fs::remove_dir_all(root).unwrap();
}

#[test]
fn discovery_observes_edits_and_rejects_a_second_specification() {
    with_package(|package, root| {
        let resolve = || resolve_project(&root.join("Prayfile"));
        fs::create_dir(package.root.join("old.prayspec")).unwrap();
        fs::write(package.root.join(".prayspec"), "unrelated").unwrap();
        fs::write(package.root.join("exports/a.md"), "other").unwrap();
        let changed = resolve().unwrap();
        assert_ne!(package.tree_hash, changed.packages[0].tree_hash);
        build_package_archive_bytes(&changed.packages[0]).unwrap();
        fs::copy(
            package.root.join("base.prayspec"),
            package.root.join("two.prayspec"),
        )
        .unwrap();
        assert!(resolve()
            .unwrap_err()
            .to_string()
            .contains("multiple prayspec"));
    });
}

#[test]
fn failed_rebuild_keeps_existing_archive_and_vendor_files() {
    with_package(|package, root| {
        let archive = root.join("existing.praypkg");
        let vendor = root.join("vendor");
        write_package_archive(package, &archive).unwrap();
        materialize_package_directory(package, &vendor).unwrap();
        let saved = fs::read(&archive).unwrap();
        fs::remove_file(package.root.join("exports/a.md")).unwrap();
        assert!(write_package_archive(package, &archive).is_err());
        assert!(materialize_package_directory(package, &vendor).is_err());
        assert_eq!(fs::read(archive).unwrap(), saved);
        assert_eq!(fs::read(vendor.join("exports/a.md")).unwrap(), b"first");
    });
}

#[test]
fn refuse_changed_content_after_resolution() {
    for name in ["base.prayspec", "exports/a.md"] {
        with_package(|package, root| {
            fs::write(package.root.join(name), "other").unwrap();
            assert!(build_package_archive_bytes(package).is_err(), "{name}");
            assert!(materialize_package_directory(package, &root.join("vendor")).is_err());
        });
    }
}

#[cfg(unix)]
#[test]
fn refuse_linked_input_even_when_bytes_match() {
    for name in ["base.prayspec", "exports/a.md", "exports"] {
        with_package(|package, root| {
            let path = package.root.join(name);
            let outside = root.join("outside");
            fs::rename(&path, &outside).unwrap();
            std::os::unix::fs::symlink(outside, &path).unwrap();
            assert!(build_package_archive_bytes(package).is_err(), "{name}");
            assert!(materialize_package_directory(package, &root.join("vendor")).is_err());
        });
    }
}

#[test]
fn archive_output_cannot_replace_a_directory() {
    with_package(|package, root| {
        let output = root.join("existing.praypkg");
        fs::create_dir(&output).unwrap();
        fs::write(output.join("keep"), "local").unwrap();
        assert!(write_package_archive(package, &output).is_err());
        assert_eq!(fs::read(output.join("keep")).unwrap(), b"local");
    });
}

#[test]
fn vendor_rejects_an_existing_regular_file_without_destroying_it() {
    with_package(|package, root| {
        let vendor = root.join("vendor");
        fs::write(&vendor, b"local").unwrap();
        assert!(materialize_package_directory(package, &vendor).is_err());
        assert_eq!(fs::read(vendor).unwrap(), b"local");
    });
}

#[test]
fn valid_rebuild_replaces_old_artifacts() {
    with_package(|package, root| {
        let archive = root.join("existing.praypkg");
        let vendor = root.join("vendor");
        fs::write(&archive, b"old").unwrap();
        fs::create_dir(&vendor).unwrap();
        fs::write(vendor.join("removed.md"), "old").unwrap();
        write_package_archive(package, &archive).unwrap();
        materialize_package_directory(package, &vendor).unwrap();
        assert_eq!(
            fs::read(archive).unwrap(),
            build_package_archive_bytes(package).unwrap()
        );
        assert!(!vendor.join("removed.md").exists());
        assert_eq!(fs::read(vendor.join("exports/a.md")).unwrap(), b"first");
    });
}

#[test]
fn archive_rejects_an_entry_that_cannot_be_unpacked() {
    with_package(|package, root| {
        let path = package.root.join("exports/a.md");
        let file = fs::File::create(path).unwrap();
        file.set_len(pray_core::resource_limits::MAX_ARCHIVE_ENTRY_BYTES + 1)
            .unwrap();
        drop(file);
        let project = resolve_project(&root.join("Prayfile")).unwrap();
        let package = &project.packages[0];
        let archive = root.join("existing.praypkg");
        fs::write(&archive, b"saved").unwrap();
        assert!(write_package_archive(package, &archive).is_err());
        assert_eq!(fs::read(archive).unwrap(), b"saved");
    });
}

#[test]
fn stored_artifact_with_corrupt_tail_is_not_reused() {
    with_package(|package, _| {
        let mut bytes = build_package_archive_bytes(package).unwrap();
        assert!(crate::publish_integrity::stored_prayspec_matches(
            &bytes, package
        ));
        bytes.extend_from_slice(b"broken frame");
        assert!(!crate::publish_integrity::stored_prayspec_matches(
            &bytes, package
        ));
    });
}

#[test]
#[cfg(unix)]
fn stored_artifact_cannot_follow_a_symlink() {
    with_package(|package, root| {
        let bytes = build_package_archive_bytes(package).unwrap();
        fs::write(root.join("outside"), &bytes).unwrap();
        std::os::unix::fs::symlink("outside", root.join("stored")).unwrap();
        let existing = pray_core::registry::RegistryPackageVersion {
            artifact: "stored".into(),
            artifact_hash: Some(pray_core::hashing::sha256_prefixed(&bytes)),
            tree_hash: Some(package.tree_hash.clone()),
            ..Default::default()
        };
        let settings = pray_core::distribution::RegistryDistributionSettings {
            protocols: vec!["http".into()],
            ..Default::default()
        };
        let read = || {
            crate::publish_integrity::stored_package_artifact(
                root, "stored", package, &existing, &settings,
            )
        };
        assert!(read().is_none());
        fs::remove_file(root.join("stored")).unwrap();
        fs::write(root.join("stored"), &bytes).unwrap();
        assert_eq!(read().unwrap(), bytes);
    });
}
