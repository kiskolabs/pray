use super::*;

fn temporary_directory() -> std::path::PathBuf {
    let directory = std::env::temp_dir().join(format!(
        "pray-package-replace-{}-{:?}-{}",
        std::process::id(),
        std::thread::current().id(),
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos()
    ));
    fs::create_dir(&directory).unwrap();
    directory
}

#[test]
fn concurrent_creation_or_edit_wins_during_preparation() {
    let directory = temporary_directory();
    let path = directory.join("archive");
    for old in [None, Some("old")] {
        if let Some(text) = old {
            fs::write(&path, text).unwrap();
        }
        let result = write_package_output(&path, false, |next| {
            fs::write(next, "candidate")?;
            fs::write(&path, "other writer")?;
            Ok(())
        });
        assert!(result.is_err());
        assert_eq!(fs::read(&path).unwrap(), b"other writer");
        fs::remove_file(&path).unwrap();
    }
    fs::remove_dir(directory).unwrap();
}

#[test]
fn nested_edit_in_output_survives_replacement() {
    let root = temporary_directory();
    let path = root.join("package");
    let file = path.join("nested/file");
    fs::create_dir_all(file.parent().unwrap()).unwrap();
    fs::write(&file, b"old").unwrap();
    let result = write_package_output(&path, true, |next| {
        fs::create_dir(next)?;
        fs::write(&file, b"edited")?;
        Ok(())
    });
    assert!(result.is_err());
    assert_eq!(fs::read(file).unwrap(), b"edited");
    fs::remove_dir_all(root).unwrap();
}

#[test]
fn parent_replacement_cannot_publish_or_remove_the_other_tree() {
    let root = temporary_directory();
    let parent = root.join("parent");
    let path = parent.join("package");
    let mut outsider = parent.clone();
    let result = write_package_output(&path, false, |next| {
        fs::write(next, b"prepared")?;
        let moved = root.join("moved");
        fs::rename(&parent, &moved)?;
        outsider = next.parent().unwrap().join("keep");
        fs::create_dir_all(next.parent().unwrap())?;
        fs::write(&outsider, b"other")?;
        fs::write(next, b"other")?;
        Ok(())
    });
    assert!(result.is_err());
    assert!(!path.exists());
    assert_eq!(fs::read(outsider).unwrap(), b"other");
    fs::remove_dir_all(root).unwrap();
}

#[test]
fn interrupted_directory_replacement_requires_recovery_before_retry() {
    let root = temporary_directory();
    let path = root.join("package");
    fs::create_dir(&path).unwrap();
    fs::write(path.join("old"), b"original").unwrap();
    let mut backup = root.clone();
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        let _ = write_package_output(&path, true, |next| {
            fs::create_dir(next)?;
            backup = next.parent().unwrap().join("previous");
            fs::rename(&path, &backup)?;
            panic!("interrupted after displacement")
        });
    }));
    assert!(!path.exists());
    let retry = write_package_output(&path, true, |next| Ok(fs::create_dir(next)?));
    let error = retry.unwrap_err().to_string();
    assert!(error.contains(&backup.display().to_string()));
    assert_eq!(fs::read(backup.join("old")).unwrap(), b"original");
    fs::rename(&backup, &path).unwrap();
    fs::remove_dir_all(backup.parent().unwrap()).unwrap();
    write_package_output(&path, true, |next| Ok(fs::create_dir(next)?)).unwrap();
    fs::remove_dir_all(root).unwrap();
}

#[cfg(unix)]
#[test]
fn unpublishable_hard_link_leaves_no_partial_output() {
    let root = temporary_directory();
    let path = root.join("archive");
    let result = write_package_output(&path, false, |next| Ok(fs::create_dir(next)?));
    assert!(result.is_err());
    assert_eq!(fs::read_dir(&root).unwrap().count(), 0);
    fs::remove_dir(root).unwrap();
}

#[test]
fn failed_directory_publish_restores_the_original() {
    let root = temporary_directory();
    let path = root.join("package");
    fs::create_dir(&path).unwrap();
    fs::write(path.join("old"), b"original").unwrap();
    let result = write_package_output(&path, true, |_| Ok(()));
    assert!(result.is_err());
    assert_eq!(fs::read(path.join("old")).unwrap(), b"original");
    assert_eq!(fs::read_dir(&root).unwrap().count(), 1);
    fs::remove_dir_all(root).unwrap();
}

#[test]
fn failed_restore_keeps_both_the_new_destination_and_the_backup() {
    let root = temporary_directory();
    let path = root.join("package");
    let previous = root.join("previous");
    fs::create_dir(&previous).unwrap();
    fs::write(previous.join("file"), b"original").unwrap();
    fs::create_dir(&path).unwrap();
    let result = restore(&previous, &path, std::io::Error::other("write failed"));
    assert!(result
        .unwrap_err()
        .to_string()
        .contains(&previous.display().to_string()));
    assert_eq!(fs::read(previous.join("file")).unwrap(), b"original");
    assert_eq!(fs::read_dir(path).unwrap().count(), 0);
    fs::remove_dir_all(root).unwrap();
}

#[cfg(unix)]
#[test]
fn displaced_directory_retains_its_identity_until_an_open_writer_edits_it() {
    use std::io::Write;
    let root = temporary_directory();
    let output = root.join("package");
    let previous = root.join("previous");
    fs::create_dir_all(output.join("nested")).unwrap();
    let path = output.join("nested/file");
    fs::write(&path, "original").unwrap();
    let mut writer = fs::OpenOptions::new().append(true).open(path).unwrap();
    let before = output_state(&output, true).unwrap();
    fs::rename(&output, &previous).unwrap();
    assert!(output_state(&previous, true).unwrap() == before);
    writer.write_all(b" edited").unwrap();
    drop(writer);
    assert!(output_state(&previous, true).unwrap() != before);
    fs::remove_dir_all(root).unwrap();
}
