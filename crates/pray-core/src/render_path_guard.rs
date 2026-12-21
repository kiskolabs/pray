use crate::{PrayError, PrayResult};
use std::fs;
use std::io::ErrorKind;
use std::path::Path;

#[cfg(unix)]
pub(crate) fn file_identity(metadata: &fs::Metadata) -> std::io::Result<(u64, u64)> {
    use std::os::unix::fs::MetadataExt;
    Ok((metadata.dev(), metadata.ino()))
}

#[cfg(not(unix))]
pub(crate) fn file_identity(metadata: &fs::Metadata) -> std::io::Result<(u64, u64)> {
    let created = metadata
        .created()?
        .duration_since(std::time::UNIX_EPOCH)
        .map_err(std::io::Error::other)?;
    Ok((created.as_secs(), created.subsec_nanos().into()))
}

pub fn redirected(metadata: &fs::Metadata) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        const FILE_ATTRIBUTE_REPARSE_POINT: u32 = 0x400;
        metadata.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT != 0
    }
    #[cfg(not(windows))]
    metadata.file_type().is_symlink()
}

pub(crate) fn destination(root: &Path, display: &str) -> PrayResult<std::path::PathBuf> {
    let relative = crate::paths::validate_destination_path(display)?;
    ensure_safe_destination_ancestors(root, relative.as_path(), display)?;
    Ok(relative.join_root(root))
}

pub(crate) fn ensure_safe_destination_ancestors(
    project_root: &Path,
    relative: &Path,
    display: &str,
) -> PrayResult<()> {
    let Some(parent) = relative.parent() else {
        return Ok(());
    };
    let mut current = project_root.to_path_buf();
    for component in parent.components() {
        current.push(component);
        match fs::symlink_metadata(&current) {
            Ok(metadata) if redirected(&metadata) => {
                return Err(PrayError::Render(format!(
                    "refusing to write `{display}` because a destination parent is a symbolic link"
                )));
            }
            Ok(metadata) if metadata.is_dir() => {}
            Ok(_) => {
                return Err(PrayError::Render(format!(
                    "refusing to write `{display}`; a destination parent is not a directory"
                )));
            }
            Err(error) if error.kind() == ErrorKind::NotFound => {}
            Err(error) => return Err(error.into()),
        }
    }
    Ok(())
}
