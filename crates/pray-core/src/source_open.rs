use super::DeclaredRead;
use crate::{PrayError, PrayResult};
use std::fs;
use std::io::{ErrorKind, Read};

pub(crate) struct OpenedRead {
    pub(crate) content: DeclaredRead,
    pub(crate) identity: Option<(u64, u64)>,
}

impl OpenedRead {
    pub(crate) fn missing() -> Self {
        Self {
            content: DeclaredRead::Missing,
            identity: None,
        }
    }
}

pub(crate) fn read_opened(
    opened: std::io::Result<fs::File>,
    label: &str,
    relative: &str,
    limit: u64,
) -> PrayResult<OpenedRead> {
    let mut file = match opened {
        Ok(file) => file,
        Err(error) if is_symlink_open_error(&error) => {
            return Err(PrayError::Integrity(format!(
                "{label} is a symbolic link: {relative}"
            )));
        }
        Err(error) if matches!(error.kind(), ErrorKind::NotFound | ErrorKind::NotADirectory) => {
            return Ok(OpenedRead::missing())
        }
        Err(error) => return Err(error.into()),
    };
    let metadata = file.metadata()?;
    if metadata.is_dir() {
        return Err(PrayError::Integrity(format!(
            "{label} is a directory: {relative}"
        )));
    }
    if crate::render_path_guard::redirected(&metadata) || !metadata.is_file() {
        return Err(PrayError::Integrity(format!(
            "{label} is not a regular file: {relative}"
        )));
    }
    let oversized = || PrayError::Integrity(format!("{label} exceeds package limits: {relative}"));
    if metadata.len() > limit {
        return Err(oversized());
    }
    let bytes = read_rest(&mut file.by_ref().take(limit.saturating_add(1)))?;
    if bytes.len() as u64 > limit {
        return Err(oversized());
    }
    Ok(OpenedRead {
        content: DeclaredRead::Bytes(bytes),
        identity: crate::render_path_guard::file_identity(&metadata).ok(),
    })
}

fn read_rest(file: &mut impl Read) -> PrayResult<Vec<u8>> {
    let mut bytes = Vec::new();
    let mut buffer = [0u8; 8192];
    loop {
        match file.read(&mut buffer) {
            Ok(0) => return Ok(bytes),
            Ok(read) => bytes.extend_from_slice(&buffer[..read]),
            Err(error) if error.kind() == ErrorKind::Interrupted => {}
            Err(error) => return Err(error.into()),
        }
    }
}

fn is_symlink_open_error(error: &std::io::Error) -> bool {
    #[cfg(unix)]
    {
        error.raw_os_error() == Some(libc::ELOOP)
    }
    #[cfg(not(unix))]
    {
        let _ = error;
        false
    }
}
