use super::*;

#[test]
fn junction_blocks_creation_replacement_pruning_and_write_state() {
    let base = unique_temp_dir("pray-provisioned-junction");
    let root = base.join("project");
    let outside = base.join("outside");
    fs::create_dir_all(&outside).unwrap();
    write_file_package(&root, "old");
    let manifest = root.join("Prayfile");
    fs::write(
        &manifest,
        "prayfile \"1\"\npray \"sample/shell\", path: \"packages/shell\", file: \"linked/zshrc\"\n",
    )
    .unwrap();
    let junction = |name| {
        use std::os::windows::fs::MetadataExt;
        let status = std::process::Command::new("cmd")
            .current_dir(&root)
            .args(["/D", "/C", "mklink", "/J", name, "..\\outside"])
            .status()
            .unwrap();
        assert!(status.success());
        let metadata = fs::symlink_metadata(root.join(name)).unwrap();
        assert_ne!(metadata.file_attributes() & 0x400, 0);
        assert_eq!(
            fs::canonicalize(root.join(name)).unwrap(),
            fs::canonicalize(&outside).unwrap()
        );
    };
    junction("linked");
    let project = resolve_root(&root);
    let lock = lockfile_with_provisioned(&project, provisioned_lock_records(&project).unwrap());
    let target = outside.join("zshrc");
    assert!(write_rendered_targets(&project, &[]).is_err());
    assert!(!target.exists());
    fs::write(&target, "old").unwrap();
    fs::write(root.join("packages/shell/exports/zshrc"), "new").unwrap();
    let updated = resolve_root(&root);
    assert!(write_rendered_targets_with_previous_lockfile(&updated, &[], Some(&lock)).is_err());
    assert_eq!(fs::read(&target).unwrap(), b"old");
    fs::write(&manifest, "prayfile \"1\"\n").unwrap();
    assert!(
        write_rendered_targets_with_previous_lockfile(&resolve_root(&root), &[], Some(&lock))
            .is_err()
    );
    assert_eq!(fs::read(&target).unwrap(), b"old");
    fs::remove_dir(root.join("linked")).unwrap();
    fs::remove_dir(root.join(".pray/write-state")).unwrap();
    junction(".pray\\write-state");
    assert!(write_rendered_targets(&updated, &[]).is_err());
    assert!(!root.join("linked/zshrc").exists());
    assert_eq!(fs::read_dir(&outside).unwrap().count(), 1);
    fs::remove_dir(root.join(".pray/write-state")).unwrap();
    fs::remove_dir_all(base).unwrap();
}
