mod archive;
mod config;
mod github;
mod origin;
mod platform;
mod replace;

pub use archive::{
    extract_release_archive, find_staged_executable, parse_sha256_sidecar, verify_archive_bytes,
    ArchiveKind,
};
pub use config::{
    UpgradeConfig, UpgradeMode, DEFAULT_RELEASE_GITHUB, DEFAULT_RELEASE_ORIGIN, ENV_RELEASE_GITHUB,
    ENV_RELEASE_ORIGIN, ENV_UPGRADE_SOURCE,
};
pub use github::{
    github_asset_names, github_latest_release_api_url, parse_github_release_document,
    select_github_release_asset, GitHubReleaseAsset, GitHubReleaseDocument,
};
pub use origin::{
    check_upgrade_version, latest_index_version, origin_archive_url, origin_index_url,
    origin_manifest_url, parse_release_index, parse_release_manifest, select_manifest_asset,
    verified_manifest, ReleaseAsset, ReleaseIndex, ReleaseManifest,
};
pub use platform::{
    archive_extension, host_executable_name, host_release_platform, release_archive_kind,
    verify_staged_release,
};
pub use replace::replace_executable;

#[cfg(test)]
mod tests;

use crate::client_trust::env_truthy;
use crate::{PrayError, PrayResult};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum UpgradeAttempt {
    Success,
    Unavailable(String),
    Failed(String),
}

impl UpgradeAttempt {
    pub fn unavailable(message: impl Into<String>) -> Self {
        Self::Unavailable(message.into())
    }

    pub fn failed(message: impl Into<String>) -> Self {
        Self::Failed(message.into())
    }
}

pub fn upgrade_offline() -> bool {
    env_truthy("PRAY_OFFLINE")
}

pub fn same_https_origin(base: &str, candidate: &str) -> bool {
    match (https_origin_key(base), https_origin_key(candidate)) {
        (Some(left), Some(right)) => left == right,
        _ => false,
    }
}

fn https_origin_key(url: &str) -> Option<String> {
    let url = url.trim();
    let rest = url.strip_prefix("https://")?;
    let host_port = rest.split('/').next()?.to_ascii_lowercase();
    if host_port.is_empty() {
        return None;
    }
    Some(host_port)
}

pub fn require_https_url(url: &str) -> PrayResult<()> {
    if url.trim().starts_with("https://") {
        return Ok(());
    }
    Err(PrayError::Integrity(format!(
        "release download must use https: {url}"
    )))
}
