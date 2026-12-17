use crate::{PrayError, PrayResult};
use std::fs;
use std::path::Path;

pub fn replace_executable(installed: &Path, staged: &Path) -> PrayResult<()> {
    if !staged.is_file() {
        return Err(PrayError::Integrity(format!(
            "staged executable missing: {}",
            staged.display()
        )));
    }
    let parent = installed.parent().ok_or_else(|| {
        PrayError::Unsupported(format!(
            "cannot replace executable without parent: {}",
            installed.display()
        ))
    })?;
    fs::create_dir_all(parent)?;
    let file_name = installed.file_name().ok_or_else(|| {
        PrayError::Unsupported(format!(
            "cannot replace executable without file name: {}",
            installed.display()
        ))
    })?;
    let staged_next = parent.join(format!("{}.pray-next", file_name.to_string_lossy()));
    let backup = parent.join(format!("{}.pray-previous", file_name.to_string_lossy()));
    let _ = fs::remove_file(&staged_next);
    let _ = fs::remove_file(&backup);
    fs::copy(staged, &staged_next)?;
    set_executable_bit(&staged_next)?;
    if installed.exists() {
        fs::rename(installed, &backup).map_err(|error| {
            let _ = fs::remove_file(&staged_next);
            PrayError::Io(error)
        })?;
    }
    if let Err(error) = fs::rename(&staged_next, installed) {
        if backup.exists() {
            let _ = fs::rename(&backup, installed);
        }
        let _ = fs::remove_file(&staged_next);
        return Err(PrayError::Io(error));
    }
    let _ = fs::remove_file(&backup);
    Ok(())
}

#[cfg(unix)]
fn set_executable_bit(path: &Path) -> PrayResult<()> {
    use std::os::unix::fs::PermissionsExt;
    let mut permissions = fs::metadata(path)?.permissions();
    permissions.set_mode(permissions.mode() | 0o111);
    fs::set_permissions(path, permissions)?;
    Ok(())
}

#[cfg(not(unix))]
fn set_executable_bit(_path: &Path) -> PrayResult<()> {
    Ok(())
}
