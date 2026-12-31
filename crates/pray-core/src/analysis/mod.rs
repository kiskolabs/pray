//! RFC 0128. Local analysis never resolves or installs packages.
mod corpus;
mod frequency;
mod layout;
pub use layout::{layout, layout_with_base};
mod metrics;
mod options;
mod publisher;
mod tokens;

use crate::{PrayError, PrayResult};
use options::Settings;
use serde_json::{json, Value};
use std::path::Path;

const MAX_BYTES: usize = 8 * 1024 * 1024;
const MAX_TOKENS: usize = 250_000;
const MAX_FILES: usize = 512;
fn limit() -> PrayError {
    PrayError::Render("analysis limit exceeded; select fewer exports or cases".into())
}

struct Document {
    path: String,
    export: Option<String>,
    compose: bool,
    text: String,
}

#[derive(Default)]
struct Budget {
    bytes: usize,
    tokens: usize,
    files: usize,
    corpora: Vec<frequency::Corpus>,
}

impl Budget {
    fn accept(&mut self, bytes: usize) -> PrayResult<()> {
        self.bytes += bytes;
        self.files += 1;
        if self.bytes > MAX_BYTES || self.files > MAX_FILES {
            return Err(limit());
        }
        Ok(())
    }
}

/// Analyze current locked destinations, or an explicitly named standalone package.
pub fn analyze(
    root: &Path,
    manifest: &Path,
    lock: &Path,
    spec: Option<&str>,
    config: Option<&str>,
) -> PrayResult<Value> {
    Ok(match prepare(root, manifest, lock, spec, config, false)? {
        Analysis::Summary(value) => value,
        Analysis::Frequency(rows) => Value::Array(rows.rows().collect()),
    })
}

pub enum Analysis {
    Summary(Value),
    Frequency(Box<Frequencies>),
}
pub struct Frequencies {
    settings: Settings,
    corpora: Vec<frequency::Corpus>,
}
impl Frequencies {
    pub fn rows(&self) -> impl Iterator<Item = Value> + '_ {
        self.corpora
            .iter()
            .flat_map(|report| report.rows(&self.settings))
    }
}

/// Validate every case before the first exported row can be written.
pub fn prepare(
    root: &Path,
    manifest: &Path,
    lock: &Path,
    spec: Option<&str>,
    config: Option<&str>,
    frequency: bool,
) -> PrayResult<Analysis> {
    let settings = Settings::read(root, config, frequency)?;
    let mut budget = Budget::default();
    let mut result = json!({"schema":"pray.analysis/1","settings":settings});
    if settings.redact {
        result["settings"]
            .as_object_mut()
            .unwrap()
            .remove("stop_words");
    }
    if let Some(path) = spec {
        result["scope"] = json!("prayspec");
        publisher::analyze(root, path, &settings, &mut budget, &mut result)?;
    } else {
        if !settings.cases.is_empty() {
            return Err(PrayError::Usage("cases require --prayspec".into()));
        }
        result["scope"] = json!("workspace");
        corpus::workspace(root, manifest, lock, &settings, &mut budget, &mut result)?;
    }
    if settings.frequency.is_some() {
        Ok(Analysis::Frequency(Box::new(Frequencies {
            settings,
            corpora: budget.corpora,
        })))
    } else {
        Ok(Analysis::Summary(result))
    }
}
