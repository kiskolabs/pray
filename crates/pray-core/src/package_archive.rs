use crate::paths::normalize_package_relative_path;
use crate::resource_limits::{
    MAX_ARCHIVE_ENTRIES, MAX_ARCHIVE_ENTRY_BYTES, MAX_ARCHIVE_TOTAL_BYTES,
};
use crate::{PrayError, PrayResult};
use std::collections::BTreeSet;
use std::fs;
use std::io::Read;
use std::path::Path;

pub(crate) fn unpack_praypkg(artifact_bytes: &[u8], output_directory: &Path) -> PrayResult<()> {
    visit_files(artifact_bytes, |path, input| {
        let destination = output_directory.join(path);
        if let Some(parent) = destination.parent() {
            fs::create_dir_all(parent)?;
        }
        let mut file = fs::File::create_new(destination)?;
        Ok(std::io::copy(input, &mut file)?)
    })
}

/// Check the entire archive, including entries and frames after the requested specification.
pub fn archive_matches_prayspec(artifact_bytes: &[u8], name: &Path, expected: &[u8]) -> bool {
    let mut matched = false;
    let valid = visit_files(artifact_bytes, |path, input| {
        if path != name {
            return Ok(std::io::copy(input, &mut std::io::sink())?);
        }
        let mut bytes = Vec::new();
        let copied = input.read_to_end(&mut bytes)?;
        matched = bytes == expected;
        Ok(copied as u64)
    });
    valid.is_ok() && matched
}

// tar permits a bare EOF in place of its zero block. Package archives require the marker.
struct TarInput<R>(R);

impl<R: Read> Read for TarInput<R> {
    fn read(&mut self, buffer: &mut [u8]) -> std::io::Result<usize> {
        let count = self.0.read(buffer)?;
        if count == 0 && !buffer.is_empty() {
            return Err(std::io::Error::new(
                std::io::ErrorKind::UnexpectedEof,
                "package archive is missing its end marker",
            ));
        }
        Ok(count)
    }
}

fn visit_files(
    artifact_bytes: &[u8],
    mut visit: impl FnMut(&Path, &mut dyn Read) -> PrayResult<u64>,
) -> PrayResult<()> {
    if artifact_bytes.len() as u64 > MAX_ARCHIVE_TOTAL_BYTES {
        return Err(PrayError::Integrity(format!(
            "package archive exceeds {MAX_ARCHIVE_TOTAL_BYTES} bytes"
        )));
    }
    let cursor = std::io::Cursor::new(artifact_bytes);
    let decoder = zstd::stream::read::Decoder::new(cursor)
        .map_err(|error| PrayError::Integrity(error.to_string()))?;
    let mut archive = tar::Archive::new(TarInput(decoder.take(MAX_ARCHIVE_TOTAL_BYTES + 1)));
    let mut written_paths = BTreeSet::new();
    let mut total_bytes = 0u64;
    let mut entry_count = 0usize;

    for entry in archive
        .entries()
        .map_err(|error| PrayError::Integrity(error.to_string()))?
    {
        let mut entry = entry.map_err(|error| PrayError::Integrity(error.to_string()))?;
        let entry_type = entry.header().entry_type();
        if entry_type.is_dir() {
            continue;
        }
        if entry_type.is_symlink() || entry_type.is_hard_link() || !entry_type.is_file() {
            return Err(PrayError::Integrity(
                "unsupported package archive entry type".to_string(),
            ));
        }
        if let Some(fields) = entry.pax_extensions()? {
            for field in fields {
                let field = field.map_err(|error| PrayError::Integrity(error.to_string()))?;
                if field.key_bytes().starts_with(b"GNU.sparse.") {
                    return Err(PrayError::Integrity(
                        "unsupported sparse package entry".into(),
                    ));
                }
            }
        }
        entry_count += 1;
        if entry_count > MAX_ARCHIVE_ENTRIES {
            return Err(PrayError::Integrity(format!(
                "package archive exceeds {MAX_ARCHIVE_ENTRIES} entries"
            )));
        }
        let path = entry
            .path()
            .map_err(|error| PrayError::Integrity(error.to_string()))?
            .into_owned();
        let path = normalize_package_relative_path(&path)?;
        if !written_paths.insert(path.clone()) {
            return Err(PrayError::Integrity(format!(
                "duplicate package archive path: {}",
                path.display()
            )));
        }
        let size = entry.size();
        if size > MAX_ARCHIVE_ENTRY_BYTES {
            return Err(PrayError::Integrity(format!(
                "package archive entry exceeds {MAX_ARCHIVE_ENTRY_BYTES} bytes: {}",
                path.display()
            )));
        }
        total_bytes = total_bytes.saturating_add(size);
        if total_bytes > MAX_ARCHIVE_TOTAL_BYTES {
            return Err(PrayError::Integrity(format!(
                "package archive exceeds {MAX_ARCHIVE_TOTAL_BYTES} decompressed bytes"
            )));
        }
        let copied = visit(&path, &mut (&mut entry).take(MAX_ARCHIVE_ENTRY_BYTES + 1))?;
        if copied != size {
            return Err(PrayError::Integrity(format!(
                "package archive entry size mismatch: {}",
                path.display()
            )));
        }
    }
    // Tar stops at its first end marker. Include padding and later frames in the same budget.
    let mut remaining = archive.into_inner().0;
    std::io::copy(&mut remaining, &mut std::io::sink())
        .map_err(|error| PrayError::Integrity(error.to_string()))?;
    if remaining.limit() == 0 {
        return Err(PrayError::Integrity(format!(
            "package archive exceeds {MAX_ARCHIVE_TOTAL_BYTES} decompressed bytes"
        )));
    }
    Ok(())
}

#[cfg(test)]
#[path = "package_archive_tests.rs"]
mod tests;
