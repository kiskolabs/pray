use crate::source_path::{checked_directory, DeclaredRead};
use std::fs;

#[test]
fn finishing_resolution_refuses_a_redirected_parent_of_the_same_package() {
    let workspace = std::env::temp_dir().join(format!("pray-parent-{}", std::process::id()));
    let parent = workspace.join("packages");
    let saved = workspace.join("saved");
    fs::create_dir_all(parent.join("base")).unwrap();
    let (root, check) = checked_directory(&workspace, "packages/base", "package").unwrap();
    fs::rename(&parent, &saved).unwrap();
    std::os::unix::fs::symlink(&saved, &parent).unwrap();
    let result = check.verify(&root);
    fs::remove_dir_all(&workspace).unwrap();
    assert!(matches!(result, Err(crate::PrayError::Integrity(_))));
}

#[test]
fn restored_directory_cannot_mix_specification_and_export() {
    let workspace = std::env::temp_dir().join(format!("pray-reader-{}", std::process::id()));
    fs::create_dir(&workspace).unwrap();
    let root = workspace.join("base");
    let saved = workspace.join("original");
    fs::create_dir_all(root.join("exports")).unwrap();
    fs::write(root.join("base.prayspec"), "original spec").unwrap();
    fs::write(root.join("exports/a.md"), "original export").unwrap();
    let (_, check) = checked_directory(&workspace, "base", "package").unwrap();
    let mut reader = crate::package_reader::PackageReader::open(&root, Some(&check)).unwrap();
    let path = reader.discover().unwrap();
    let text = reader.read_spec(&path).unwrap();

    fs::rename(&root, &saved).unwrap();
    fs::create_dir_all(root.join("exports")).unwrap();
    fs::write(root.join("exports/a.md"), "replacement").unwrap();
    let body = reader.read("exports/a.md", "package file");
    fs::rename(&root, workspace.join("replacement")).unwrap();
    fs::rename(&saved, &root).unwrap();
    check.verify(&root).unwrap();
    fs::remove_dir_all(&workspace).unwrap();

    assert_eq!(text, "original spec");
    let DeclaredRead::Bytes(bytes) = body.unwrap().content else {
        panic!("missing export")
    };
    assert_eq!(String::from_utf8(bytes).unwrap(), "original export");
}

#[test]
fn changed_self_listed_spec_cannot_supply_a_different_tree_hash() {
    let root = std::env::temp_dir().join(format!("pray-self-listed-{}", std::process::id()));
    fs::create_dir(&root).unwrap();
    let path = root.join("base.prayspec");
    fs::write(&path, "original spec").unwrap();
    let mut reader = crate::package_reader::PackageReader::open(&root, None).unwrap();
    let text = reader.read_spec(&path).unwrap();
    let spec = crate::package_spec::PackageSpec {
        files: vec!["base.prayspec".into()],
        ..Default::default()
    };
    let load = || crate::resolve_exports::load_resolved_files(&reader, &spec, &path, &text);
    assert_eq!(load().unwrap()["base.prayspec"], text.as_bytes());
    fs::write(&path, "changed spec").unwrap();
    let changed = load();
    fs::remove_dir_all(&root).unwrap();
    assert!(matches!(changed, Err(crate::PrayError::Integrity(_))));
}

#[test]
fn discovery_and_nested_reads_stay_inside_the_open_package() {
    use crate::PrayError;
    use std::os::unix::fs::symlink;
    let root = std::env::temp_dir().join(format!("pray-nested-{}", std::process::id()));
    fs::create_dir_all(root.join("exports")).unwrap();
    fs::write(root.join("exports/a.md"), "data").unwrap();
    fs::write(root.join("base.prayspec"), "first").unwrap();
    fs::write(root.join("extra.prayspec"), "second").unwrap();
    symlink("exports", root.join("redirect")).unwrap();
    let open = || crate::package_reader::PackageReader::open(&root, None).unwrap();
    assert!(matches!(open().discover(), Err(PrayError::Resolution(_))));
    fs::remove_file(root.join("extra.prayspec")).unwrap();
    fs::create_dir(root.join("ignored.prayspec")).unwrap();
    let mut reader = open();
    assert_eq!(reader.discover().unwrap(), root.join("base.prayspec"));
    for path in [
        "redirect/a.md",
        "../base.prayspec",
        "/base.prayspec",
        "exports",
    ] {
        assert!(
            matches!(reader.read(path, "file"), Err(PrayError::Integrity(_))),
            "{path}"
        );
    }
    for path in ["missing/a.md", "exports/a.md/deeper", "./."] {
        assert!(
            matches!(
                reader.read(path, "file").unwrap().content,
                DeclaredRead::Missing
            ),
            "{path}"
        );
    }
    assert!(
        matches!(reader.read("./exports/./a.md", "file").unwrap().content, DeclaredRead::Bytes(bytes) if bytes == b"data")
    );
    fs::remove_dir_all(&root).unwrap();
}

#[test]
fn edits_through_a_second_name_cannot_change_the_resolved_spec() {
    let root = std::env::temp_dir().join(format!("pray-spec-alias-{}", std::process::id()));
    fs::create_dir(&root).unwrap();
    let path = root.join("base.prayspec");
    fs::write(&path, "original spec").unwrap();
    fs::hard_link(&path, root.join("copy.md")).unwrap();
    let alternate = root.join("BASE.PRAYSPEC");
    let insensitive = alternate.exists();
    if !insensitive {
        fs::write(&alternate, "other file").unwrap();
    }
    let mut reader = crate::package_reader::PackageReader::open(&root, None).unwrap();
    let text = reader.read_spec(&path).unwrap();
    let load = |name: &str| {
        let spec = crate::package_spec::PackageSpec {
            files: vec![name.into()],
            ..Default::default()
        };
        crate::resolve_exports::load_resolved_files(&reader, &spec, &path, &text)
    };
    assert!(load("copy.md").is_ok());
    assert!(load("./BASE.PRAYSPEC").is_ok());
    fs::write(&path, "changed spec").unwrap();
    let linked = load("copy.md");
    let alternate_name = load("./BASE.PRAYSPEC");
    let trailing = load("base.prayspec/.");
    fs::write(root.join("new"), "replacement spec").unwrap();
    fs::rename(root.join("new"), &path).unwrap();
    let replaced = load("./BASE.PRAYSPEC");
    fs::remove_dir_all(&root).unwrap();
    assert!(matches!(linked, Err(crate::PrayError::Integrity(_))));
    assert!(matches!(trailing, Err(crate::PrayError::Integrity(_))));
    for result in [alternate_name, replaced] {
        if insensitive {
            assert!(matches!(result, Err(crate::PrayError::Integrity(_))));
        } else {
            assert_eq!(result.unwrap()["./BASE.PRAYSPEC"], b"other file");
        }
    }
}
