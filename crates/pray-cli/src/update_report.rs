use crate::apply_report::{
    materialization_preview_to_json, MaterializationMode, MaterializationPreview,
};
use crate::cli_output::println_stdout;
use crate::update_summary::build_update_summary;
use pray_core::lockfile::Lockfile;
use pray_core::registry::version_is_greater_than;
use pray_core::resolve::ResolvedProject;
use pray_core::{PrayError, PrayResult};
use std::io::Write;

pub(crate) fn merge_selected_package_update(
    previous: &Lockfile,
    updated: &Lockfile,
    selected_package: &str,
    project: &ResolvedProject,
) -> PrayResult<Lockfile> {
    let by_name: std::collections::HashMap<_, _> = project
        .packages
        .iter()
        .map(|p| (p.declaration.name.as_str(), p))
        .collect();
    let prior: std::collections::HashMap<_, _> =
        previous.package.iter().map(|p| (&p.name, p)).collect();
    let mut required = std::collections::HashSet::new();
    let mut pending = vec![selected_package];
    while let Some(name) = pending.pop() {
        if !required.insert(name) {
            continue;
        }
        let Some(parent) = by_name.get(name) else {
            continue;
        };
        for edge in parent
            .spec
            .dependencies
            .iter()
            .filter(|edge| !edge.optional)
        {
            if let Some(locked) = prior.get(&edge.name) {
                if pray_core::constraint::version_satisfies(&locked.version, &edge.constraint)? {
                    continue;
                }
            }
            pending.push(edge.name.as_str());
        }
    }
    let mut merged = updated.clone();
    for package in &mut merged.package {
        if package.name == selected_package {
            continue;
        }
        let Some(&locked) = prior.get(&package.name) else {
            continue;
        };
        if required.contains(package.name.as_str()) && package.version != locked.version {
            continue;
        }
        if by_name
            .get(package.name.as_str())
            .is_some_and(|p| p.declaration.path.is_some())
        {
            package.version.clone_from(&locked.version);
        }
        if package != locked {
            return Err(PrayError::Integrity(format!(
                "cannot update {selected_package} without changing locked package {}. Review the changes with `pray update --dry-run`.",
                package.name
            )));
        }
        package.clone_from(locked);
    }
    Ok(merged)
}

pub(crate) fn constraint_blocked_packages_json(
    project: &ResolvedProject,
) -> PrayResult<Vec<serde_json::Value>> {
    let mut packages = Vec::new();
    for package in &project.packages {
        let Some(registry_latest_version) = &package.registry_latest_version else {
            continue;
        };
        if registry_latest_version == &package.spec.version {
            continue;
        }
        if version_is_greater_than(registry_latest_version, &package.spec.version)? {
            packages.push(serde_json::json!({
                "name": package.declaration.name,
                "resolved_version": package.spec.version,
                "registry_latest_version": registry_latest_version,
                "constraint": package.declaration.constraint,
            }));
        }
    }
    packages.sort_by(|left, right| {
        left["name"]
            .as_str()
            .unwrap_or_default()
            .cmp(right["name"].as_str().unwrap_or_default())
    });
    Ok(packages)
}

fn constraint_blocked_package_lines(project: &ResolvedProject) -> PrayResult<Vec<String>> {
    let mut lines = Vec::new();
    for package in &project.packages {
        let Some(registry_latest_version) = &package.registry_latest_version else {
            continue;
        };
        if registry_latest_version == &package.spec.version {
            continue;
        }
        if version_is_greater_than(registry_latest_version, &package.spec.version)? {
            lines.push(format!(
                "Available package {} {} -> {} (blocked by {})",
                package.declaration.name,
                package.spec.version,
                registry_latest_version,
                package.declaration.constraint,
            ));
        }
    }
    lines.sort();
    Ok(lines)
}

pub(crate) fn print_constraint_blocked_packages(
    project: &ResolvedProject,
    title: &str,
    print_title: bool,
) -> PrayResult<bool> {
    let lines = constraint_blocked_package_lines(project)?;
    if lines.is_empty() {
        return Ok(false);
    }
    if print_title {
        println_stdout(title);
    }
    for line in lines {
        println_stdout(line);
    }
    Ok(true)
}

pub(crate) fn print_update_summary(
    previous: Option<&Lockfile>,
    updated: &Lockfile,
    selected_package: Option<&str>,
    project: &pray_core::resolve::ResolvedProject,
    title: &str,
    preview: Option<&MaterializationPreview>,
) -> PrayResult<bool> {
    let report = build_update_summary(previous, updated, selected_package, project, preview)?;
    if report.lines.is_empty() {
        return Ok(false);
    }

    println_stdout(title);
    for line in report.lines {
        println_stdout(line);
    }
    Ok(true)
}

pub(crate) fn print_update_json_report(
    manifest_constraint_updates: &[serde_json::Value],
    install_preview: Option<&MaterializationPreview>,
    previous: Option<&Lockfile>,
    updated: &Lockfile,
    selected_package: Option<&str>,
    project: &ResolvedProject,
    upstream_constraint_updates: &[serde_json::Value],
) -> PrayResult<()> {
    let summary = build_update_summary(
        previous,
        updated,
        selected_package,
        project,
        install_preview,
    )?;
    let constraint_blocked_packages = constraint_blocked_packages_json(project)?;
    let status = if manifest_constraint_updates.is_empty()
        && upstream_constraint_updates.is_empty()
        && summary.updated_packages.is_empty()
        && install_preview.is_none()
        && constraint_blocked_packages.is_empty()
    {
        "up_to_date"
    } else {
        "updated"
    };
    let mut output = serde_json::json!({
        "status": status,
        "manifest_constraint_updates": manifest_constraint_updates,
        "upstream_constraint_updates": upstream_constraint_updates,
        "updated_packages": summary.updated_packages,
        "constraint_blocked_packages": constraint_blocked_packages,
    });
    if let Some(preview) = install_preview {
        output["install"] = materialization_preview_to_json(preview, MaterializationMode::Install);
    }
    crate::cli_output::data_line(
        &serde_json::to_string_pretty(&output)
            .map_err(|error| PrayError::Manifest(error.to_string()))?,
    )?;
    Ok(())
}

pub(crate) fn print_command_error(error: &PrayError, json_preview: bool) {
    if !json_preview {
        let _ = writeln!(std::io::stderr(), "{error}");
        return;
    }
    let conflict = matches!(error, PrayError::Resolution(message) if message.contains("upstream merge conflict "));
    let _ = writeln!(
        std::io::stdout(),
        "{}",
        serde_json::json!({
            "version": 1, "plan_id": null, "plan": null, "conflicts": conflict,
            "error": error.exit_code()
        })
    );
}

pub(crate) fn is_json_preview(filtered: &[String]) -> bool {
    filtered.first().is_some_and(|s| s == "update")
        && filtered.iter().any(|s| s == "--dry-run")
        && filtered.iter().any(|s| s == "--json")
}
