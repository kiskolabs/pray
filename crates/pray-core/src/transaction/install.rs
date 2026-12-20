use super::*;

impl Journal {
    pub(super) fn displaced(&self, display: &str) -> PathBuf {
        let key = crate::hashing::sha256_hex(display.as_bytes());
        self.directory.join(format!("{key}.held"))
    }

    pub(super) fn install(
        &self,
        display: &str,
        expected: Option<&[u8]>,
        bytes: Option<&[u8]>,
        mode: u32,
        pending: Option<usize>,
    ) -> PrayResult<()> {
        // A matching digest does not prove that our pending write took place.
        let refuse = || {
            if let Some(index) = pending {
                self.append(&Record::Undone { index })?;
            }
            Err(changed(display))
        };
        let path = self.destination(display)?;
        let parent = path.parent().unwrap();
        fs::create_dir_all(parent)?;
        self.destination(display)?;
        let temporary = self.directory.join(format!("{}.stage", token()?));
        if let Some(bytes) = bytes {
            let mut file = private_file(&temporary)?;
            file.write_all(bytes)?;
            #[cfg(unix)]
            {
                use std::os::unix::fs::PermissionsExt;
                file.set_permissions(fs::Permissions::from_mode(mode & 0o777))?;
            }
            file.sync_all()?;
        }
        if snapshot(&path)?.as_deref() != expected {
            return refuse();
        }
        self.destination(display)?;
        #[cfg(test)]
        if let Some(edit) = crate::transaction::destination_tests::AT_MUTATION.take() {
            match edit {
                Some(bytes) => fs::write(&path, bytes)?,
                None => fs::remove_file(&path)?,
            }
        }
        if let Some(expected) = expected {
            // Validate the actual displaced file, not just the earlier path lookup.
            let held = self.displaced(display);
            if snapshot(&held)?.is_some() {
                return Err(changed(display));
            }
            if let Err(error) = fs::rename(&path, &held) {
                if error.kind() == std::io::ErrorKind::NotFound {
                    return refuse();
                }
                return Err(error.into());
            }
            if snapshot(&held)?.as_deref() != Some(expected) {
                fs::hard_link(&held, self.destination(display)?)?;
                self.sync_parents(&path)?;
                fs::remove_file(held)?;
                sync_directory(&self.directory)?;
                return refuse();
            }
            fs::remove_file(held)?;
        }
        self.destination(display)?;
        if bytes.is_some() {
            #[cfg(test)]
            if crate::transaction::destination_tests::AT_PUBLICATION.take() {
                fs::write(&path, "candidate")?;
            }
            if let Err(error) = fs::hard_link(&temporary, &path) {
                if error.kind() == std::io::ErrorKind::AlreadyExists {
                    return refuse();
                }
                return Err(error.into());
            }
            fs::remove_file(&temporary)?;
        } else if snapshot(&path)?.is_some() {
            return refuse();
        }
        self.sync_parents(&path)
    }

    pub(super) fn sync_parents(&self, path: &Path) -> PrayResult<()> {
        let mut current = path.parent().unwrap();
        loop {
            match sync_directory(current) {
                Err(crate::PrayError::Io(error))
                    if error.kind() == std::io::ErrorKind::NotFound => {}
                result => result?,
            }
            if current == self.root {
                break;
            }
            current = current
                .parent()
                .ok_or_else(|| failure("destination is outside this project"))?;
        }
        Ok(())
    }
}
