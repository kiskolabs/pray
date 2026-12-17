use crate::cli_upgrade_cargo::{cargo_install_cleaned, staging_directory};
use crate::cli_upgrade_http::{http_get_bytes, http_get_text};
use pray_core::cli_upgrade::{
    extract_release_archive, find_staged_executable, github_latest_release_api_url,
    host_executable_name, host_release_platform, latest_index_version, origin_archive_url,
    origin_index_url, origin_manifest_url, parse_github_release_document, parse_release_index,
    parse_release_manifest, parse_sha256_sidecar, release_archive_kind, replace_executable,
    select_github_release_asset, select_manifest_asset, verify_archive_bytes, ArchiveKind,
    UpgradeAttempt, UpgradeConfig,
};
use pray_core::{PrayError, PrayResult};
use std::env;
use std::fs;

pub fn upgrade_command() -> PrayResult<()> {
    let config = UpgradeConfig::from_env();
    if config.uses_binary_sources() {
        match try_origin_upgrade(&config)? {
            UpgradeAttempt::Success => return Ok(()),
            UpgradeAttempt::Failed(message) => return Err(PrayError::Integrity(message)),
            UpgradeAttempt::Unavailable(message) => {
                eprintln!("[pray] release origin unavailable: {message}");
            }
        }
        if config.release_github.is_some() {
            match try_github_upgrade(&config)? {
                UpgradeAttempt::Success => return Ok(()),
                UpgradeAttempt::Failed(message) => return Err(PrayError::Integrity(message)),
                UpgradeAttempt::Unavailable(message) => {
                    eprintln!("[pray] github release unavailable: {message}");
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
    let index = match parse_release_index(&index_body) {
        Ok(index) => index,
        Err(error) => return Ok(UpgradeAttempt::unavailable(error.to_string())),
    };
    let Some(latest) = latest_index_version(&index) else {
        return Ok(UpgradeAttempt::unavailable("release index has no versions"));
    };
    let manifest_body = match http_get_text(
        &origin_manifest_url(&config.release_origin, latest),
        Some(&config.release_origin),
    ) {
        Ok(body) => body,
        Err(error) => return Ok(UpgradeAttempt::unavailable(error.to_string())),
    };
    let manifest = match parse_release_manifest(&manifest_body) {
        Ok(manifest) => manifest,
        Err(error) => return Ok(UpgradeAttempt::unavailable(error.to_string())),
    };
    let Some(asset) = select_manifest_asset(&manifest, Some(platform)) else {
        return Ok(UpgradeAttempt::unavailable(format!(
            "no asset for platform {platform}"
        )));
    };
    install_verified_archive(
        &origin_archive_url(&config.release_origin, latest, &asset.file),
        Some(config.release_origin.as_str()),
        &asset.sha256,
        Some(asset.bytes),
        release_archive_kind(platform),
        &asset.executable,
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
        Some(archive.size),
        release_archive_kind(platform),
        host_executable_name(),
    )
}

fn install_verified_archive(
    archive_url: &str,
    expected_origin: Option<&str>,
    expected_sha256: &str,
    expected_bytes: Option<u64>,
    kind: ArchiveKind,
    executable_name: &str,
) -> PrayResult<UpgradeAttempt> {
    let staging = staging_directory("binary")?;
    let cleanup = || {
        let _ = fs::remove_dir_all(&staging);
    };
    let bytes = match http_get_bytes(archive_url, expected_origin) {
        Ok(bytes) => bytes,
        Err(error) => {
            cleanup();
            return Ok(UpgradeAttempt::unavailable(error.to_string()));
        }
    };
    if let Err(error) = verify_archive_bytes(&bytes, expected_sha256, expected_bytes) {
        cleanup();
        return Ok(UpgradeAttempt::Failed(error.to_string()));
    }
    if let Err(error) = extract_release_archive(&bytes, kind, &staging) {
        cleanup();
        return Ok(UpgradeAttempt::Failed(error.to_string()));
    }
    let staged = match find_staged_executable(&staging, executable_name) {
        Ok(path) => path,
        Err(error) => {
            cleanup();
            return Ok(UpgradeAttempt::Failed(error.to_string()));
        }
    };
    let installed = match env::current_exe() {
        Ok(path) => path,
        Err(error) => {
            cleanup();
            return Ok(UpgradeAttempt::Failed(error.to_string()));
        }
    };
    if let Err(error) = replace_executable(&installed, &staged) {
        cleanup();
        return Ok(UpgradeAttempt::Failed(error.to_string()));
    }
    cleanup();
    Ok(UpgradeAttempt::Success)
}
