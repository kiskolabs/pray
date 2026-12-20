use super::ArchiveKind;
use crate::paths::normalize_package_relative_path;
use crate::resource_limits::{
    MAX_ARCHIVE_ENTRIES, MAX_ARCHIVE_ENTRY_BYTES, MAX_ARCHIVE_TOTAL_BYTES,
};
use crate::{PrayError, PrayResult};
use flate2::read::GzDecoder;
use std::collections::BTreeSet;
use std::fs;
use std::io::{Cursor, Read};
use std::path::{Path, PathBuf};

pub fn extract_release_archive(
    bytes: &[u8],
    kind: ArchiveKind,
    output_directory: &Path,
) -> PrayResult<()> {
    match kind {
        ArchiveKind::TarGz => extract_tar_gz(bytes, output_directory),
        ArchiveKind::Zip => extract_zip(bytes, output_directory),
    }
}

pub fn find_staged_executable(root: &Path, executable_name: &str) -> PrayResult<PathBuf> {
    if !matches!(executable_name, "pray" | "pray.exe") {
        return Err(PrayError::Integrity(
            "invalid release executable name".into(),
        ));
    }
    let mut matches = Vec::new();
    collect_named_files(root, executable_name, &mut matches)?;
    match matches.as_slice() {
        [only] => Ok(only.clone()),
        [] => Err(PrayError::Integrity(format!(
            "release archive missing executable {executable_name}"
        ))),
        _ => Err(PrayError::Integrity(format!(
            "release archive has multiple {executable_name} entries"
        ))),
    }
}

fn collect_named_files(root: &Path, name: &str, matches: &mut Vec<PathBuf>) -> PrayResult<()> {
    for entry in fs::read_dir(root)? {
        let entry = entry?;
        let path = entry.path();
        let kind = entry.file_type()?;
        if kind.is_dir() {
            collect_named_files(&path, name, matches)?;
            continue;
        }
        if kind.is_file() && entry.file_name().to_string_lossy() == name {
            matches.push(path);
        }
    }
    Ok(())
}

fn extract_tar_gz(bytes: &[u8], output_directory: &Path) -> PrayResult<()> {
    enforce_compressed_budget(bytes)?;
    let decoder = GzDecoder::new(Cursor::new(bytes));
    let mut archive = tar::Archive::new(decoder);
    let mut written = BTreeSet::new();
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
        if !entry_type.is_file() {
            return Err(PrayError::Integrity(
                "unsupported release archive entry type".into(),
            ));
        }
        entry_count += 1;
        if entry_count > MAX_ARCHIVE_ENTRIES {
            return Err(PrayError::Integrity(format!(
                "release archive exceeds {MAX_ARCHIVE_ENTRIES} entries"
            )));
        }
        let path = entry
            .path()
            .map_err(|error| PrayError::Integrity(error.to_string()))?
            .into_owned();
        let path = normalize_package_relative_path(&path)?;
        if !written.insert(path.clone()) {
            return Err(PrayError::Integrity(format!(
                "duplicate release archive path: {}",
                path.display()
            )));
        }
        let size = entry.header().size().unwrap_or(0);
        enforce_entry_budget(size, &mut total_bytes, &path)?;
        write_entry_file(output_directory, &path, &mut entry)?;
    }
    Ok(())
}

fn extract_zip(bytes: &[u8], output_directory: &Path) -> PrayResult<()> {
    enforce_compressed_budget(bytes)?;
    let mut archive = zip::ZipArchive::new(Cursor::new(bytes))
        .map_err(|error| PrayError::Integrity(error.to_string()))?;
    let mut written = BTreeSet::new();
    let mut total_bytes = 0u64;
    let mut entry_count = 0usize;
    for index in 0..archive.len() {
        let mut entry = archive
            .by_index(index)
            .map_err(|error| PrayError::Integrity(error.to_string()))?;
        if entry.is_dir() {
            continue;
        }
        entry_count += 1;
        if entry_count > MAX_ARCHIVE_ENTRIES {
            return Err(PrayError::Integrity(format!(
                "release archive exceeds {MAX_ARCHIVE_ENTRIES} entries"
            )));
        }
        let name = entry
            .enclosed_name()
            .ok_or_else(|| PrayError::Integrity("release archive path escapes staging".into()))?;
        let path = normalize_package_relative_path(&name)?;
        if !written.insert(path.clone()) {
            return Err(PrayError::Integrity(format!(
                "duplicate release archive path: {}",
                path.display()
            )));
        }
        let size = entry.size();
        enforce_entry_budget(size, &mut total_bytes, &path)?;
        write_entry_file(output_directory, &path, &mut entry)?;
    }
    Ok(())
}

fn enforce_compressed_budget(bytes: &[u8]) -> PrayResult<()> {
    if bytes.len() as u64 > MAX_ARCHIVE_TOTAL_BYTES {
        return Err(PrayError::Integrity(format!(
            "release archive exceeds {MAX_ARCHIVE_TOTAL_BYTES} bytes"
        )));
    }
    Ok(())
}

fn enforce_entry_budget(size: u64, total_bytes: &mut u64, path: &Path) -> PrayResult<()> {
    if size > MAX_ARCHIVE_ENTRY_BYTES {
        return Err(PrayError::Integrity(format!(
            "release archive entry exceeds {MAX_ARCHIVE_ENTRY_BYTES} bytes: {}",
            path.display()
        )));
    }
    *total_bytes = total_bytes.saturating_add(size);
    if *total_bytes > MAX_ARCHIVE_TOTAL_BYTES {
        return Err(PrayError::Integrity(format!(
            "release archive exceeds {MAX_ARCHIVE_TOTAL_BYTES} decompressed bytes"
        )));
    }
    Ok(())
}

fn write_entry_file(
    output_directory: &Path,
    path: &Path,
    reader: &mut impl Read,
) -> PrayResult<()> {
    let destination = output_directory.join(path);
    if let Some(parent) = destination.parent() {
        fs::create_dir_all(parent)?;
    }
    let mut destination_file = fs::File::create(&destination)?;
    let copied = std::io::copy(
        &mut reader.take(MAX_ARCHIVE_ENTRY_BYTES.saturating_add(1)),
        &mut destination_file,
    )
    .map_err(|error| PrayError::Integrity(error.to_string()))?;
    if copied > MAX_ARCHIVE_ENTRY_BYTES {
        return Err(PrayError::Integrity(format!(
            "release archive entry exceeds {MAX_ARCHIVE_ENTRY_BYTES} bytes: {}",
            path.display()
        )));
    }
    Ok(())
}
