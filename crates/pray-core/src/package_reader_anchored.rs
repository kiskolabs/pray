use super::*;
use crate::{paths, source_path, PrayError};
use rustix::fs::{openat, statat, AtFlags, Dir, FileType, Mode, OFlags};
use std::ffi::OsStr;
use std::fs::File;
use std::io;
use std::os::unix::ffi::OsStrExt;
use std::path::Component;

impl<'a> PackageReader<'a> {
    pub(crate) fn open(root: &'a Path, check: Option<&DirectoryCheck>) -> PrayResult<Self> {
        let flags = OFlags::RDONLY | OFlags::DIRECTORY | OFlags::CLOEXEC | OFlags::NOFOLLOW;
        let file = File::from(
            rustix::fs::open(root.components().as_path(), flags, Mode::empty())
                .map_err(io::Error::from)?,
        );
        if let Some(check) = check {
            check.verify_metadata(root, &file.metadata()?)?;
        }
        let directory = Dir::new(file).map_err(io::Error::from)?;
        Ok(Self {
            root,
            directory,
            spec_identity: None,
        })
    }

    pub(crate) fn discover(&mut self) -> PrayResult<PathBuf> {
        let mut found = None;
        while let Some(entry) = self.directory.read() {
            let entry = entry.map_err(io::Error::from)?;
            let name = OsStr::from_bytes(entry.file_name().to_bytes());
            if Path::new(name)
                .extension()
                .is_none_or(|ext| ext != "prayspec")
            {
                continue;
            }
            let kind = match entry.file_type() {
                FileType::Unknown => {
                    let fd = self.directory.fd().map_err(io::Error::from)?;
                    let stat =
                        statat(fd, name, AtFlags::SYMLINK_NOFOLLOW).map_err(io::Error::from)?;
                    FileType::from_raw_mode(stat.st_mode)
                }
                kind => kind,
            };
            if kind != FileType::Directory {
                paths::record_prayspec(self.root, name, kind == FileType::RegularFile, &mut found)?;
            }
        }
        paths::finish_prayspec(self.root, found)
    }

    pub(crate) fn read(&self, relative: &str, label: &str) -> PrayResult<OpenedRead> {
        let path = Path::new(relative);
        let path = path
            .strip_prefix(".")
            .unwrap_or(path)
            .components()
            .as_path();
        if path
            .components()
            .any(|part| !matches!(part, Component::Normal(_)))
        {
            return Err(PrayError::Integrity(format!(
                "{label} escapes its root: {relative}"
            )));
        }
        if path.as_os_str().is_empty() {
            return Ok(OpenedRead::missing());
        }
        source_path::read_opened(self.open_file(path), label, relative, u64::MAX - 1)
    }

    pub(super) fn current_identity(&self, name: &str) -> PrayResult<Option<(u64, u64)>> {
        let metadata = self.open_file(Path::new(name))?.metadata()?;
        Ok(Some(crate::render_path_guard::file_identity(&metadata)?))
    }

    fn open_file(&self, path: &Path) -> io::Result<File> {
        let root = self.directory.fd()?;
        let flags = OFlags::RDONLY | OFlags::CLOEXEC | OFlags::NONBLOCK;
        #[cfg(target_os = "macos")]
        let file = openat(root, path, flags | OFlags::NOFOLLOW_ANY, Mode::empty())?;
        #[cfg(target_os = "linux")]
        let file = {
            use rustix::fd::{AsFd, OwnedFd};
            use rustix::io::Errno;
            let mut parent: Option<OwnedFd> = None;
            let mut parts = path.iter();
            let name = parts.next_back().unwrap();
            for part in parts {
                let dir = parent.as_ref().map_or(root, AsFd::as_fd);
                let options = OFlags::PATH | OFlags::CLOEXEC | OFlags::NOFOLLOW | OFlags::DIRECTORY;
                parent = Some(match openat(dir, part, options, Mode::empty()) {
                    Err(Errno::NOTDIR) => {
                        let stat = statat(dir, part, AtFlags::SYMLINK_NOFOLLOW)?;
                        if FileType::from_raw_mode(stat.st_mode) == FileType::Symlink {
                            return Err(Errno::LOOP.into());
                        }
                        return Err(Errno::NOENT.into());
                    }
                    result => result?,
                });
            }
            openat(
                parent.as_ref().map_or(root, AsFd::as_fd),
                name,
                flags | OFlags::NOFOLLOW,
                Mode::empty(),
            )?
        };
        Ok(File::from(file))
    }
}
