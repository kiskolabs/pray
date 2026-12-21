use crate::materialize::archive_prayspec_bytes;
use crate::torrent_manifest_path;
use pray_core::distribution::RegistryDistributionSettings;
use pray_core::hashing::sha256_prefixed;
use pray_core::package_integrity::{
    archive_matches_prayspec, read_package_artifact, verify_package_signature,
};
use pray_core::registry::RegistryPackageVersion;
use pray_core::resolve::ResolvedPackage;
use std::path::Path;

pub(crate) fn stored_package_artifact(
    root: &Path,
    artifact_path: &str,
    package: &ResolvedPackage,
    existing: &RegistryPackageVersion,
    distribution: &RegistryDistributionSettings,
) -> Option<Vec<u8>> {
    if existing.artifact != artifact_path
        || existing.tree_hash.as_deref() != Some(package.tree_hash.as_str())
    {
        return None;
    }
    let artifact_bytes = read_package_artifact(root, artifact_path).ok()??;
    let artifact_hash = sha256_prefixed(&artifact_bytes);
    let descriptor_ok =
        !distribution.allows_torrent() || root.join(torrent_manifest_path(artifact_path)).is_file();
    (existing.artifact_hash.as_deref() == Some(artifact_hash.as_str())
        && stored_prayspec_matches(&artifact_bytes, package)
        && descriptor_ok)
        .then_some(artifact_bytes)
}

/// A stored row is current when its own recorded signature still authenticates the
/// stored artifact. The check deliberately ignores who is publishing now: a row signed
/// by another publisher is still a valid attestation of identical bytes, and rewriting it
/// would restate authorship without republishing anything. An unsigned row is treated as
/// not current so that publish repairs it.
pub(crate) fn stored_publish_matches(
    artifact_bytes: &[u8],
    package: &ResolvedPackage,
    existing: &RegistryPackageVersion,
) -> bool {
    existing.signature.is_some()
        && verify_package_signature(
            &package.declaration.name,
            &existing.version,
            existing,
            artifact_bytes,
            &package.tree_hash,
        )
        .is_ok()
}

pub(crate) fn stored_prayspec_matches(artifact_bytes: &[u8], package: &ResolvedPackage) -> bool {
    let Ok((current_path, current_bytes)) = archive_prayspec_bytes(package) else {
        return false;
    };
    let Some(current_name) = current_path.file_name() else {
        return false;
    };
    archive_matches_prayspec(artifact_bytes, Path::new(current_name), current_bytes)
}
