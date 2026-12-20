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
    let mut platforms = std::collections::HashSet::new();
    for asset in &manifest.assets {
        let executable = if asset.platform.contains("windows") {
            "pray.exe"
        } else {
            "pray"
        };
        if !platforms.insert(&asset.platform)
            || !component(&asset.platform)
            || !component(&asset.file)
            || !asset.verification_files.iter().all(|file| component(file))
            || asset.executable != executable
            || !(1..=crate::resource_limits::MAX_HTTP_RESPONSE_BYTES).contains(&asset.bytes)
            || asset.sha256.len() != 64
            || !lower_hex(&asset.sha256)
        {
            return Err(PrayError::Integrity(
                "invalid or duplicate release asset".into(),
            ));
        }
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

fn component(name: &str) -> bool {
    name.starts_with(|c: char| c.is_ascii_alphanumeric())
        && name
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"._-".contains(&c))
}

fn lower_hex(value: &str) -> bool {
    value
        .bytes()
        .all(|c| c.is_ascii_hexdigit() && !c.is_ascii_uppercase())
}

pub fn check_upgrade_version(version: &str) -> PrayResult<()> {
    use semver::Version;
    let selected = Version::parse(version)
        .map_err(|_| PrayError::Integrity("invalid release version".into()))?;
    let installed = Version::parse(env!("CARGO_PKG_VERSION")).expect("Cargo package version");
    if selected.cmp_precedence(&installed).is_lt() {
        return Err(PrayError::Integrity("refusing release downgrade".into()));
    }
    Ok(())
}

pub fn verified_manifest(
    body: &str,
    signature: &str,
    key: &str,
    version: &str,
) -> PrayResult<ReleaseManifest> {
    use base64::{engine::general_purpose::STANDARD, Engine as _};
    use ed25519_dalek::{Signature, VerifyingKey};

    let invalid = || PrayError::Integrity("release publisher verification failed".into());
    let key = STANDARD.decode(key.trim()).map_err(|_| invalid())?;
    let key = VerifyingKey::from_bytes(key.as_slice().try_into().map_err(|_| invalid())?)
        .map_err(|_| invalid())?;
    let signature = STANDARD.decode(signature.trim()).map_err(|_| invalid())?;
    let signature = Signature::from_slice(&signature).map_err(|_| invalid())?;
    key.verify_strict(body.as_bytes(), &signature)
        .map_err(|_| invalid())?;
    check_upgrade_version(version)?;
    let manifest = parse_release_manifest(body)?;
    let commit = manifest.commit.as_deref().unwrap_or_default();
    if manifest.version != version || !matches!(commit.len(), 40 | 64) || !lower_hex(commit) {
        return Err(PrayError::Integrity(
            "release version or commit mismatch".into(),
        ));
    }
    Ok(manifest)
}
