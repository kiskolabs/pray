mod format;
mod integrity;
mod locked_dest;
pub mod position;
mod provisioned;

use crate::hashing::normalize_line_endings;
use crate::lockfile::{Lockfile, ManagedSpanRecord};
use crate::render::{render_project, RenderedTarget};
use crate::render_reconcile::{reconcile_rendered_content, retired_span_checksums};
use crate::resolve::ResolvedProject;
use crate::{PrayError, PrayResult};
use format::format_drift_report;
pub use format::format_verification_report;
use integrity::push_package_lock_findings;
use locked_dest::find_orphan_marker_findings_from_markers;
pub use locked_dest::{find_orphan_marker_findings, inspect_locked_destinations};
pub(crate) use locked_dest::{marker_error, marker_positions, valid_render};
use position::{format_position_drift_message, summarize_position_drift};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct VerificationFinding {
    pub kind: String,
    pub message: String,
}

#[derive(Debug, Clone, Default)]
pub struct VerificationReport {
    pub findings: Vec<VerificationFinding>,
}

impl VerificationReport {
    pub fn is_clean(&self) -> bool {
        self.findings.is_empty()
    }

    pub fn has_warnings(&self) -> bool {
        self.findings.iter().any(VerificationFinding::is_warning)
    }

    pub fn has_errors(&self) -> bool {
        self.findings.iter().any(VerificationFinding::is_error)
    }
}

impl VerificationFinding {
    pub fn is_warning(&self) -> bool {
        matches!(self.kind.as_str(), "orphan_marker")
    }

    pub fn is_error(&self) -> bool {
        !self.is_warning()
    }
}

pub fn inspect_project(
    project: &ResolvedProject,
    lockfile: &Lockfile,
) -> PrayResult<VerificationReport> {
    let (report, _, _) = collect_verification_report(project, lockfile)?;
    Ok(report)
}

pub fn verify_project(
    project: &ResolvedProject,
    lockfile: &Lockfile,
    strict: bool,
) -> PrayResult<VerificationReport> {
    let (report, _, fresh) = collect_verification_report(project, lockfile)?;
    if report.is_clean() {
        if strict {
            check_evidence(lockfile, fresh)?;
        }
        return Ok(report);
    }

    if strict || report.has_errors() {
        Err(PrayError::Verify(format_verification_report(&report)))
    } else {
        Ok(report)
    }
}

fn check_evidence(lock: &Lockfile, fresh: BTreeMap<String, RenderedTarget>) -> PrayResult<()> {
    let expected: Vec<_> = fresh.into_values().flat_map(|t| t.managed_spans).collect();
    // Existing opaque IDs may differ from generated ones. Preserve every known binding.
    let known: BTreeSet<_> = expected.iter().map(|s| (&s.target, &s.id)).collect();
    let shared: BTreeSet<_> = lock
        .managed_span
        .iter()
        .map(|s| (&s.target, &s.id))
        .filter(|key| known.contains(key))
        .collect();
    let evidence = |spans: &[ManagedSpanRecord]| {
        let mut rows: Vec<_> = spans
            .iter()
            .map(|s| {
                let id = shared.contains(&(&s.target, &s.id)).then(|| s.id.clone());
                (
                    s.target.clone(),
                    id,
                    s.package.clone(),
                    s.export.clone(),
                    s.source_checksum.clone(),
                    s.ideal_checksum.clone(),
                )
            })
            .collect();
        rows.sort_unstable();
        rows
    };
    if evidence(&expected) != evidence(&lock.managed_span) {
        return Err(PrayError::Verify(
            "managed span evidence differs from render".into(),
        ));
    }
    Ok(())
}

type CollectedVerification = (
    VerificationReport,
    BTreeMap<String, String>,
    BTreeMap<String, RenderedTarget>,
);

