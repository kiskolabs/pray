mod extract;

pub use extract::{extract_release_archive, find_staged_executable};

use crate::hashing::sha256_hex;
use crate::{PrayError, PrayResult};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ArchiveKind {
    TarGz,
    Zip,
}

pub fn verify_archive_bytes(
    bytes: &[u8],
    expected_sha256: &str,
    expected_bytes: Option<u64>,
) -> PrayResult<()> {
    if let Some(expected) = expected_bytes {
        if bytes.len() as u64 != expected {
            return Err(PrayError::Integrity(format!(
                "release archive length mismatch: got {} expected {expected}",
                bytes.len()
            )));
        }
    }
    let actual = sha256_hex(bytes);
    let expected = expected_sha256.trim().to_ascii_lowercase();
    if actual != expected {
        return Err(PrayError::Integrity(format!(
            "release archive sha256 mismatch: got {actual} expected {expected}"
        )));
    }
    Ok(())
}

pub fn parse_sha256_sidecar(text: &str) -> PrayResult<String> {
    let token = text
        .split_whitespace()
        .next()
        .ok_or_else(|| PrayError::Integrity("empty sha256 sidecar".into()))?
        .trim()
        .to_ascii_lowercase();
    if token.len() != 64 || !token.chars().all(|ch| ch.is_ascii_hexdigit()) {
        return Err(PrayError::Integrity(format!(
            "invalid sha256 sidecar digest: {token}"
        )));
    }
    Ok(token)
}
