use crate::source_path::{read_spec_with, DeclaredRead, DirectoryCheck, OpenedRead};
use crate::PrayResult;
use std::path::{Path, PathBuf};

pub(crate) struct PackageReader<'a> {
    root: &'a Path,
    spec_identity: Option<(u64, u64)>,
    #[cfg(any(target_os = "linux", target_os = "macos"))]
    directory: rustix::fs::Dir,
}

impl PackageReader<'_> {
    pub(crate) fn read_spec(&mut self, path: &Path) -> PrayResult<String> {
        read_spec_with(self.root, path, |name| {
            let opened = self.read(name, "prayspec")?;
            self.spec_identity = opened.identity;
            Ok(opened.content)
        })
    }

    pub(crate) fn read_package_file(
        &self,
        relative: &str,
        spec_path: &Path,
        text: &str,
    ) -> PrayResult<DeclaredRead> {
        let opened = self.read(relative, "package file")?;
        if let DeclaredRead::Bytes(bytes) = &opened.content {
            if bytes != text.as_bytes() && self.is_spec(relative, opened.identity, spec_path)? {
                return Err(crate::PrayError::Integrity(format!(
                    "prayspec changed during resolution: {relative}"
                )));
            }
        }
        Ok(opened.content)
    }

    fn is_spec(
        &self,
        relative: &str,
        identity: Option<(u64, u64)>,
        path: &Path,
    ) -> PrayResult<bool> {
        if identity.is_some() && identity == self.spec_identity {
            return Ok(true);
        }
        let file = Path::new(relative);
        if !file
            .extension()
            .is_some_and(|ext| ext.eq_ignore_ascii_case("prayspec"))
        {
            return Ok(false);
        }
        let Some(name) = path.file_name().and_then(|name| name.to_str()) else {
            return Ok(false);
        };
        let file = file.strip_prefix(".").unwrap_or(file);
        if file == Path::new(name) {
            return Ok(true);
        }
        if file.parent() != Some(Path::new("")) || identity.is_none() {
            return Ok(false);
        }
        // A replacement may have a new inode under a case or normalization alias.
        Ok(self.current_identity(name)? == identity)
    }
}

#[cfg(not(any(target_os = "linux", target_os = "macos")))]
impl<'a> PackageReader<'a> {
    pub(crate) fn open(root: &'a Path, _: Option<&DirectoryCheck>) -> PrayResult<Self> {
        Ok(Self {
            root,
            spec_identity: None,
        })
    }

    fn current_identity(&self, _: &str) -> PrayResult<Option<(u64, u64)>> {
        Ok(None)
    }

    pub(crate) fn discover(&mut self) -> PrayResult<PathBuf> {
        crate::paths::find_prayspec_file(self.root)
    }

    pub(crate) fn read(&self, relative: &str, label: &str) -> PrayResult<OpenedRead> {
        Ok(OpenedRead {
            content: crate::source_path::read_declared_file(self.root, relative, label)?,
            identity: None,
        })
    }
}

#[cfg(any(target_os = "linux", target_os = "macos"))]
#[path = "package_reader_anchored.rs"]
mod anchored;
