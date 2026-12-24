use crate::cli_output::{data_line, redact_destination_target};
use crate::project_paths::{lockfile_path, workspace_root};
use pray_core::lockfile::read_lockfile;
use pray_core::package_license::is_license_document;
use pray_core::resolve::ResolvedProject;
use pray_core::{PrayError, PrayResult};

pub(crate) use pray_core::package_license::ReleaseMode;

pub(crate) fn release_flag(mode: &mut ReleaseMode, arg: &str) -> PrayResult<()> {
    use ReleaseMode::*;
    *mode = match (*mode, arg) {
        (MetadataOnly, "--strict") | (Strict, "--metadata-only") => {
            return Err(PrayError::Usage(
                "--strict cannot be combined with --metadata-only".into(),
            ))
        }
        (_, "--strict") => Strict,
        (_, "--metadata-only") => MetadataOnly,
        _ => {
            return Err(PrayError::Usage(format!(
                "unexpected package argument: {arg}"
            )))
        }
    };
    Ok(())
}

pub(crate) fn display(value: &str) -> String {
    value
        .chars()
        .map(|ch| if ch.is_control() { ' ' } else { ch })
        .collect()
}

pub(crate) fn preview(project: &ResolvedProject) -> PrayResult<()> {
    use std::io::Write;
    if crate::cli_output::quiet() {
        return Ok(());
    }
    // License declarations are input to review before any install writes.
    let mut output = std::io::stdout().lock();
    for package in &project.packages {
        if let Some(license) = &package.spec.license {
            writeln!(
                output,
                "{} license: {}",
                display(&package.spec.name),
                display(license)
            )?;
        }
    }
    Ok(())
}

pub(crate) fn report() -> PrayResult<()> {
    let lock = read_lockfile(&lockfile_path())?;
    let root = workspace_root();
    if lock.package.is_empty() {
        data_line("No locked packages.")?;
    }
    for package in &lock.package {
        let spec = package.installed_spec(&root)?;
        data_line(&format!(
            "{} {}  {}",
            display(&spec.name),
            display(spec.recorded_version()),
            display(spec.license.as_deref().unwrap_or("license unspecified"))
        ))?;
        let source = spec
            .source_code_uri
            .as_ref()
            .or(package.source.as_ref())
            .unwrap_or(&package.path);
        data_line(&format!(
            "  Source: {}",
            display(&redact_destination_target(source))
        ))?;
        for (label, value) in [
            ("Upstream", &spec.upstream_uri),
            ("Upstream license", &spec.upstream_license),
            ("Copyright", &spec.copyright),
            ("Modified", &spec.modified),
        ] {
            if let Some(text) = value {
                data_line(&format!(
                    "  {label}: {}",
                    display(&redact_destination_target(text))
                ))?;
            }
        }
        for file in spec.files.iter().filter(|file| is_license_document(file)) {
            data_line(&format!(
                "  {}/{}",
                display(package.path.trim_end_matches('/')),
                display(file)
            ))?;
        }
    }
    Ok(())
}
