use crate::{PrayError, PrayResult};
use std::fs::{self, OpenOptions};
use std::io::ErrorKind;
use std::path::{Component, Path};

#[path = "source_open.rs"]
mod opened;
pub(crate) use opened::{read_opened, OpenedRead};

pub(crate) enum DeclaredRead {
    Missing,
    Bytes(Vec<u8>),
}

pub(crate) fn declared_directory(
    root: &Path,
    relative: &str,
    label: &str,
) -> PrayResult<std::path::PathBuf> {
    match checked_directory(root, relative, label) {
        Ok((path, _)) => Ok(path),
        Err(PrayError::Io(error)) if error.kind() == ErrorKind::NotFound => Ok(root.join(relative)),
        Err(error) => Err(error),
    }
}

#[derive(Debug, Clone)]
pub(crate) struct DirectoryCheck {
    depth: usize,
    identity: Option<(u64, u64)>,
}

fn directory_metadata(path: &Path) -> PrayResult<fs::Metadata> {
    // A trailing separator can make lstat follow the final symbolic link.
    let metadata = fs::symlink_metadata(path.components().as_path())?;
    if crate::render_path_guard::redirected(&metadata) {
        return Err(PrayError::Integrity(format!(
            "package directory is a symbolic link: {}",
            path.display()
        )));
    }
    Ok(metadata)
}

impl DirectoryCheck {
    pub(crate) fn verify(&self, path: &Path) -> PrayResult<()> {
        self.verify_metadata(path, &directory_metadata(path)?)
    }

    pub(crate) fn verify_metadata(&self, path: &Path, metadata: &fs::Metadata) -> PrayResult<()> {
        if !metadata.is_dir()
            || self.identity.is_some_and(|id| {
                crate::render_path_guard::file_identity(metadata).ok() != Some(id)
            })
        {
            return Err(PrayError::Integrity(format!(
                "package directory changed: {}",
                path.display()
            )));
        }
        Ok(())
    }
}

pub(crate) fn verify_package_directory(
    path: &Path,
    check: Option<&DirectoryCheck>,
) -> PrayResult<()> {
    if let Some(check) = check {
        for parent in path.ancestors().take(check.depth).skip(1) {
            directory_metadata(parent)?;
        }
        check.verify(path)
    } else {
        directory_metadata(path).map(|_| ())
    }
}

pub(crate) fn checked_directory(
    root: &Path,
    relative: &str,
    label: &str,
) -> PrayResult<(std::path::PathBuf, DirectoryCheck)> {
    let mut last = None;
    let mut depth = 0;
    let mut current = root.to_path_buf();
    current.reserve(relative.len() + 1);
    for component in Path::new(relative).components() {
        match component {
            Component::Normal(_) | Component::ParentDir => current.push(component),
            Component::CurDir => continue,
            _ => {
                return Err(PrayError::Integrity(format!(
                    "{label} escapes its root: {relative}"
                )));
            }
        }
        let metadata = fs::symlink_metadata(&current)?;
        if crate::render_path_guard::redirected(&metadata) {
            return Err(PrayError::Integrity(format!(
                "{label} is a symbolic link: {relative}"
            )));
        }
        last = Some(metadata);
        depth += 1;
    }
    let metadata = match last {
        Some(metadata) => metadata,
        None => directory_metadata(root)?,
    };
    let check = DirectoryCheck {
        depth,
        identity: crate::render_path_guard::file_identity(&metadata).ok(),
    };
    Ok((root.join(relative), check))
}

pub(crate) fn read_declared_file(
    root: &Path,
    relative: &str,
    label: &str,
) -> PrayResult<DeclaredRead> {
    read_declared_file_bounded(root, relative, label, u64::MAX - 1)
}

pub(crate) fn read_declared_file_bounded(
    root: &Path,
    relative: &str,
    label: &str,
    limit: u64,
) -> PrayResult<DeclaredRead> {
    let mut current = root.to_path_buf();
    current.reserve(relative.len() + 1);
    let mut parts = Vec::new();
    for component in Path::new(relative).components() {
        match component {
            Component::Normal(part) => parts.push(part),
            Component::CurDir => {}
            _ => {
                return Err(PrayError::Integrity(format!(
                    "{label} escapes its root: {relative}"
                )));
            }
        }
    }
    if parts.is_empty() {
        return Ok(DeclaredRead::Missing);
    }
    for (index, part) in parts.iter().enumerate() {
        current.push(part);
        let last = index + 1 == parts.len();
        // Final leaf: open with O_NOFOLLOW instead of a separate metadata probe.
        if last {
            return read_without_following(&current, label, relative, limit);
        }
        let metadata = match fs::symlink_metadata(&current) {
            Ok(metadata) => metadata,
            Err(error) if error.kind() == ErrorKind::NotFound => return Ok(DeclaredRead::Missing),
            Err(error) => return Err(error.into()),
        };
        if crate::render_path_guard::redirected(&metadata) {
            return Err(PrayError::Integrity(format!(
                "{label} is a symbolic link: {relative}"
            )));
        }
        if !metadata.is_dir() {
            return Ok(DeclaredRead::Missing);
        }
    }
    Ok(DeclaredRead::Missing)
}

fn read_without_following(
    path: &Path,
    label: &str,
    relative: &str,
    limit: u64,
) -> PrayResult<DeclaredRead> {
    let mut options = OpenOptions::new();
    options.read(true);
    add_no_follow(&mut options);
    Ok(read_opened(options.open(path), label, relative, limit)?.content)
}

#[cfg(unix)]
pub(crate) fn add_no_follow(options: &mut OpenOptions) {
    use std::os::unix::fs::OpenOptionsExt;
    options.custom_flags(libc::O_NOFOLLOW | libc::O_NONBLOCK);
}

#[cfg(windows)]
pub(crate) fn add_no_follow(options: &mut OpenOptions) {
    use std::os::windows::fs::OpenOptionsExt;
    const FILE_FLAG_OPEN_REPARSE_POINT: u32 = 0x0020_0000;
    options.custom_flags(FILE_FLAG_OPEN_REPARSE_POINT);
}

#[cfg(not(any(windows, unix)))]
pub(crate) fn add_no_follow(_options: &mut OpenOptions) {}

pub(crate) fn read_spec(root: &Path, spec_path: &Path) -> PrayResult<String> {
    read_spec_with(root, spec_path, |name| {
        read_declared_file(root, name, "prayspec")
    })
}

pub(crate) fn read_spec_with(
    root: &Path,
    spec_path: &Path,
    read: impl FnOnce(&str) -> PrayResult<DeclaredRead>,
) -> PrayResult<String> {
    let spec_name = spec_path
        .file_name()
        .and_then(|name| name.to_str())
        .ok_or_else(|| PrayError::Resolution(format!("no prayspec file found in {:?}", root)))?;
    let spec_text = match read(spec_name)? {
        DeclaredRead::Bytes(bytes) => String::from_utf8(bytes)
            .map_err(|error| std::io::Error::new(std::io::ErrorKind::InvalidData, error))?,
        DeclaredRead::Missing => {
            return Err(PrayError::Resolution(format!(
                "no prayspec file found in {:?}",
                root
            )));
        }
    };
    Ok(spec_text)
}
