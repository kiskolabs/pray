use crate::literal::{find_top_level, parse_literal, split_top_level, LiteralValue};
use crate::{PrayError, PrayResult};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;
use std::path::Path;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct GitUpstream {
    pub url: String,
    pub path: String,
    pub into: String,
    pub pin: GitPin,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub enum GitPin {
    Branch(String),
    Tag(String),
    Commit(String),
}

impl GitPin {
    pub(crate) fn declaration(&self) -> (&'static str, &str) {
        match self {
            Self::Branch(value) => ("branch", value),
            Self::Tag(value) => ("tag", value),
            Self::Commit(value) => ("commit", value),
        }
    }

    pub(crate) fn revspec(&self) -> String {
        match self {
            Self::Branch(value) => format!("refs/heads/{value}"),
            Self::Tag(value) => format!("refs/tags/{value}"),
            Self::Commit(value) => value.clone(),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct LockedGitUpstream {
    pub url: String,
    pub path: String,
    pub into: String,
    pub commit: String,
    pub tree_hash: String,
}

impl LockedGitUpstream {
    pub(crate) fn check_mapping(&self, spec: &GitUpstream) -> PrayResult<()> {
        if self.url != spec.url || self.path != spec.path || self.into != spec.into {
            return Err(PrayError::Integrity(
                "Git upstream URL or mapping differs from the lock. Initialize a new fork for the new mapping.".into(),
            ));
        }
        validate_commit(&self.commit)
    }
}

pub(crate) fn git_keywords(rest: &str) -> bool {
    split_top_level(rest, ',')
        .iter()
        .any(|segment| find_top_level(segment, ":").is_some())
}

pub(crate) fn parse_git_upstream(rest: &str) -> PrayResult<GitUpstream> {
    let mut fields = BTreeMap::new();
    for segment in split_top_level(rest.trim().trim_end_matches(','), ',') {
        let index = find_top_level(&segment, ":")
            .ok_or_else(|| invalid("Git upstream requires named arguments"))?;
        let key = segment[..index].trim().to_string();
        let LiteralValue::String(value) = parse_literal(segment[index + 1..].trim())? else {
            return Err(invalid("Git upstream arguments must be strings"));
        };
        if fields.insert(key, value).is_some() {
            return Err(invalid("duplicate Git upstream argument"));
        }
    }
    let mut required = |key| {
        fields
            .remove(key)
            .ok_or_else(|| invalid(format!("missing Git upstream {key}")))
    };
    let url = required("git")?;
    let path = required("path")?;
    let into = required("into")?;
    let valid_transport = crate::client_trust::is_remote_git_url(&url)
        || url.starts_with("file:///")
        || Path::new(&url).is_absolute();
    if !valid_transport
        || url.chars().any(char::is_control)
        || url.contains("::") && !url.contains("://")
    {
        return Err(invalid(
            "Git upstream requires a Git URL or an absolute repository path",
        ));
    }
    if contains_url_credentials(&url) {
        return Err(invalid(
            "Git upstream URL must omit credentials, query, and fragment",
        ));
    }
    validate_subtree_path(&path)?;
    validate_subtree_path(&into)?;
    let mut pins = fields.into_iter();
    let Some((kind, value)) = pins.next().filter(|_| pins.len() == 0) else {
        return Err(invalid(
            "Git upstream requires exactly one branch, tag, commit, or rev",
        ));
    };
    let pin = match kind.as_str() {
        "branch" => GitPin::Branch(value),
        "tag" => GitPin::Tag(value),
        "commit" | "rev" => {
            validate_commit(&value)?;
            GitPin::Commit(value.to_ascii_lowercase())
        }
        _ => return Err(invalid(format!("unknown Git upstream argument {kind}"))),
    };
    if !matches!(pin, GitPin::Commit(_)) && !valid_ref(&pin.revspec()) {
        return Err(invalid("invalid Git upstream branch or tag"));
    }
    Ok(GitUpstream {
        url,
        path,
        into,
        pin,
    })
}

fn contains_url_credentials(url: &str) -> bool {
    let Some((scheme, location)) = url.trim().split_once("://") else {
        return false;
    };
    let scheme = scheme.to_ascii_lowercase();
    if !matches!(scheme.as_str(), "http" | "https" | "ssh" | "git") {
        return false;
    }
    let authority = location
        .trim_start_matches('/')
        .split('/')
        .next()
        .unwrap_or_default();
    location.contains(['?', '#', '\\'])
        || authority
            .rsplit_once('@')
            .is_some_and(|(userinfo, _)| scheme != "ssh" || userinfo.contains(':'))
}

pub(crate) fn validate_subtree_path(path: &str) -> PrayResult<()> {
    if path.chars().any(char::is_control)
        || path.contains(['\\', ':'])
        || path
            .split('/')
            .any(|part| matches!(part, "" | "." | "..") || part.eq_ignore_ascii_case(".git"))
    {
        return Err(PrayError::Integrity(format!(
            "invalid Git upstream path {path:?}"
        )));
    }
    crate::paths::validate_package_relative_path(Path::new(path))
}

pub(crate) fn validate_commit(value: &str) -> PrayResult<()> {
    if matches!(value.len(), 40 | 64) && value.bytes().all(|byte| byte.is_ascii_hexdigit()) {
        return Ok(());
    }
    Err(invalid("Git upstream commit must be a full Git object ID"))
}

fn valid_ref(reference: &str) -> bool {
    !reference.contains("..")
        && !reference.contains("@{")
        && !reference.ends_with('.')
        && !reference.chars().any(|ch| {
            ch.is_control() || matches!(ch, ' ' | '~' | '^' | ':' | '?' | '*' | '[' | '\\')
        })
        && reference
            .split('/')
            .all(|part| !part.is_empty() && !part.starts_with('.') && !part.ends_with(".lock"))
}

fn invalid(message: impl Into<String>) -> PrayError {
    PrayError::Parse {
        kind: "prayspec",
        message: message.into(),
    }
}
