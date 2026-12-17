use pray_core::{PrayError, PrayResult};
use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};

pub(crate) fn cargo_install_cleaned() -> PrayResult<()> {
    let target = staging_directory("cargo-target")?;
    let result = run_cargo_install(&target);
    let _ = fs::remove_dir_all(&target);
    result
}

fn run_cargo_install(target: &Path) -> PrayResult<()> {
    let status = Command::new("cargo")
        .args(["install", "pray-cli", "--locked", "--force"])
        .env("CARGO_TARGET_DIR", target)
        .status()
        .map_err(|error| {
            PrayError::Unsupported(format!(
                "failed to run cargo install: {error} (is cargo on PATH?)"
            ))
        })?;
    if status.success() {
        return Ok(());
    }
    Err(PrayError::Unsupported(
        "pray upgrade failed: cargo install returned a non-zero exit status".into(),
    ))
}

pub(crate) fn staging_directory(label: &str) -> PrayResult<PathBuf> {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_err(|error| PrayError::Unsupported(format!("system clock error: {error}")))?
        .as_nanos();
    let root = env::temp_dir().join(format!("pray-upgrade-{label}-{nanos}"));
    fs::create_dir_all(&root)?;
    Ok(root)
}

#[cfg(test)]
mod tests {
    use super::staging_directory;
    use pray_core::PrayResult;
    use std::fs;
    use std::path::PathBuf;
    use std::process::Command;
    use std::sync::{Mutex, OnceLock};

    fn path_lock() -> &'static Mutex<()> {
        static LOCK: OnceLock<Mutex<()>> = OnceLock::new();
        LOCK.get_or_init(|| Mutex::new(()))
    }

    fn cargo_install_cleaned_with(command: &mut Command) -> (PrayResult<()>, PathBuf) {
        let target = staging_directory("cargo-target").expect("stage");
        let status = command.env("CARGO_TARGET_DIR", &target).status();
        let result = match status {
            Ok(status) if status.success() => Ok(()),
            Ok(_) => Err(pray_core::PrayError::Unsupported(
                "pray upgrade failed: cargo install returned a non-zero exit status".into(),
            )),
            Err(error) => Err(pray_core::PrayError::Unsupported(format!(
                "failed to run cargo install: {error} (is cargo on PATH?)"
            ))),
        } as PrayResult<()>;
        let _ = fs::remove_dir_all(&target);
        (result, target)
    }

    #[test]
    fn staging_directory_is_created() {
        let root = staging_directory("test").expect("stage");
        assert!(root.is_dir());
        let _ = fs::remove_dir_all(&root);
    }

    #[cfg(unix)]
    #[test]
    fn cargo_install_cleaned_removes_target_after_success() {
        use std::os::unix::fs::PermissionsExt;
        let _guard = path_lock().lock().expect("lock");
        let bin_dir = staging_directory("fake-cargo-bin").expect("bin");
        let fake_cargo = bin_dir.join("cargo");
        let script = "#!/bin/sh\nmkdir -p \"$CARGO_TARGET_DIR/debug\"\nprintf ok > \"$CARGO_TARGET_DIR/debug/built\"\nexit 0\n";
        fs::write(&fake_cargo, script).expect("write cargo");
        let mut permissions = fs::metadata(&fake_cargo).expect("meta").permissions();
        permissions.set_mode(0o755);
        fs::set_permissions(&fake_cargo, permissions).expect("chmod");
        let mut command = Command::new(&fake_cargo);
        let (result, target) = cargo_install_cleaned_with(&mut command);
        let _ = fs::remove_dir_all(&bin_dir);
        assert!(result.is_ok(), "{result:?}");
        assert!(!target.exists(), "target dir should be removed: {target:?}");
    }
}
