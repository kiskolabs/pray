use crate::hashing::sha256_prefixed;
pub use crate::package_archive::archive_matches_prayspec;
use crate::registry::RegistryPackageVersion;
use crate::{PrayError, PrayResult};
use base64::{engine::general_purpose::STANDARD, Engine as _};
use ed25519_dalek::{Signature, Signer, SigningKey, Verifier, VerifyingKey};
use std::fs;
use std::path::Path;

pub const ED25519_SIGNATURE_PREFIX: &str = "ed25519:";
pub const SIGNING_KEY_ENV: &str = "PRAY_SIGNING_KEY";

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PackageSignatureMaterial {
    pub signature: String,
    pub signer_public_key: Option<String>,
}

/// Read a local artifact within the archive budget without following redirected paths.
pub fn read_package_artifact(root: &Path, relative: &str) -> PrayResult<Option<Vec<u8>>> {
    use crate::source_path::{read_declared_file_bounded, DeclaredRead};
    match read_declared_file_bounded(
        root,
        relative,
        "package artifact",
        crate::resource_limits::MAX_ARCHIVE_TOTAL_BYTES,
    )? {
        DeclaredRead::Missing => Ok(None),
        DeclaredRead::Bytes(bytes) => Ok(Some(bytes)),
    }
}

pub fn require_remote_integrity_fields(
    package_name: &str,
    version: &str,
    selected: &RegistryPackageVersion,
) -> PrayResult<()> {
    if selected.artifact_hash.as_deref().unwrap_or("").is_empty() {
        return Err(PrayError::Integrity(format!(
            "package {package_name} {version} is missing artifact_hash"
        )));
    }
    if selected.tree_hash.as_deref().unwrap_or("").is_empty() {
        return Err(PrayError::Integrity(format!(
            "package {package_name} {version} is missing tree_hash"
        )));
    }
    Ok(())
}

pub fn artifact_content_digest(artifact_bytes: &[u8], tree_hash: &str, signer: &str) -> String {
    let mut payload = Vec::with_capacity(artifact_bytes.len() + tree_hash.len() + signer.len() + 2);
    payload.extend_from_slice(artifact_bytes);
    payload.push(0);
    payload.extend_from_slice(tree_hash.as_bytes());
    payload.push(0);
    payload.extend_from_slice(signer.as_bytes());
    sha256_prefixed(&payload)
}

pub fn package_hash_signing_payload(artifact_hash: &str, tree_hash: &str) -> Vec<u8> {
    let mut payload = Vec::with_capacity(artifact_hash.len() + tree_hash.len() + 1);
    payload.extend_from_slice(artifact_hash.as_bytes());
    payload.push(0);
    payload.extend_from_slice(tree_hash.as_bytes());
    payload
}

pub fn sign_package_hashes(
    signing_key: &SigningKey,
    artifact_hash: &str,
    tree_hash: &str,
) -> String {
    let payload = package_hash_signing_payload(artifact_hash, tree_hash);
    let signature = signing_key.sign(&payload);
    format!(
        "{ED25519_SIGNATURE_PREFIX}{}",
        STANDARD.encode(signature.to_bytes())
    )
}

pub fn load_ed25519_signing_key(path: &Path) -> PrayResult<SigningKey> {
    let private_key_bytes = fs::read(path).map_err(|error| {
        PrayError::Unsupported(format!(
            "failed to read signing key {}: {error}",
            path.display()
        ))
    })?;
    let seed: [u8; 32] = private_key_bytes.as_slice().try_into().map_err(|_| {
        PrayError::Unsupported(format!(
            "signing key {} must be 32 raw ed25519 seed bytes",
            path.display()
        ))
    })?;
    Ok(SigningKey::from_bytes(&seed))
}

pub fn resolve_publish_signing_key(explicit: Option<&Path>) -> PrayResult<Option<SigningKey>> {
    if let Some(path) = explicit {
        return Ok(Some(load_ed25519_signing_key(path)?));
    }
    match std::env::var(SIGNING_KEY_ENV) {
        Ok(path) if !path.trim().is_empty() => {
            Ok(Some(load_ed25519_signing_key(Path::new(path.trim()))?))
        }
        _ => Ok(None),
    }
}

pub fn package_signature_for_publish(
    signing_key: Option<&SigningKey>,
    artifact_bytes: &[u8],
    artifact_hash: &str,
    tree_hash: &str,
    signing_identity: &str,
) -> PackageSignatureMaterial {
    if let Some(key) = signing_key {
        return PackageSignatureMaterial {
            signature: sign_package_hashes(key, artifact_hash, tree_hash),
            signer_public_key: Some(ssh_public_key_from_verifying_key(&key.verifying_key())),
        };
    }
    PackageSignatureMaterial {
        signature: artifact_content_digest(artifact_bytes, tree_hash, signing_identity),
        signer_public_key: None,
    }
}

