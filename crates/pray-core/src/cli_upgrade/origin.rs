use super::platform::host_release_platform;
use crate::{PrayError, PrayResult};
use serde::Deserialize;

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ReleaseIndex {
    pub format: u32,
    pub releases: Vec<ReleaseIndexEntry>,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ReleaseIndexEntry {
    pub version: String,
    #[serde(default)]
    pub published_at: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ReleaseManifest {
    pub format: u32,
    pub version: String,
    #[serde(default)]
    pub commit: Option<String>,
    pub assets: Vec<ReleaseAsset>,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ReleaseAsset {
    pub platform: String,
    pub file: String,
    pub bytes: u64,
    pub sha256: String,
    pub executable: String,
    #[serde(default)]
    pub verification_files: Vec<String>,
}

pub fn origin_index_url(origin: &str) -> String {
    format!("{}/releases/index.json", origin.trim_end_matches('/'))
}

pub fn origin_manifest_url(origin: &str, version: &str) -> String {
    format!(
        "{}/releases/v{}/manifest.json",
        origin.trim_end_matches('/'),
        version.trim().trim_start_matches(['v', 'V'])
    )
}

pub fn origin_archive_url(origin: &str, version: &str, file: &str) -> String {
    format!(
        "{}/releases/v{}/{}",
        origin.trim_end_matches('/'),
        version.trim().trim_start_matches(['v', 'V']),
        file
    )
}

pub fn parse_release_index(body: &str) -> PrayResult<ReleaseIndex> {
    let index: ReleaseIndex = serde_json::from_str(body).map_err(|error| PrayError::Parse {
        kind: "release-index",
        message: error.to_string(),
    })?;
    if index.format != 1 {
        return Err(PrayError::Parse {
            kind: "release-index",
            message: format!("unsupported format {}", index.format),
        });
    }
    Ok(index)
}

pub fn parse_release_manifest(body: &str) -> PrayResult<ReleaseManifest> {
    let manifest: ReleaseManifest =
        serde_json::from_str(body).map_err(|error| PrayError::Parse {
            kind: "release-manifest",
            message: error.to_string(),
        })?;
    if manifest.format != 1 {
        return Err(PrayError::Parse {
            kind: "release-manifest",
            message: format!("unsupported format {}", manifest.format),
        });
    }
    Ok(manifest)
}

pub fn select_manifest_asset<'a>(
    manifest: &'a ReleaseManifest,
    platform: Option<&str>,
) -> Option<&'a ReleaseAsset> {
    let resolved = match platform {
        Some(value) => value,
        None => host_release_platform()?,
    };
    manifest
        .assets
        .iter()
        .find(|asset| asset.platform == resolved)
}

pub fn latest_index_version(index: &ReleaseIndex) -> Option<&str> {
    index.releases.first().map(|entry| entry.version.as_str())
}
