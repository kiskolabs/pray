use std::path::Path;

use super::git::trust_git_output;
use super::policy::normalize_key;

#[derive(Debug, Clone)]
pub(super) struct CommitAssessment {
    commit: String,
    short_commit: String,
    author_name: String,
    author_email: String,
    authored_at: String,
    subject: String,
    pub(super) signature_status: String,
    signature_signer: String,
    signature_key: String,
    signature_fingerprint: String,
}

pub(super) fn print_commit_assessment(
    source_url: &str,
    repository: &Path,
    global_scope: bool,
    assessment: Option<&CommitAssessment>,
    proposed_keys: Option<&[String]>,
) {
    eprintln!("[pray][trust] source: {source_url:?}");
    eprintln!("[pray][trust] repo: {}", repository.display());
    eprintln!(
        "[pray][trust] policy scope: {}",
        if global_scope {
            "<default/global>"
        } else {
            "<source-specific>"
        }
    );
    if let Some(assessment) = assessment {
        eprintln!(
            "[pray][trust] commit: {} ({})",
            assessment.short_commit,
            if assessment.commit.is_empty() {
                "-"
            } else {
                &assessment.commit
            }
        );
        eprintln!(
            "[pray][trust] author: {:?} <{:?}>",
            assessment.author_name, assessment.author_email
        );
        eprintln!("[pray][trust] date: {}", assessment.authored_at);
        eprintln!("[pray][trust] subject: {:?}", assessment.subject);
        if !assessment.signature_status.is_empty() {
            eprintln!(
                "[pray][trust] signature: {} ({})",
                signature_status_human(&assessment.signature_status),
                assessment.signature_status
            );
        } else if proposed_keys.is_none() {
            eprintln!("[pray][trust] signature: unknown");
        }
        if !assessment.signature_signer.is_empty() {
            eprintln!("[pray][trust] signer: {:?}", assessment.signature_signer);
        }
        if !assessment.signature_key.is_empty() {
            eprintln!("[pray][trust] signer key id: {}", assessment.signature_key);
        }
        if !assessment.signature_fingerprint.is_empty() {
            eprintln!(
                "[pray][trust] signer fingerprint: {}",
                assessment.signature_fingerprint
            );
        }
    } else if proposed_keys.is_none() {
        eprintln!("[pray][trust] unable to read commit signing metadata");
    }
    if let Some(proposed_keys) = proposed_keys {
        eprintln!("[pray][trust] proposed keys:");
        for key in proposed_keys {
            eprintln!("[pray][trust]   - {key}");
        }
    }
}

pub(super) fn commit_assessment(
    home: &Path,
    source_url: &str,
    repository: &Path,
    revision: &str,
) -> Option<CommitAssessment> {
    let format = "%H%n%h%n%an%n%ae%n%aI%n%s%n%G?%n%GS%n%GK%n%GF";
    let raw = trust_git_output(
        home,
        source_url,
        repository,
        &[
            "--no-replace-objects",
            "log",
            "-1",
            "--no-show-signature",
            &format!("--format={format}"),
            "--end-of-options",
            revision,
            "--",
        ],
    )
    .ok()?;
    let mut lines = raw.lines();
    Some(CommitAssessment {
        commit: lines.next().unwrap_or_default().to_string(),
        short_commit: lines.next().unwrap_or_default().to_string(),
        author_name: lines.next().unwrap_or_default().to_string(),
        author_email: lines.next().unwrap_or_default().to_string(),
        authored_at: lines.next().unwrap_or_default().to_string(),
        subject: lines.next().unwrap_or_default().to_string(),
        signature_status: lines.next().unwrap_or_default().to_string(),
        signature_signer: lines.next().unwrap_or_default().to_string(),
        signature_key: lines.next().unwrap_or_default().to_string(),
        signature_fingerprint: lines.next().unwrap_or_default().to_string(),
    })
}

pub(super) fn signing_keys(assessment: &CommitAssessment) -> Vec<String> {
    if !matches!(assessment.signature_status.as_str(), "G" | "U") {
        return Vec::new();
    }
    let mut keys = Vec::new();
    for key in [&assessment.signature_fingerprint, &assessment.signature_key] {
        let key = normalize_key(key);
        if !key.is_empty() && !keys.contains(&key) {
            keys.push(key);
        }
    }
    keys
}

fn signature_status_human(code: &str) -> &'static str {
    match code {
        "G" => "good signature",
        "U" => "good signature (untrusted key)",
        "B" => "bad signature",
        "N" => "no signature",
        "E" => "signature verification error",
        _ => "unknown signature state",
    }
}
