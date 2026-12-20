use super::*;
use pray_core::verify::{inspect_project, VerificationFinding};

pub(super) fn pre_apply_warnings(
    project: &ResolvedProject,
    previous_lockfile: Option<&Lockfile>,
    rendered: &[RenderedTarget],
    targets: &[(PathBuf, TargetChange)],
) -> PrayResult<Vec<String>> {
    let mut warnings = Vec::new();
    let Some(previous_lockfile) = previous_lockfile else {
        return Ok(warnings);
    };

    let report = inspect_project(project, previous_lockfile)?;
    for finding in report.findings {
        if warning_applies_to_materialization(&finding, rendered, targets) {
            warnings.push(warning_message(&finding));
        }
    }

    for target in rendered {
        let path = project.project_root.join(&target.path);
        let change = target_change_status(&path, &target.content);
        if change == TargetChange::Unchanged {
            continue;
        }
        if let Ok(existing) = pray_core::render::read_destination_text(&path) {
            if existing != target.content
                && !warnings
                    .iter()
                    .any(|warning| warning.contains(target.path.to_string_lossy().as_ref()))
            {
                warnings.push(format!(
                    "{} has local edits outside tracked managed spans and will be overwritten",
                    target.path.display()
                ));
            }
        }
    }

    Ok(warnings)
}

fn warning_applies_to_materialization(
    finding: &VerificationFinding,
    rendered: &[RenderedTarget],
    targets: &[(PathBuf, TargetChange)],
) -> bool {
    let changes_target = |target_path: &str| {
        targets.iter().any(|(path, change)| {
            *change != TargetChange::Unchanged && path.to_string_lossy() == target_path
        })
    };
    let will_render = |target_path: &str| {
        rendered
            .iter()
            .any(|target| target.path.to_string_lossy() == target_path)
    };

    match finding.kind.as_str() {
        "custom_implementation" | "removed_prayer" | "position_drift" | "orphan_marker" => finding
            .message
            .split('`')
            .nth(1)
            .is_some_and(|target_path| changes_target(target_path) || will_render(target_path)),
        "renderer_drift" => finding
            .message
            .split_whitespace()
            .next()
            .is_some_and(changes_target),
        _ => false,
    }
}

fn warning_message(finding: &VerificationFinding) -> String {
    match finding.kind.as_str() {
        "custom_implementation" => format!("Conflict: {}", finding.message),
        "removed_prayer" => format!("Conflict: {}", finding.message),
        "position_drift" => format!("Conflict: {}", finding.message),
        "orphan_marker" => format!("Warning: {}", finding.message),
        "renderer_drift" => format!("Warning: {}", finding.message),
        _ => finding.message.clone(),
    }
}
