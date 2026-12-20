use crate::{PrayError, PrayResult};
use std::fs;
use std::path::Path;

pub fn replace_executable(installed: &Path, staged: &Path) -> PrayResult<()> {
    if !fs::symlink_metadata(staged)?.is_file()
        || (installed.try_exists()? && !fs::symlink_metadata(installed)?.is_file())
    {
        return Err(PrayError::Integrity(
            "Upgrade requires regular files.".into(),
        ));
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
    let mut next = fs::File::create_new(&staged_next)?;
    let result = (|| {
        std::io::copy(&mut fs::File::open(staged)?, &mut next)?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            next.set_permissions(fs::Permissions::from_mode(0o755))?;
        }
        next.sync_all()?;
        drop(next);
        #[cfg(windows)]
        if installed.exists() {
            // A running Windows executable may need to move out of the way first.
            let backup = parent.join(format!("{}.pray-previous", file_name.to_string_lossy()));
            if backup.try_exists()? {
                return Err(PrayError::Integrity(
                    "Recover the previous upgrade before retrying.".into(),
                ));
            }
            fs::rename(installed, &backup)?;
            if let Err(error) = fs::rename(&staged_next, installed) {
                fs::rename(&backup, installed)?;
                return Err(PrayError::Io(error));
            }
            let _ = fs::remove_file(backup);
            return Ok(());
        }
        fs::rename(&staged_next, installed)?;
        Ok(())
    })();
    if result.is_err() {
        let _ = fs::remove_file(&staged_next);
    }
    result
}
