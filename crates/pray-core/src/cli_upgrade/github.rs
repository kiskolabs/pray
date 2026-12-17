use super::platform::{archive_extension, host_release_platform, release_archive_kind};
use crate::{PrayError, PrayResult};
use serde::Deserialize;

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct GitHubReleaseDocument {
    pub tag_name: String,
    #[serde(default)]
    pub assets: Vec<GitHubReleaseAsset>,
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct GitHubReleaseAsset {
    pub name: String,
    pub size: u64,
    pub browser_download_url: String,
}

pub fn github_latest_release_api_url(owner_repo: &str) -> String {
    format!(
        "https://api.github.com/repos/{}/releases/latest",
        owner_repo.trim().trim_start_matches('/')
    )
}

pub fn github_asset_names(version: &str, platform: &str) -> (String, String) {
    let version = version.trim().trim_start_matches(['v', 'V']);
    let extension = archive_extension(release_archive_kind(platform));
    let archive = format!("pray-{version}-{platform}.{extension}");
    let checksum = format!("{archive}.sha256");
    (archive, checksum)
}

pub fn parse_github_release_document(body: &str) -> PrayResult<GitHubReleaseDocument> {
    serde_json::from_str(body).map_err(|error| PrayError::Parse {
        kind: "github-release",
        message: error.to_string(),
    })
}

pub fn select_github_release_asset<'a>(
    release: &'a GitHubReleaseDocument,
    platform: Option<&str>,
) -> Option<(&'a GitHubReleaseAsset, &'a GitHubReleaseAsset)> {
    let resolved = match platform {
        Some(value) => value,
        None => host_release_platform()?,
    };
    let version = release.tag_name.trim().trim_start_matches(['v', 'V']);
    let (archive_name, checksum_name) = github_asset_names(version, resolved);
    let archive = release
        .assets
        .iter()
        .find(|asset| asset.name == archive_name)?;
    let checksum = release
        .assets
        .iter()
        .find(|asset| asset.name == checksum_name)?;
    Some((archive, checksum))
}
