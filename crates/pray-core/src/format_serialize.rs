use crate::manifest::{
    format_package_declaration, DestinationEntry, DestinationMode, Manifest, ManifestPackage,
    ManifestSource, ManifestTarget, RenderPolicy,
};
use crate::publish_remote::ManifestPublishRemote;

pub(crate) fn serialize_recommended(manifest: &Manifest) -> String {
    let mut lines = Vec::new();
    lines.push(format!("prayfile \"{}\"", manifest.prayfile_version));

    if !manifest.sources.is_empty() {
        lines.push(String::new());
        for source in &manifest.sources {
            lines.push(format_source(source));
        }
    }

    if !manifest.publish_remotes.is_empty() {
        lines.push(String::new());
        for remote in &manifest.publish_remotes {
            lines.push(format_publish_remote(remote));
        }
    }

    if let Some(policy) = &manifest.symbols_policy {
        lines.push(format!("symbols policy: :{policy}"));
    }
    if !manifest.symbols.is_empty() {
        lines.push(String::new());
        lines.push("pray do".to_string());
        for (key, value) in &manifest.symbols {
            lines.push(format!("  {key} {value}"));
        }
        lines.push("end".to_string());
    }

    for target in &manifest.targets {
        if !target.scoped {
            continue;
        }
        lines.push(String::new());
        match target.mode {
            DestinationMode::Compose => {
                let path = target.outputs.first().map(String::as_str).unwrap_or("");
                let header = match target.header {
                    Some(true) => ", header: true",
                    Some(false) => ", header: false",
                    None => "",
                };
                lines.push(format!("compose \"{path}\"{header} do"));
                for entry in &target.entries {
                    lines.push(format!(
                        "  {}",
                        format_destination_entry(entry, manifest, path)
                    ));
                }
                lines.push("end".to_string());
            }
            DestinationMode::Tree => {
                let path = target.skills.first().map(String::as_str).unwrap_or("");
                lines.push(format!("tree \"{path}\" do"));
                for entry in &target.entries {
                    lines.push(format!(
                        "  {}",
                        format_destination_entry(entry, manifest, path)
                    ));
                }
                lines.push("end".to_string());
            }
            DestinationMode::Legacy => {}
        }
    }

    let file_packages: Vec<&ManifestPackage> = manifest
        .packages
        .iter()
        .filter(|package| package.file.is_some())
        .collect();
    if !file_packages.is_empty() {
        lines.push(String::new());
        for package in file_packages {
            lines.push(bound_package(package, manifest, ""));
        }
    }

    let unbound: Vec<&ManifestPackage> = manifest
        .packages
        .iter()
        .filter(|package| !package.bound && package.file.is_none() && package.groups.is_empty())
        .collect();
    if !unbound.is_empty() {
        lines.push(String::new());
        for package in unbound {
            lines.push(bound_package(package, manifest, ""));
        }
    }

    for (group_names, packages) in grouped_packages(manifest) {
        lines.push(String::new());
        lines.push(format!(
            "group {} do",
            group_names
                .iter()
                .map(|name| format!(":{name}"))
                .collect::<Vec<_>>()
                .join(", ")
        ));
        for package in packages {
            lines.push(format!("  {}", bound_package(package, manifest, "  ")));
        }
        lines.push("end".to_string());
    }

    for local in manifest.local.iter().filter(|local| !local.bound) {
        let mut line = format!("local {:?}", local.path);
        if local.position != "after" {
            line.push_str(&format!(", position: {:?}", local.position));
        }
        if local.optional {
            line.push_str(", optional: true");
        }
        lines.push(line);
    }

    for target in &manifest.targets {
        if target.scoped {
            continue;
        }
        lines.push(String::new());
        lines.push(format!("target :{} do", target.name));
        for output in &target.outputs {
            lines.push(format!("  output {output:?}"));
        }
        for folder in &target.skills {
            lines.push(format!("  folder {folder:?}"));
        }
        for command in &target.commands {
            lines.push(format!("  commands \"{command}\""));
        }
        for rule in &target.rules {
            lines.push(format!("  rules \"{rule}\""));
        }
        if let Some(max_bytes) = target.max_bytes {
            lines.push(format!("  max_bytes {max_bytes}"));
        }
        lines.push("end".to_string());
    }

    if manifest.render != RenderPolicy::default() {
        lines.push(String::new());
        lines.push(format!(
            "render mode: :{}, conflict: :{}, churn: :{}",
            manifest.render.mode, manifest.render.conflict, manifest.render.churn
        ));
    }

    lines.push(String::new());
    lines.join("\n")
}

