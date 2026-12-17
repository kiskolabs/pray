use crate::literal::{parse_literal, split_top_level, LiteralValue};
use crate::{PrayError, PrayResult};
use serde::{Deserialize, Serialize};
use std::borrow::Cow;
use std::collections::{BTreeMap, BTreeSet};
use std::path::Path;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct PackageUpstream {
    pub name: String,
    pub constraint: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct LockedUpstream {
    pub name: String,
    pub version: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub source: Option<String>,
    pub tree_hash: String,
    pub artifact_hash: String,
}

pub fn parse_upstream(rest: &str) -> PrayResult<PackageUpstream> {
    let mut positional = Vec::new();
    for segment in split_top_level(rest.trim().trim_end_matches(','), ',') {
        if !segment.is_empty() {
            positional.push(parse_literal(&segment)?);
        }
    }
    let name = string_from_value(positional.first().ok_or_else(|| PrayError::Parse {
        kind: "prayspec",
        message: "missing upstream name".to_string(),
    })?)?;
    let constraint = positional
        .get(1)
        .map(string_from_value)
        .transpose()?
        .unwrap_or_else(|| "*".to_string());
    if name.is_empty() {
        return Err(PrayError::Parse {
            kind: "prayspec",
            message: "missing upstream name".to_string(),
        });
    }
    Ok(PackageUpstream { name, constraint })
}

pub fn is_identity_path(path: &str) -> bool {
    Path::new(path).extension().and_then(|value| value.to_str()) == Some("prayspec")
}

pub fn content_paths(files: &[String]) -> Vec<String> {
    files
        .iter()
        .filter(|path| !is_identity_path(path))
        .cloned()
        .collect()
}

pub fn is_clean_replica(
    old_content: &BTreeMap<String, Vec<u8>>,
    local_content: &BTreeMap<String, Vec<u8>>,
) -> bool {
    local_content == old_content
}

#[path = "package_upstream_overlay.rs"]
mod overlay;
pub use overlay::{overlay_drift_line, overlay_file_changes, OverlayFileChange};

#[path = "package_upstream_report.rs"]
mod report;
pub use report::format_fork_paths;
pub(crate) use report::{describe_conflicts, escape_display_controls};

#[path = "package_upstream_text.rs"]
mod text;
pub(crate) use text::diff;

pub fn merge_content_files(
    old_content: &BTreeMap<String, Vec<u8>>,
    new_content: &BTreeMap<String, Vec<u8>>,
    local_content: &BTreeMap<String, Vec<u8>>,
) -> PrayResult<BTreeMap<String, Vec<u8>>> {
    match merge_file_trees(old_content, new_content, local_content) {
        Ok(merged) => Ok(merged.files),
        Err(conflicts) => Err(PrayError::Resolution(format!(
            "upstream merge conflict in {}",
            describe_conflicts(&conflicts)
        ))),
    }
}

pub fn try_merge_content_files(
    old_content: &BTreeMap<String, Vec<u8>>,
    new_content: &BTreeMap<String, Vec<u8>>,
    local_content: &BTreeMap<String, Vec<u8>>,
) -> Result<BTreeMap<String, Vec<u8>>, Vec<String>> {
    merge_file_trees(old_content, new_content, local_content)
        .map(|merged| merged.files)
        .map_err(|conflicts| {
            conflicts
                .into_iter()
                .map(|conflict| conflict.path)
                .collect()
        })
}

pub(crate) struct ContentConflict {
    pub(crate) path: String,
    detail: String,
}

impl ContentConflict {
    pub(crate) fn describe(&self) -> String {
        let path = report::escape_display_controls(&self.path);
        if self.detail.is_empty() {
            path
        } else {
            format!("{path} ({})", self.detail)
        }
    }
}

pub(crate) struct MergedContent {
    pub(crate) files: BTreeMap<String, Vec<u8>>,
    pub(crate) line_merged: Vec<String>,
}

pub(crate) fn merge_file_trees(
    old_content: &BTreeMap<String, Vec<u8>>,
    new_content: &BTreeMap<String, Vec<u8>>,
    local_content: &BTreeMap<String, Vec<u8>>,
) -> Result<MergedContent, Vec<ContentConflict>> {
    if is_clean_replica(old_content, local_content) {
        return Ok(MergedContent {
            files: new_content.clone(),
            line_merged: Vec::new(),
        });
    }
    let paths: BTreeSet<_> = old_content
        .keys()
        .chain(new_content.keys())
        .chain(local_content.keys())
        .collect();
    let mut merged = BTreeMap::new();
    let mut conflicts = Vec::new();
    let mut line_merged = Vec::new();
    for path in paths {
        let old = old_content.get(path);
        let new = new_content.get(path);
        let local = local_content.get(path);
        let result = if local == new || local == old {
            Ok(new.map(|bytes| Cow::Borrowed(bytes.as_slice())))
        } else if old == new {
            Ok(local.map(|bytes| Cow::Borrowed(bytes.as_slice())))
        } else if let (Some(old), Some(new), Some(local)) = (old, new, local) {
            text::merge_text(
                old,
                new,
                local,
                conflicts.len() < report::MAX_REPORT_ENTRIES,
            )
            .map(|bytes| {
                if bytes != *new && bytes != *local {
                    line_merged.push(path.clone());
                }
                Some(Cow::Owned(bytes))
            })
        } else {
            Err(String::new())
        };
        match result {
            Ok(Some(bytes)) if conflicts.is_empty() => {
                merged.insert(path.clone(), bytes.into_owned());
            }
            Ok(_) => {}
            Err(detail) => {
                if conflicts.is_empty() {
                    merged.clear();
                    line_merged.clear();
                }
                conflicts.push(ContentConflict {
                    path: path.clone(),
                    detail,
                });
            }
        }
    }
    if conflicts.is_empty() {
        Ok(MergedContent {
            files: merged,
            line_merged,
        })
    } else {
        Err(conflicts)
    }
}

pub fn upstream_merge_conflict_message(
    fork: &str,
    upstream_name: &str,
    old_version: &str,
    new_version: &str,
    paths: &[String],
) -> String {
    format!(
        "upstream merge conflict in {fork} while refreshing {upstream_name} {old_version} to {new_version}: {}. \
         Reset those content files to the locked upstream tree, run `pray update --latest`, \
         re-apply intentional overlays, then bump the fork version (upstream_merge_conflict).",
        report::format_entries(paths.iter().cloned(), "conflicts")
    )
}

pub fn next_upstream_constraint(current: &str, new_version: &str) -> String {
    let trimmed = current.trim();
    if trimmed == "*"
        || trimmed.starts_with("~>")
        || trimmed.starts_with('^')
        || trimmed.starts_with(">=")
        || trimmed.starts_with('>')
        || trimmed.starts_with("<=")
        || trimmed.starts_with('<')
    {
        return current.to_string();
    }
    format!("= {new_version}")
}

fn string_from_value(value: &LiteralValue) -> PrayResult<String> {
    value
        .as_string()
        .map(str::to_string)
        .ok_or_else(|| PrayError::Parse {
            kind: "prayspec",
            message: format!("expected string-like literal, found {:?}", value),
        })
}

#[cfg(test)]
#[path = "package_upstream_tests.rs"]
mod tests;
