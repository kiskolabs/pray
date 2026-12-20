use crate::cli_upgrade_cargo::{cargo_install_cleaned, staging_directory};
use crate::cli_upgrade_http::{http_get_bytes, http_get_text};
use pray_core::cli_upgrade::{
    check_upgrade_version, extract_release_archive, find_staged_executable,
    github_latest_release_api_url, host_executable_name, host_release_platform,
    latest_index_version, origin_archive_url, origin_index_url, origin_manifest_url,
    parse_github_release_document, parse_release_index, parse_sha256_sidecar, release_archive_kind,
    replace_executable, select_github_release_asset, select_manifest_asset, verified_manifest,
    verify_archive_bytes, verify_staged_release, UpgradeAttempt, UpgradeConfig, UpgradeMode,
};
use pray_core::{PrayError, PrayResult};
use std::env;
use std::fs;
use std::io::Write;

pub fn upgrade_command() -> PrayResult<()> {
    let config = UpgradeConfig::from_env();
    let pinned =
        config.mode != UpgradeMode::Source && env::var_os("PRAY_RELEASE_PUBLIC_KEY").is_some();
    if pinned && config.offline {
        return Err(PrayError::Integrity(
            "signed release verification requires network access".into(),
        ));
    }
    if config.uses_binary_sources() {
        match try_origin_upgrade(&config)? {
            UpgradeAttempt::Success => return Ok(()),
            UpgradeAttempt::Failed(message) => return Err(PrayError::Integrity(message)),
            UpgradeAttempt::Unavailable(message) if pinned => {
                return Err(PrayError::Integrity(message))
            }
            UpgradeAttempt::Unavailable(message) => {
                let _ = writeln!(
                    std::io::stderr(),
                    "[pray] release origin unavailable: {message}"
                );
            }
        }
        if config.release_github.is_some() {
            match try_github_upgrade(&config)? {
                UpgradeAttempt::Success => return Ok(()),
                UpgradeAttempt::Failed(message) => return Err(PrayError::Integrity(message)),
                UpgradeAttempt::Unavailable(message) => {
                    let _ = writeln!(
                        std::io::stderr(),
                        "[pray] github release unavailable: {message}"
                    );
                }
            }
        }
    }
    if config.uses_source_fallback() {
        return cargo_install_cleaned();
    }
    Err(PrayError::Unsupported(
        "pray upgrade found no binary for this platform; set PRAY_UPGRADE_SOURCE=source to build"
            .into(),
    ))
}

fn try_origin_upgrade(config: &UpgradeConfig) -> PrayResult<UpgradeAttempt> {
    let Some(platform) = host_release_platform() else {
        return Ok(UpgradeAttempt::unavailable(
            "no prebuilt archive for this platform",
        ));
    };
    let index_body = match http_get_text(
        &origin_index_url(&config.release_origin),
        Some(&config.release_origin),
    ) {
        Ok(body) => body,
        Err(error) => return Ok(UpgradeAttempt::unavailable(error.to_string())),
    };
    let index = parse_release_index(&index_body)?;
    let latest = latest_index_version(&index)
        .ok_or_else(|| PrayError::Integrity("release index has no versions".into()))?;
    check_upgrade_version(latest)?;
    let key = env::var("PRAY_RELEASE_PUBLIC_KEY").map_err(|_| {
        PrayError::Integrity("set PRAY_RELEASE_PUBLIC_KEY to verify the publisher".into())
    })?;
    let url = origin_manifest_url(&config.release_origin, latest);
    let origin = Some(config.release_origin.as_str());
    let body = http_get_text(&url, origin)?;
    let signature = http_get_text(&format!("{url}.sig"), origin)?;
    let manifest = verified_manifest(&body, &signature, &key, latest)?;
    let asset = select_manifest_asset(&manifest, Some(platform))
        .ok_or_else(|| PrayError::Integrity(format!("no asset for platform {platform}")))?;
    install_verified_archive(
        &origin_archive_url(&config.release_origin, latest, &asset.file),
        Some(config.release_origin.as_str()),
        &asset.sha256,
        asset.bytes,
        platform,
        latest,
        manifest.commit.as_deref(),
    )
}

fn try_github_upgrade(config: &UpgradeConfig) -> PrayResult<UpgradeAttempt> {
    let Some(owner_repo) = config.release_github.as_deref() else {
        return Ok(UpgradeAttempt::unavailable("github fallback disabled"));
    };
    let Some(platform) = host_release_platform() else {
        return Ok(UpgradeAttempt::unavailable(
            "no prebuilt archive for this platform",
        ));
    };
    let body = match http_get_text(&github_latest_release_api_url(owner_repo), None) {
        Ok(body) => body,
        Err(error) => return Ok(UpgradeAttempt::unavailable(error.to_string())),
    };
    let release = match parse_github_release_document(&body) {
        Ok(release) => release,
        Err(error) => return Ok(UpgradeAttempt::unavailable(error.to_string())),
    };
    let version = release
        .tag_name
        .strip_prefix('v')
        .unwrap_or(&release.tag_name);
    check_upgrade_version(version)?;
    let Some((archive, checksum)) = select_github_release_asset(&release, Some(platform)) else {
        return Ok(UpgradeAttempt::unavailable(format!(
            "no github asset for platform {platform}"
        )));
    };
    let checksum_text = match http_get_text(&checksum.browser_download_url, None) {
        Ok(text) => text,
        Err(error) => return Ok(UpgradeAttempt::Failed(error.to_string())),
    };
    let digest = match parse_sha256_sidecar(&checksum_text) {
        Ok(digest) => digest,
        Err(error) => return Ok(UpgradeAttempt::Failed(error.to_string())),
    };
    install_verified_archive(
        &archive.browser_download_url,
        None,
        &digest,
        archive.size,
        platform,
        version,
        None,
    )
}

fn install_verified_archive(
    archive_url: &str,
    expected_origin: Option<&str>,
    expected_sha256: &str,
    expected_bytes: u64,
    platform: &str,
    version: &str,
    commit: Option<&str>,
) -> PrayResult<UpgradeAttempt> {
    let bytes = http_get_bytes(archive_url, expected_origin)?;
    verify_archive_bytes(&bytes, expected_sha256, Some(expected_bytes))?;
    let staging = staging_directory("binary")?;
    let result = (|| {
        extract_release_archive(&bytes, release_archive_kind(platform), &staging)?;
        let staged = find_staged_executable(&staging, host_executable_name())?;
        verify_staged_release(&staged, platform, version, commit)?;
        let installed =
            env::current_exe().map_err(|error| PrayError::Integrity(error.to_string()))?;
        replace_executable(&installed, &staged)?;
        Ok(UpgradeAttempt::Success)
    })();
    let _ = fs::remove_dir_all(staging);
    result
}
