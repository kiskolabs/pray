use super::{Lockfile, PrayError, PrayResult};

fn check_evidence(record: &toml::Table) -> PrayResult<()> {
    for key in [
        "verification_record",
        "render_digest",
        "annotation_provenance",
    ] {
        if record.contains_key(key) {
            return Err(PrayError::Unsupported(format!("lockfile {key}")));
        }
    }
    Ok(())
}

pub fn parse_lockfile(text: &str) -> PrayResult<Lockfile> {
    let parse_error = |error: toml::de::Error| PrayError::Parse {
        kind: "lockfile",
        message: error.to_string(),
    };
    let table = text.parse::<toml::Table>().map_err(parse_error)?;
    check_evidence(&table)?;
    for key in ["source", "package", "target", "managed_span", "provisioned"] {
        if let Some(rows) = table.get(key).and_then(toml::Value::as_array) {
            for row in rows.iter().filter_map(toml::Value::as_table) {
                check_evidence(row)?;
            }
        }
    }
    let lockfile: Lockfile = table.try_into().map_err(parse_error)?;
    let mut names = std::collections::BTreeSet::new();
    let packages = &lockfile.package;
    if packages.iter().any(|entry| !names.insert(&entry.name)) {
        return Err(PrayError::Parse {
            kind: "lockfile",
            message: "duplicate package name".into(),
        });
    }
    if lockfile.generated_by.is_empty() {
        return Err(PrayError::Parse {
            kind: "lockfile",
            message: "generated_by must be nonempty".into(),
        });
    }
    let mut ids = std::collections::BTreeSet::new();
    for span in &lockfile.managed_span {
        if !(8..=16).contains(&span.id.len())
            || !span
                .id
                .bytes()
                .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit())
            || !ids.insert((&span.target, &span.id))
        {
            return Err(PrayError::Parse {
                kind: "lockfile",
                message: "invalid or duplicate managed marker ID in target".into(),
            });
        }
    }
    if lockfile
        .managed_span
        .iter()
        .any(|span| span.open_line == 0 || span.close_line <= span.open_line)
    {
        return Err(PrayError::Parse {
            kind: "lockfile",
            message: "marker lines must start at 1 or later and close after opening".into(),
        });
    }
    if lockfile
        .package
        .iter()
        .any(|entry| entry.upstream.is_some() && entry.git_upstream.is_some())
    {
        return Err(PrayError::Integrity(
            "package upstream and Git upstream lock records are mutually exclusive".into(),
        ));
    }
    Ok(lockfile)
}
