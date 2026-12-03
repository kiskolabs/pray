use std::io::{IsTerminal, Write};
use std::path::Path;

use crate::terminal::no_input_requested;
use crate::{PrayError, PrayResult};

use super::assessment::{commit_assessment, print_commit_assessment, signing_keys};
use super::enforce::env_truthy;
use super::policy::{
    append_missing_keys, best_rule, load_policy_or_default, missing_signing_keys, normalize_key,
    save_policy, ClientTrustPolicy, ClientTrustRule,
};

pub fn prompt_import_signing_keys_for_source(
    home: &Path,
    source_url: &str,
    repository: &Path,
    global_scope: bool,
) -> PrayResult<()> {
    prompt_import_signing_keys_for_revision(home, source_url, repository, "HEAD", global_scope)
}

pub(crate) fn prompt_import_signing_keys_for_revision(
    home: &Path,
    source_url: &str,
    repository: &Path,
    revision: &str,
    global_scope: bool,
) -> PrayResult<()> {
    let policy = load_policy_or_default(home)?;
    let effective = allowed_source_rule(&policy, source_url)?;
    let rule = if global_scope {
        &policy.default
    } else {
        effective
    };
    let assessment = commit_assessment(home, source_url, repository, revision);
    let keys = assessment.as_ref().map(signing_keys).unwrap_or_default();
    if keys.is_empty() {
        eprintln!(
            "[pray][trust] no signer key/fingerprint found at {revision} (nothing to import)"
        );
        return Ok(());
    }
    let missing = missing_signing_keys(rule, &keys);
    if missing.is_empty() {
        eprintln!("[pray][trust] signer key already trusted for {source_url}");
        return Ok(());
    }

    if no_input_requested() {
        return Err(PrayError::Usage(format!(
            "--trust requires interactive consent; remove --no-input or run in a terminal for {source_url}"
        )));
    }

    if !std::io::stdin().is_terminal() || !std::io::stderr().is_terminal() {
        return Err(PrayError::Unsupported(format!(
            "--trust requires an interactive terminal to confirm signer key import for {source_url}"
        )));
    }

    print_commit_assessment(
        source_url,
        repository,
        global_scope,
        assessment.as_ref(),
        Some(&missing),
    );
    let mut stderr = std::io::stderr();
    write!(
        stderr,
        "[pray][trust] add these keys to trust policy? [y/N]: "
    )?;
    stderr.flush()?;

    if !confirmed_yes()? {
        eprintln!("[pray][trust] declined key import for {source_url}");
        return Ok(());
    }

    let mut policy = load_policy_or_default(home)?;
    let effective = allowed_source_rule(&policy, source_url)?;
    let rule = if global_scope {
        &mut policy.default
    } else if let Some(position) = policy
        .rules
        .iter()
        .position(|rule| rule.match_prefix.as_deref() == Some(source_url))
    {
        &mut policy.rules[position]
    } else {
        policy.rules.push(ClientTrustRule {
            match_prefix: Some(source_url.to_string()),
            ..effective.clone()
        });
        policy.rules.last_mut().expect("rule just pushed")
    };
    let added = append_missing_keys(rule, &missing);
    if added > 0 {
        save_policy(home, &policy)?;
        eprintln!("[pray][trust] imported {added} key(s) for {source_url}");
    }
    Ok(())
}

fn allowed_source_rule<'a>(
    policy: &'a ClientTrustPolicy,
    source_url: &str,
) -> PrayResult<&'a ClientTrustRule> {
    let rule = best_rule(policy, source_url);
    if !rule.allow {
        return Err(PrayError::Integrity(format!(
            "source is blocked by trust policy: {source_url}"
        )));
    }
    Ok(rule)
}

pub fn prompt_untrusted_source_consent(
    home: &Path,
    source_url: &str,
    repository: &Path,
) -> PrayResult<()> {
    prompt_untrusted_source_consent_for_revision(home, source_url, repository, "HEAD")
}

pub(super) fn prompt_untrusted_source_consent_for_revision(
    home: &Path,
    source_url: &str,
    repository: &Path,
    revision: &str,
) -> PrayResult<()> {
    let policy = load_policy_or_default(home)?;
    let rule = best_rule(&policy, source_url);
    if !rule.allow {
        return Ok(());
    }

    let assessment = commit_assessment(home, source_url, repository, revision);
    let signature_status = assessment
        .as_ref()
        .map(|value| value.signature_status.as_str())
        .unwrap_or_default();
    let good_signature = signature_status == "G";
    let trusted_signer = assessment.as_ref().is_some_and(|assessment| {
        let keys = signing_keys(assessment);
        rule.allowed_signing_keys
            .iter()
            .any(|key| keys.contains(&normalize_key(key)))
    });
    if good_signature || trusted_signer {
        return Ok(());
    }

    if env_truthy("PRAY_TRUST_ASSUME_YES") {
        eprintln!(
            "[pray][trust] auto-consent enabled via PRAY_TRUST_ASSUME_YES for untrusted source {source_url}"
        );
        return Ok(());
    }

    if no_input_requested() {
        return Err(PrayError::Usage(format!(
            "untrusted source requires interactive consent; remove --no-input to continue with {source_url}"
        )));
    }

    if !std::io::stdin().is_terminal() || !std::io::stderr().is_terminal() {
        return Err(PrayError::Integrity(format!(
            "untrusted source requires interactive consent (no verified signature/trusted signer): {source_url}"
        )));
    }

    eprintln!("[pray][trust] untrusted source assessment");
    print_commit_assessment(source_url, repository, false, assessment.as_ref(), None);
    eprintln!(
        "[pray][trust] reason: source has no verified-good signature and signer is not trusted in policy"
    );

    let mut stderr = std::io::stderr();
    write!(
        stderr,
        "[pray][trust] continue with this untrusted source? [y/N]: "
    )?;
    stderr.flush()?;

    if !confirmed_yes()? {
        return Err(PrayError::Integrity(format!(
            "installation aborted by user for untrusted source {source_url}"
        )));
    }
    Ok(())
}

fn confirmed_yes() -> PrayResult<bool> {
    let mut input = String::new();
    std::io::stdin().read_line(&mut input)?;
    Ok(matches!(
        input.trim().to_ascii_lowercase().as_str(),
        "y" | "yes"
    ))
}
