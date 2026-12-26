use crate::apply_report::MaterializationMode;
use crate::commands_materialize::materialize_command;
use crate::project_paths::manifest_path;
use pray_core::manifest::{
    format_package_declaration, parse_manifest, read_manifest_text, ManifestPackage,
};
use pray_core::resolve_context::ResolveOptions;
use pray_core::{PrayError, PrayResult};

pub(crate) fn add_command(
    name: String,
    constraint: Option<String>,
    path: Option<String>,
) -> PrayResult<()> {
    let manifest_path = manifest_path();
    let manifest_text = read_manifest_text(&manifest_path)?;
    let manifest = parse_manifest(&manifest_text)?;
    if manifest.packages.iter().any(|package| package.name == name) {
        return Err(PrayError::Manifest(format!(
            "package {name} already exists"
        )));
    }

    let declaration = format_package_declaration(&ManifestPackage {
        name,
        constraint: constraint.unwrap_or_else(|| "*".to_string()),
        path,
        ..ManifestPackage::default()
    });

    pray_core::transaction::write_file(
        &manifest_path,
        insert_manifest_statement(&manifest_text, &declaration),
    )?;
    Ok(())
}

pub(crate) fn remove_command(name: String) -> PrayResult<()> {
    let manifest_path = manifest_path();
    let manifest_text = read_manifest_text(&manifest_path)?;
    let manifest = parse_manifest(&manifest_text)?;
    if !manifest.packages.iter().any(|package| package.name == name) {
        return Err(PrayError::Manifest(format!("package {name} not found")));
    }

    let updated = remove_manifest_statement(&manifest_text, &name);
    let after = parse_manifest(&updated)?;
    if after.packages.iter().any(|p| p.name == name)
        || manifest
            .packages
            .iter()
            .filter(|p| p.name != name)
            .ne(after.packages.iter())
    {
        return Err(PrayError::Manifest(
            "could not isolate package declaration".into(),
        ));
    }
    pray_core::transaction::write_file(&manifest_path, updated)?;
    materialize_command(
        false,
        false,
        Some(MaterializationMode::Install),
        ResolveOptions::default(),
        pray_core::resolve::GitImport::Standard,
        false,
    )?;
    Ok(())
}

pub(crate) fn insert_manifest_statement(text: &str, statement: &str) -> String {
    let mut lines: Vec<String> = text.lines().map(|line| line.to_string()).collect();
    let insertion_index = lines
        .iter()
        .position(|line| {
            let trimmed = line.trim_start();
            trimmed.starts_with("local ") || trimmed.starts_with("render ")
        })
        .unwrap_or(lines.len());
    lines.insert(insertion_index, statement.to_string());
    let mut output = lines.join("\n");
    if !output.ends_with('\n') {
        output.push('\n');
    }
    output
}

fn remove_manifest_statement(text: &str, name: &str) -> String {
    let prefixes = [
        format!("pray \"{name}\""),
        format!("pray '{name}'"),
        format!("use \"{name}\""),
        format!("include \"{name}\""),
        format!("agent \"{name}\""),
        format!("agent '{name}'"),
        format!("package \"{name}\""),
        format!("package '{name}'"),
    ];
    let mut depth = 0usize;
    let mut lines = Vec::new();
    for line in text.lines() {
        let plain = pray_core::literal::strip_line_comment(line);
        let statements = pray_core::statement_surface::expand_statement_surface(&plain);
        let matches = |s: &str| prefixes.iter().any(|prefix| s.starts_with(prefix));
        if depth == 0 && !statements.iter().any(|s| matches(s)) {
            lines.push(line.to_string());
            continue;
        }
        for statement in statements {
            if depth == 0 && !matches(&statement) {
                lines.push(statement);
                continue;
            }
            if statement.ends_with(" do") {
                depth += 1;
            } else if statement == "end" {
                depth = depth.saturating_sub(1);
            }
        }
    }
    let mut output = lines.join("\n");
    if !output.ends_with('\n') {
        output.push('\n');
    }
    output
}
