use crate::{PrayError, PrayResult};
use std::fs;
use std::io;
use std::path::{Path, PathBuf};

pub fn user_home_directory() -> Option<PathBuf> {
    nonempty_env_path("HOME")
        .or_else(|| nonempty_env_path("USERPROFILE"))
        .or_else(home_from_drive_and_path)
}

pub fn persistent_pray_home() -> PrayResult<PathBuf> {
    if let Ok(path) = std::env::var("PRAY_USER_HOME") {
        if !path.trim().is_empty() {
            return Ok(PathBuf::from(path));
        }
    }
    let home = user_home_directory()
        .ok_or_else(|| PrayError::Unsupported("cannot determine home directory".into()))?;
    Ok(home.join(".pray"))
}

fn nonempty_env_path(name: &str) -> Option<PathBuf> {
    let value = std::env::var_os(name)?;
    if value.is_empty() {
        None
    } else {
        Some(PathBuf::from(value))
    }
}

fn home_from_drive_and_path() -> Option<PathBuf> {
    let drive = std::env::var_os("HOMEDRIVE")?;
    let path = std::env::var_os("HOMEPATH")?;
    if drive.is_empty() || path.is_empty() {
        return None;
    }
    let mut combined = drive;
    combined.push(path);
    Some(PathBuf::from(combined))
}

pub fn effective_trust_home() -> PrayResult<PathBuf> {
    if let Ok(path) = std::env::var("PRAY_HOME") {
        if !path.trim().is_empty() {
            return Ok(PathBuf::from(path));
        }
    }
    persistent_pray_home()
}

pub fn prepare_ephemeral_home() -> PrayResult<PathBuf> {
    let persistent = persistent_pray_home()?;
    let mut random = [0; 16];
    getrandom::fill(&mut random).map_err(|error| io::Error::other(error.to_string()))?;
    let suffix = u128::from_ne_bytes(random);
    let temp_root = std::env::temp_dir().join(format!("pray-ephemeral-{suffix:032x}"));
    let mut builder = fs::DirBuilder::new();
    #[cfg(unix)]
    {
        use std::os::unix::fs::DirBuilderExt;
        builder.mode(0o700);
    }
    builder.create(&temp_root)?;
    if let Err(error) = copy_trust_state(&persistent, &temp_root) {
        let _ = fs::remove_dir_all(&temp_root);
        return Err(error);
    }
    std::env::set_var("PRAY_HOME", temp_root.as_os_str());
    Ok(temp_root)
}

// Only an absent entry enables defaults. A configured link must resolve to a file.
pub(super) fn policy_file_present(path: &Path) -> PrayResult<bool> {
    let invalid = || PrayError::Integrity("trust.toml must resolve to a regular file".into());
    let entry = match fs::symlink_metadata(path) {
        Ok(entry) => entry,
        Err(error) if error.kind() == io::ErrorKind::NotFound => return Ok(false),
        Err(_) => return Err(invalid()),
    };
    if entry.is_file()
        || (entry.is_symlink() && fs::metadata(path).is_ok_and(|target| target.is_file()))
    {
        return Ok(true);
    }
    Err(invalid())
}

pub fn copy_trust_state(from_home: &Path, to_home: &Path) -> PrayResult<()> {
    let policy = super::policy::trust_policy_path(from_home);
    if policy_file_present(&policy)? {
        fs::create_dir_all(to_home)?;
        fs::copy(policy, super::policy::trust_policy_path(to_home))?;
    }
    let source = from_home.join("trust");
    match fs::metadata(&source) {
        Ok(entry) if entry.is_dir() => {
            fs::create_dir_all(to_home)?;
            copy_entry(&source, &to_home.join("trust"), entry.file_type())?;
        }
        Err(error) if error.kind() != io::ErrorKind::NotFound => return Err(error.into()),
        _ => {}
    }
    Ok(())
}

fn copy_entry(source: &Path, destination: &Path, entry: fs::FileType) -> PrayResult<()> {
    if entry.is_file() || (entry.is_symlink() && fs::metadata(source)?.is_file()) {
        fs::copy(source, destination)?;
    } else if entry.is_dir() {
        fs::create_dir_all(destination)?;
        for child in fs::read_dir(source)? {
            let child = child?;
            copy_entry(
                &child.path(),
                &destination.join(child.file_name()),
                child.file_type()?,
            )?;
        }
    } else {
        return Err(PrayError::Unsupported(format!(
            "unsupported trust state entry: {}",
            source.display()
        )));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ephemeral_home_copies_trust_policy() {
        let base = std::env::temp_dir().join(format!("pray-home-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(base.join("trust/allowed_signers")).expect("dirs");
        fs::write(base.join("trust.toml"), "[default]\nallow = true\n").expect("policy");
        fs::write(
            base.join("trust/allowed_signers/example.signers"),
            "signer\n",
        )
        .expect("signers");

        let ephemeral = base.join("ephemeral");
        copy_trust_state(&base, &ephemeral).expect("copy");

        assert!(ephemeral.join("trust.toml").is_file());
        assert!(ephemeral
            .join("trust/allowed_signers/example.signers")
            .is_file());

        let _ = fs::remove_dir_all(&base);
    }
}
