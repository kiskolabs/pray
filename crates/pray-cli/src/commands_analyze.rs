use crate::{
    cli_output::data_line,
    project_paths::{lockfile_path, manifest_path, workspace_root},
};
use pray_core::{PrayError, PrayResult};

pub(crate) fn analyze(args: Vec<String>) -> PrayResult<()> {
    let (mut format, mut spec, mut config) = (None, None, None);
    let mut layout = false;
    let mut budget = None;
    let mut base = None;
    let mut frequency = false;
    let mut args = args.into_iter();
    let usage = || {
        PrayError::Usage(
            "pray analyze [--prayspec FILE] [--config FILE] [--frequency] [--json | --format json|text|counts|jsonl|csv] or pray analyze [--layout | --markers] [--budget Nb] [--base DIR]".into(),
        )
    };
    while let Some(flag) = args.next() {
        let target = match flag.as_str() {
            "--layout" | "--markers" if !layout => {
                layout = true;
                continue;
            }
            "--budget" if budget.is_none() => {
                let value = args.next().ok_or_else(usage)?;
                budget = Some(
                    value
                        .strip_suffix('b')
                        .filter(|s| s.bytes().all(|c| c.is_ascii_digit()))
                        .and_then(|s| s.parse::<usize>().ok())
                        .filter(|n| *n > 0)
                        .ok_or_else(usage)?,
                );
                continue;
            }
            "--frequency" if !frequency => {
                frequency = true;
                continue;
            }
            "--json" | "--format" => &mut format,
            "--prayspec" => &mut spec,
            "--base" => &mut base,
            "--config" => &mut config,
            _ => return Err(usage()),
        };
        if target.is_some() {
            return Err(usage());
        }
        *target = Some(if flag == "--json" {
            "json".into()
        } else {
            args.next()
                .filter(|v| !v.starts_with("--"))
                .ok_or_else(usage)?
        });
    }
    let format = format.as_deref().unwrap_or("json");
    if layout || budget.is_some() || base.is_some() {
        if spec.is_some() || config.is_some() || frequency || format != "json" {
            return Err(usage());
        }
        let report = pray_core::analysis::layout_with_base(
            &workspace_root(),
            &manifest_path(),
            &lockfile_path(),
            budget,
            base.as_deref().map(std::path::Path::new),
        )?;
        return Ok(data_line(&report.to_string())?);
    }
    if !matches!(format, "json" | "text" | "counts" | "csv" | "jsonl") {
        return Err(usage());
    }
    let result = pray_core::analysis::prepare(
        &workspace_root(),
        &manifest_path(),
        &lockfile_path(),
        spec.as_deref(),
        config.as_deref(),
        frequency || matches!(format, "csv" | "jsonl"),
    )?;
    let result = match result {
        pray_core::analysis::Analysis::Summary(summary) => summary,
        pray_core::analysis::Analysis::Frequency(rows) => {
            if matches!(format, "text" | "counts") {
                return Err(usage());
            }
            return export(format, rows.rows());
        }
    };
    if format == "counts" {
        let counts: Vec<_> = result["reports"]
            .as_array()
            .into_iter()
            .flatten()
            .map(|report| {
                let total = &report["total"];
                serde_json::json!({"documents":report["documents"].as_array().map_or(0,Vec::len),
                "skipped":report["skipped"].as_array().map_or(0,Vec::len),"tokens":total["tokens"],
                "bytes":total["bytes"],"sentence_count":total["sentence_count"]})
            })
            .collect();
        data_line(&serde_json::Value::Array(counts).to_string())?
    } else if format == "json" {
        data_line(&result.to_string())?
    } else {
        for report in result["reports"].as_array().into_iter().flatten() {
            let total = &report["total"];
            data_line(&format!(
                "{}  {} documents  {} tokens  {} sentences  {} bytes  {} skipped",
                report["name"].as_str().unwrap_or_default(),
                report["documents"].as_array().map_or(0, Vec::len),
                total["tokens"],
                total["sentence_count"],
                total["bytes"],
                report["skipped"].as_array().map_or(0, Vec::len)
            ))?;
        }
    }
    Ok(())
}

const FIELDS: [&str; 14] = [
    "report",
    "unit",
    "ngram",
    "normalized",
    "count",
    "total",
    "relative",
    "document_count",
    "documents",
    "originals",
    "locations",
    "word_count",
    "literal_equal",
    "excess_words",
];

fn export(format: &str, rows: impl Iterator<Item = serde_json::Value>) -> PrayResult<()> {
    use std::io::{self, Write};
    let mut out = io::BufWriter::new(io::stdout().lock());
    if format == "csv" {
        writeln!(out, "{}", FIELDS.join(","))?;
    }
    if format == "json" {
        write!(out, "[")?;
    }
    for (i, row) in rows.enumerate() {
        match format {
            "csv" => {
                let fields = FIELDS.map(|key| {
                    let value = &row[key];
                    if value.is_number() {
                        return value.to_string();
                    }
                    let mut text = value
                        .as_str()
                        .map_or_else(|| value.to_string(), String::from);
                    if key == "report" && text.starts_with('-') {
                        text.insert(0, '\'');
                    }
                    format!("\"{}\"", text.replace('"', "\"\""))
                });
                writeln!(out, "{}", fields.join(","))?;
            }
            "jsonl" => writeln!(out, "{row}")?,
            _ => write!(out, "{}{row}", if i == 0 { "" } else { "," })?,
        }
    }
    if format == "json" {
        writeln!(out, "]")?;
    }
    out.flush()?;
    Ok(())
}
