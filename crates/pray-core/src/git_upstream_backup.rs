use super::{fetch_into, git_text, GitUpstreamCache, LockedGitUpstream};
use crate::git_upstream_command::initialize_bare;
use crate::{PrayError, PrayResult};
use std::fs;
use std::path::{Path, PathBuf};

impl GitUpstreamCache<'_> {
    pub(super) fn restore_backup(&self, locked: &LockedGitUpstream, path: &Path) -> PrayResult<()> {
        let path = path.canonicalize()?;
        let source = path
            .to_str()
            .ok_or_else(|| PrayError::Integrity("Git backup path must be UTF-8".into()))?;
        let staging = BackupDirectory::new(self.db.parent().unwrap())?;
        initialize_bare(&staging.0, &locked.commit)?;
        if path.is_file() {
            git_text(&staging.0, &["bundle", "unbundle", source], true)?;
        } else if path.is_dir() {
            fetch_into(&staging.0, source, &locked.commit, true, false)?;
        } else {
            return Err(PrayError::Integrity(
                "Git backup must be a local repository or bundle".into(),
            ));
        }
        let snapshot = self.read_at(&staging.0, &locked.commit)?;
        if snapshot.lock.tree_hash != locked.tree_hash {
            return Err(PrayError::Integrity(
                "locked Git upstream tree hash mismatch".into(),
            ));
        }
        self.trust_at(&staging.0, &locked.commit)?;
        self.initialize(&locked.commit)?;
        let reference = "refs/pray/recovery";
        git_text(&staging.0, &["update-ref", reference, &locked.commit], true)?;
        self.fetch(staging.0.to_str().unwrap(), reference, true, false)?;
        self.verify_locked(locked, &self.read(&locked.commit)?)
    }
}

struct BackupDirectory(PathBuf);

impl BackupDirectory {
    fn new(parent: &Path) -> PrayResult<Self> {
        let mut random = [0; 16];
        getrandom::fill(&mut random).map_err(std::io::Error::other)?;
        let suffix = u128::from_ne_bytes(random);
        let path = parent.join(format!(".fork-recovery-{suffix:032x}"));
        let mut builder = fs::DirBuilder::new();
        #[cfg(unix)]
        {
            use std::os::unix::fs::DirBuilderExt;
            builder.mode(0o700);
        }
        builder.create(&path)?;
        Ok(Self(path))
    }
}

impl Drop for BackupDirectory {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}
