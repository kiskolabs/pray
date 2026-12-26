use crate::client_trust::home::effective_trust_home;
use crate::client_trust::policy::{best_rule, load_policy_or_default};
use crate::package_integrity::ED25519_SIGNATURE_PREFIX;
use crate::registry::RegistryPackageVersion;
use crate::{PrayError, PrayResult};

/// Check the declared signer and signature requirement against one policy snapshot.
/// The artifact, tree and signature still need verification on every acceptance path.
pub fn enforce_require_signed_packages(
    source_url: &str,
    package_name: &str,
    selected: &RegistryPackageVersion,
) -> PrayResult<()> {
    let home = effective_trust_home()?;
    let policy = load_policy_or_default(&home)?;
    let rule = best_rule(&policy, source_url);
    if !rule.allow {
        return Err(PrayError::Integrity(
            "registry source is blocked by trust policy".into(),
        ));
    }
    if !rule.require_signed_packages && rule.allowed_publishers.is_empty() {
        return Ok(());
    }
    let Some(signature) = selected.signature.as_deref() else {
        return Err(PrayError::Integrity(format!(
            "trust policy requires signed packages, but {package_name} {} has no signature",
            selected.version
        )));
    };
    if signature.trim().is_empty() {
        return Err(PrayError::Integrity(format!(
            "trust policy requires signed packages, but {package_name} {} has an empty signature",
            selected.version
        )));
    }
    if !signature.starts_with(ED25519_SIGNATURE_PREFIX) {
        return Err(PrayError::Integrity(format!(
            "trust policy requires signed packages, but {package_name} {} signature is not ed25519",
            selected.version
        )));
    }
    super::ssh_host::check_publisher(
        rule,
        selected
            .signer_fingerprint
            .as_deref()
            .filter(|value| crate::ssh_identity::looks_like_ssh_fingerprint(value)),
    )
}