fn collect_verification_report(
    project: &ResolvedProject,
    lockfile: &Lockfile,
) -> PrayResult<CollectedVerification> {
    let mut report = VerificationReport::default();
    let mut rendered_targets = BTreeMap::new();
    let fresh_targets: BTreeMap<String, RenderedTarget> = render_project(project)?
        .into_iter()
        .map(|target| (target.path.to_string_lossy().to_string(), target))
        .collect();
    if project.manifest_hash != lockfile.manifest_hash {
        report.findings.push(VerificationFinding {
            kind: "verify_error".to_string(),
            message:
                "The manifest hash differs from `Prayfile.lock`. Check whether Prayfile changed or another CLI computed the hash. Run `pray plan` before `pray install`."
                    .to_string(),
        });
    }

    push_package_lock_findings(project, lockfile, &mut report.findings);

    let mut target_spans: BTreeMap<String, Vec<&ManagedSpanRecord>> = BTreeMap::new();
    for span in &lockfile.managed_span {
        target_spans
            .entry(span.target.clone())
            .or_default()
            .push(span);
    }
    for target_path in fresh_targets.keys() {
        target_spans.entry(target_path.clone()).or_default();
    }

    for (target_path, spans) in target_spans {
        let absolute_path =
            crate::render_path_guard::destination(&project.project_root, &target_path)?;
        if !absolute_path.exists() {
            report.findings.push(VerificationFinding {
                kind: "verify_error".to_string(),
                message: format!(
                    "Rendered file `{}` is missing. Run `pray install` to generate it.",
                    target_path
                ),
            });
            continue;
        }
        let text = crate::render_file::read_destination_text(&absolute_path)?;
        rendered_targets.insert(target_path.clone(), text.clone());
        let lines: Vec<&str> = text.lines().collect();
        let Some(markers) = marker_positions(&lines) else {
            report.findings.push(marker_error(&target_path));
            continue;
        };
        for span in &spans {
            match markers.get(&span.id) {
                None => report.findings.push(VerificationFinding {
                    kind: "removed_prayer".to_string(),
                    message: format!(
                        "`{}` is missing managed marker `{}` for `{}::{}`. Save a copy outside the project and reconcile local edits before restoring the markers.",
                        target_path, span.id, span.package, span.export
                    ),
                }),
                Some((_, _, checksum)) => {
                    if checksum != &span.ideal_checksum {
                        report.findings.push(VerificationFinding {
                            kind: "custom_implementation".to_string(),
                            message: format!(
                                "`{}` marker `{}` (`{}::{}`) differs from the locked content. Restore the managed block, or move the file aside to preserve your changes before regenerating it.",
                                target_path, span.id, span.package, span.export
                            ),
                        });
                    }
                }
            }
        }
        let fresh_lines: Vec<&str> = fresh_targets
            .get(&target_path)
            .map(|fresh| fresh.content.lines().collect())
            .unwrap_or_default();
        if let Some(summary) = summarize_position_drift(
            &target_path,
            &spans,
            &markers,
            &lines,
            fresh_targets
                .contains_key(&target_path)
                .then_some(fresh_lines.as_slice()),
            &project.local_files,
        ) {
            report.findings.push(VerificationFinding {
                kind: "position_drift".to_string(),
                message: format_position_drift_message(&summary),
            });
        }
        for finding in find_orphan_marker_findings_from_markers(&spans, &markers, &target_path) {
            report.findings.push(finding);
        }
    }

    provisioned::push_provisioned_and_local_findings(project, lockfile, &mut report.findings)?;

    Ok((report, rendered_targets, fresh_targets))
}

pub fn drift_project(
    project: &ResolvedProject,
    lockfile: &Lockfile,
) -> PrayResult<VerificationReport> {
    let (mut report, rendered_targets, fresh_targets) =
        collect_verification_report(project, lockfile)?;

    let lock_targets = lockfile_targets(lockfile);
    for (path, fresh_target) in &fresh_targets {
        let retired = retired_span_checksums(Some(lockfile), fresh_target);
        let on_disk = rendered_targets.get(path);
        let normalized_expected = on_disk.map_or_else(
            || normalize_line_endings(&fresh_target.content),
            |text| {
                normalize_line_endings(&reconcile_rendered_content(
                    text,
                    &fresh_target.content,
                    &retired,
                ))
            },
        );
        let normalized_on_disk = on_disk.map(|text| normalize_line_endings(text));
        let matches = normalized_on_disk.as_ref() == Some(&normalized_expected);
        if !matches {
            report.findings.push(VerificationFinding {
                kind: "renderer_drift".to_string(),
                message: format!("{path} differs from fresh render"),
            });
        }
        if !lock_targets.contains(path) {
            report.findings.push(VerificationFinding {
                kind: "renderer_drift".to_string(),
                message: format!("{path} is not tracked in lockfile"),
            });
        }
    }

    if report.findings.is_empty() {
        Ok(report)
    } else {
        Err(PrayError::Verify(format_drift_report(&report)))
    }
}

fn lockfile_targets(lockfile: &Lockfile) -> BTreeSet<String> {
    lockfile
        .target
        .iter()
        .flat_map(|target| target.outputs.iter().cloned())
        .collect()
}