pub fn verifying_key_bytes_from_ssh_public_key(public_key: &str) -> PrayResult<[u8; 32]> {
    parse_ssh_ed25519_public_key(public_key).map(|(_, bytes)| bytes)
}

const SSH_ED25519_PREFIX: &[u8] = b"\0\0\0\x0bssh-ed25519\0\0\0\x20";

pub(crate) fn parse_ssh_ed25519_public_key(public_key: &str) -> PrayResult<(&str, [u8; 32])> {
    let mut fields = public_key.split_whitespace();
    let algorithm = fields.next().ok_or_else(|| {
        PrayError::Unsupported("public key must include an algorithm".to_string())
    })?;
    if algorithm != "ssh-ed25519" {
        return Err(PrayError::Unsupported(format!(
            "unsupported public key algorithm: {algorithm}"
        )));
    }
    let key_value = fields
        .next()
        .ok_or_else(|| PrayError::Unsupported("public key must include key bytes".to_string()))?;
    let blob = STANDARD
        .decode(key_value.as_bytes())
        .map_err(|error| PrayError::Parse {
            kind: "public key",
            message: error.to_string(),
        })?;
    let bytes = blob
        .strip_prefix(SSH_ED25519_PREFIX)
        .and_then(|bytes| bytes.try_into().ok())
        .ok_or_else(|| PrayError::Parse {
            kind: "public key",
            message: "expected a 32-byte ssh-ed25519 public key".to_string(),
        })?;
    Ok((key_value, bytes))
}

pub fn ssh_public_key_from_verifying_key(verifying_key: &VerifyingKey) -> String {
    let mut blob = SSH_ED25519_PREFIX.to_vec();
    blob.extend_from_slice(verifying_key.as_bytes());
    format!("ssh-ed25519 {}", STANDARD.encode(blob))
}

pub fn verify_package_signature(
    package_name: &str,
    version: &str,
    selected: &RegistryPackageVersion,
    artifact_bytes: &[u8],
    tree_hash: &str,
) -> PrayResult<()> {
    let Some(signature) = selected.signature.as_deref() else {
        return Ok(());
    };
    if let Some(encoded) = signature.strip_prefix(ED25519_SIGNATURE_PREFIX) {
        let public_key = selected.signer_public_key.as_deref().ok_or_else(|| {
            PrayError::Integrity(format!(
                "package {package_name} {version} ed25519 signature missing signer_public_key"
            ))
        })?;
        let artifact_hash = selected.artifact_hash.as_deref().ok_or_else(|| {
            PrayError::Integrity(format!(
                "package {package_name} {version} is missing artifact_hash"
            ))
        })?;
        let key_bytes = verifying_key_bytes_from_ssh_public_key(public_key)?;
        let verifying_key =
            VerifyingKey::from_bytes(&key_bytes).map_err(|error| PrayError::Parse {
                kind: "public key",
                message: error.to_string(),
            })?;
        let signature_bytes =
            STANDARD
                .decode(encoded.as_bytes())
                .map_err(|error| PrayError::Parse {
                    kind: "signature",
                    message: error.to_string(),
                })?;
        let signature = Signature::from_slice(&signature_bytes)
            .map_err(|error| PrayError::Integrity(error.to_string()))?;
        let payload = package_hash_signing_payload(artifact_hash, tree_hash);
        verifying_key.verify(&payload, &signature).map_err(|_| {
            PrayError::Integrity(format!(
                "package signature mismatch for {package_name} {version}"
            ))
        })?;
        if let Some(claimed) = selected.signer_fingerprint.as_deref() {
            let derived = crate::ssh_identity::ssh_public_key_fingerprint(public_key)?;
            let claimed_key = crate::client_trust::normalize_key(claimed);
            let derived_key = crate::client_trust::normalize_key(&derived);
            if claimed_key != derived_key {
                return Err(PrayError::Integrity(format!(
                    "package {package_name} {version} signer_fingerprint does not match signer_public_key"
                )));
            }
        }
        return Ok(());
    }

    let signing_identity = crate::ssh_identity::package_signing_identity(
        selected.signer.as_deref(),
        selected.signer_fingerprint.as_deref(),
    )
    .ok_or_else(|| {
        PrayError::Integrity(format!(
            "package signature missing signer for {package_name} {version}"
        ))
    })?;
    let expected = artifact_content_digest(artifact_bytes, tree_hash, &signing_identity);
    if expected != signature {
        return Err(PrayError::Integrity(format!(
            "package signature mismatch for {package_name} {version}"
        )));
    }
    Ok(())
}