pub(crate) fn target_has_extras(target: &ManifestTarget) -> bool {
    !target.commands.is_empty() || !target.rules.is_empty() || target.max_bytes.is_some()
}

fn format_source(source: &ManifestSource) -> String {
    let mut parts = vec![format!("source \"{}\"", source.name)];
    match source.kind.as_str() {
        "path" => parts.push(format!("path: \"{}\"", source.url)),
        "git" => {
            let url = source.url.strip_prefix("git+").unwrap_or(&source.url);
            parts.push(format!("git: \"{url}\""));
        }
        kind if crate::source_root_locator::is_host_source_kind(kind) => {
            parts.push(format!("{kind}: \"{}\"", source.url));
        }
        _ => parts.push(format!("\"{}\"", source.url)),
    }
    if let Some(subdir) = &source.subdir {
        if crate::source_root_locator::is_host_source_kind(&source.kind) {
            parts.push(format!("subdir: \"{subdir}\""));
        } else {
            parts.push(format!("distribution: \"{subdir}\""));
        }
    }
    if let Some(tag) = &source.tag {
        parts.push(format!("tag: \"{tag}\""));
    }
    if let Some(rev) = &source.rev {
        parts.push(format!("rev: \"{rev}\""));
    }
    parts.join(", ")
}

fn format_publish_remote(remote: &ManifestPublishRemote) -> String {
    let mut parts = vec![format!("publish \"{}\"", remote.name)];
    if let Some(path) = &remote.path {
        parts.push(format!("path: \"{path}\""));
    }
    if let Some(url) = &remote.url {
        parts.push(format!("\"{url}\""));
    }
    if remote.packages.is_empty() {
        return parts.join(", ");
    }
    let mut lines = vec![format!("{} do", parts.join(", "))];
    for name in &remote.packages {
        lines.push(format!("  pray \"{name}\""));
    }
    lines.push("end".to_string());
    lines.join("\n")
}

fn format_destination_entry(entry: &DestinationEntry, manifest: &Manifest, output: &str) -> String {
    match entry {
        DestinationEntry::Local { path } => bound(
            format!("pray \"{path}\""),
            manifest.local_binds.get(output).and_then(|m| m.get(path)),
            None,
            "  ",
        ),
        DestinationEntry::Package { name } => find_package(manifest, name)
            .map(|p| bound_package(p, manifest, "  "))
            .unwrap_or_else(|| format!("pray \"{name}\"")),
    }
}

fn find_package<'a>(manifest: &'a Manifest, name: &str) -> Option<&'a ManifestPackage> {
    manifest
        .packages
        .iter()
        .find(|package| package.name == name)
}

fn grouped_packages(manifest: &Manifest) -> Vec<(Vec<String>, Vec<&ManifestPackage>)> {
    let mut groups: std::collections::BTreeMap<Vec<String>, Vec<&ManifestPackage>> =
        std::collections::BTreeMap::new();
    for package in &manifest.packages {
        if package.groups.is_empty() {
            continue;
        }
        groups
            .entry(package.groups.clone())
            .or_default()
            .push(package);
    }
    groups.into_iter().collect()
}

fn bound_package(package: &ManifestPackage, manifest: &Manifest, indent: &str) -> String {
    bound(
        format_package_declaration(package),
        manifest.prayer_binds.get(&package.name),
        manifest.export_binds.get(&package.name),
        indent,
    )
}
fn bound(
    mut line: String,
    values: Option<&crate::manifest::Binds>,
    exports: Option<&std::collections::BTreeMap<String, crate::manifest::Binds>>,
    indent: &str,
) -> String {
    if values.is_none() && exports.is_none() {
        return line;
    }
    line.push_str(" do");
    for (key, value) in values.into_iter().flatten() {
        line.push_str(&format!("\n{indent}  {key} {value}"));
    }
    for (name, values) in exports.into_iter().flatten() {
        line.push_str(&format!("\n{indent}  export {name:?} do"));
        for (key, value) in values {
            line.push_str(&format!("\n{indent}    {key} {value}"));
        }
        line.push_str(&format!("\n{indent}  end"));
    }
    format!("{line}\n{indent}end")
}
