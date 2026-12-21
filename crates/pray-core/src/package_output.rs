use crate::render_path_guard::file_identity;
use crate::{PrayError, PrayResult};
use std::collections::BTreeMap;
use std::fs;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};

/// Prepare a single archive or package directory beside its destination before replacement.
pub fn write_package_output(
    path: &Path,
    directory: bool,
    prepare: impl FnOnce(&Path) -> PrayResult<()>,
) -> PrayResult<()> {
    let name = path
        .file_name()
        .ok_or_else(|| PrayError::Integrity("missing package output name".into()))?;
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    fs::create_dir_all(parent)?;
    let parent_id = directory_id(parent)?;
    let before = output_state(path, directory)?;
    // Reserve one name per destination so a retry cannot strand an interrupted backup.
    let key = crate::hashing::sha256_hex(name.as_encoded_bytes());
    let staging = parent.join(format!(".pray-package-{}", &key[..24]));
    let next = staging.join("next");
    let previous = staging.join("previous");
    match fs::create_dir(&staging) {
        Err(error) if error.kind() == ErrorKind::AlreadyExists => {
            return Err(PrayError::Integrity(format!(
                "package output busy or interrupted: {}. Stop other writers and check for a backup at {} before retrying",
                path.display(), previous.display()
            )));
        }
        other => other?,
    }
    let stage_id = directory_id(&staging)?;
    let check = || {
        if directory_id(parent)? != parent_id || directory_id(&staging)? != stage_id {
            return Err(changed(path));
        }
        Ok(())
    };
    check()?;
    let prepared = prepare(&next);
    check()?;
    let result = prepared.and_then(|()| {
        if output_state(path, directory)? != before {
            return Err(changed(path));
        }
        check()?;
        if before.is_none() && !directory {
            return Ok(fs::hard_link(&next, path)?);
        }
        if before.is_some() && directory {
            fs::rename(path, &previous)?;
            check()?;
            if let Err(error) = rename_to_vacant(&next, path) {
                check()?;
                return restore(&previous, path, error);
            }
        } else if directory {
            rename_to_vacant(&next, path)?;
        } else {
            fs::rename(&next, path)?;
        }
        Ok(())
    });
    check()?;
    if result.is_err()
        && !matches!(fs::symlink_metadata(&previous), Err(e) if e.kind()==ErrorKind::NotFound)
    {
        return result;
    }
    if result.is_ok() && directory && before.is_some() {
        // A writer can keep an old file open across both renames.
        if !matches!(output_state(&previous, true), Ok(state) if state == before) {
            return Err(PrayError::Integrity(format!(
                "installed {}, but could not verify the old files. Check the backup at {} before retrying",
                path.display(),
                previous.display()
            )));
        }
        check()?;
    }
    let cleanup = fs::remove_dir_all(&staging);
    result?;
    cleanup?;
    Ok(())
}

fn changed(path: &Path) -> PrayError {
    PrayError::Integrity(format!("package output changed: {}", path.display()))
}

fn rename_to_vacant(from: &Path, to: &Path) -> std::io::Result<()> {
    match fs::symlink_metadata(to) {
        Err(e) if e.kind() == ErrorKind::NotFound => fs::rename(from, to),
        Err(e) => Err(e),
        Ok(_) => Err(ErrorKind::AlreadyExists.into()),
    }
}

fn restore(previous: &Path, path: &Path, error: std::io::Error) -> PrayResult<()> {
    rename_to_vacant(previous, path).map_err(|restore| {
        PrayError::Integrity(format!(
            "cannot replace package ({error}) or restore {} ({restore})",
            previous.display()
        ))
    })?;
    Err(error.into())
}

fn directory_id(path: &Path) -> PrayResult<(u64, u64)> {
    let metadata = fs::symlink_metadata(path)?;
    if !metadata.is_dir() || crate::paths::redirected(&metadata) {
        return Err(changed(path));
    }
    Ok(file_identity(&metadata)?)
}

#[derive(PartialEq)]
struct OutputEntry {
    id: (u64, u64),
    size: u64,
    modified: std::time::SystemTime,
    #[cfg(unix)]
    changed: (i64, i64),
}

fn output_state(
    path: &Path,
    directory: bool,
) -> PrayResult<Option<BTreeMap<PathBuf, OutputEntry>>> {
    let root = match fs::symlink_metadata(path) {
        Ok(metadata) => metadata,
        Err(error) if error.kind() == ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(error.into()),
    };
    let mut pending = vec![(path.to_owned(), root)];
    let mut entries = BTreeMap::new();
    while let Some((current, metadata)) = pending.pop() {
        #[cfg(unix)]
        use std::os::unix::fs::MetadataExt;
        if crate::paths::redirected(&metadata)
            || !(metadata.is_dir() || metadata.is_file())
            || (current == path && metadata.is_dir() != directory)
        {
            return Err(PrayError::Integrity(format!(
                "unexpected package output type: {}",
                current.display()
            )));
        }
        if metadata.is_dir() {
            for entry in fs::read_dir(&current)? {
                let child = entry?.path();
                pending.push((child.clone(), fs::symlink_metadata(child)?));
            }
        }
        let relative = current.strip_prefix(path).map_err(|_| changed(path))?;
        entries.insert(
            relative.to_owned(),
            OutputEntry {
                id: file_identity(&metadata)?,
                size: metadata.len(),
                modified: metadata.modified()?,
                #[cfg(unix)]
                // Moving the directory changes its own ctime even when no contents changed.
                changed: if directory && relative.as_os_str().is_empty() {
                    (0, 0)
                } else {
                    (metadata.ctime(), metadata.ctime_nsec())
                },
            },
        );
    }
    Ok(Some(entries))
}

#[cfg(test)]
#[path = "package_output_tests.rs"]
mod tests;
