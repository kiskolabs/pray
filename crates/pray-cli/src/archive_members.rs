use pray_core::paths::normalize_package_relative_path;
use pray_core::resource_limits::{
    MAX_ARCHIVE_ENTRIES, MAX_ARCHIVE_ENTRY_BYTES, MAX_ARCHIVE_TOTAL_BYTES,
};
use pray_core::{PrayError, PrayResult};
use std::collections::BTreeSet;
use std::io::{self, Write};
use std::path::{Path, PathBuf};

pub(crate) fn append_archive_file(
    archive: &mut tar::Builder<impl Write>,
    path: &Path,
    contents: &[u8],
) -> PrayResult<()> {
    let mut header = tar::Header::new_gnu();
    header.set_size(contents.len() as u64);
    header.set_mode(0o644);
    header.set_mtime(0);
    header.set_uid(0);
    header.set_gid(0);
    header.set_cksum();
    archive.append_data(&mut header, path, contents)?;
    Ok(())
}

pub(crate) fn append_unique_archive_file(
    archive: &mut tar::Builder<impl Write>,
    written_paths: &mut BTreeSet<PathBuf>,
    path: &Path,
    contents: &[u8],
    auto_included_prayspec: &Path,
) -> PrayResult<()> {
    let Some(normalized) = record_archive_path(written_paths, path, auto_included_prayspec)? else {
        return Ok(());
    };
    if written_paths.len() > MAX_ARCHIVE_ENTRIES {
        return Err(PrayError::Integrity(format!(
            "package archive exceeds {MAX_ARCHIVE_ENTRIES} entries"
        )));
    }
    if contents.len() as u64 > MAX_ARCHIVE_ENTRY_BYTES {
        return Err(PrayError::Integrity(format!(
            "package archive entry exceeds {MAX_ARCHIVE_ENTRY_BYTES} bytes: {}",
            normalized.display()
        )));
    }
    append_archive_file(archive, &normalized, contents)
}

fn record_archive_path(
    written_paths: &mut BTreeSet<PathBuf>,
    path: &Path,
    auto_included_prayspec: &Path,
) -> PrayResult<Option<PathBuf>> {
    let normalized = normalize_package_relative_path(path)?;
    let auto_included = normalize_package_relative_path(auto_included_prayspec)?;
    if written_paths.insert(normalized.clone()) {
        return Ok(Some(normalized));
    }
    // Pack already includes the prayspec. A spec.files entry that names it is skipped once.
    if normalized == auto_included {
        return Ok(None);
    }
    Err(PrayError::Integrity(format!(
        "duplicate package archive path: {}",
        normalized.display()
    )))
}

/// Account for tar headers and padding as well as file contents before compression.
pub(crate) struct PackageEncoder {
    encoder: zstd::stream::write::Encoder<'static, Vec<u8>>,
    remaining: u64,
}

impl PackageEncoder {
    pub(crate) fn new() -> PrayResult<Self> {
        Ok(Self {
            encoder: zstd::stream::write::Encoder::new(Vec::new(), 0)?,
            remaining: MAX_ARCHIVE_TOTAL_BYTES,
        })
    }

    pub(crate) fn finish(self) -> PrayResult<Vec<u8>> {
        let bytes = self.encoder.finish()?;
        if bytes.len() as u64 > MAX_ARCHIVE_TOTAL_BYTES {
            return Err(PrayError::Integrity(format!(
                "package archive exceeds {MAX_ARCHIVE_TOTAL_BYTES} bytes"
            )));
        }
        Ok(bytes)
    }
}

impl Write for PackageEncoder {
    fn write(&mut self, data: &[u8]) -> io::Result<usize> {
        if data.len() as u64 > self.remaining {
            return Err(io::Error::other(format!(
                "package archive exceeds {MAX_ARCHIVE_TOTAL_BYTES} decompressed bytes"
            )));
        }
        let written = self.encoder.write(data)?;
        self.remaining -= written as u64;
        Ok(written)
    }

    fn flush(&mut self) -> io::Result<()> {
        self.encoder.flush()
    }
}
