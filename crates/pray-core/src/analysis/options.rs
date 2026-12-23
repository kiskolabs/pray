use super::corpus::read;
use crate::{manifest::Binds, PrayError, PrayResult};
use serde::{Deserialize, Serialize};
use std::{collections::BTreeSet, path::Path};

const MODULES: [&str; 6] = [
    "words",
    "sentences",
    "diversity",
    "phrases",
    "duplicates",
    "keywords",
];

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Case {
    pub name: String,
    #[serde(default)]
    pub binds: Binds,
    #[serde(default)]
    pub exports: Vec<String>,
}

#[derive(Deserialize, Serialize)]
#[serde(default, deny_unknown_fields)]
pub(super) struct Settings {
    pub modules: Vec<String>,
    pub top: usize,
    pub window: usize,
    pub long_sentence: usize,
    pub ngram: usize,
    pub numbers: bool,
    pub case_sensitive: bool,
    pub redact: bool,
    pub stop_words: Vec<String>,
    #[serde(skip_serializing)]
    pub cases: Vec<Case>,
    #[serde(skip_serializing)]
    pub frequency: Option<super::frequency::Options>,
}
impl Default for Settings {
    fn default() -> Self {
        Self {
            modules: MODULES.map(String::from).to_vec(),
            top: 20,
            window: 100,
            long_sentence: 30,
            ngram: 2,
            numbers: false,
            case_sensitive: false,
            redact: false,
            stop_words: vec![],
            cases: vec![],
            frequency: None,
        }
    }
}
impl Settings {
    pub fn enabled(&self, name: &str) -> bool {
        self.modules.iter().any(|m| m == name)
    }
    pub fn read(root: &Path, config: Option<&str>, frequency: bool) -> PrayResult<Self> {
        let raw = if let Some(file) = config {
            read(root, file, 65536)?
        } else {
            b"{}".to_vec()
        };
        let error = || PrayError::Usage("invalid analysis configuration".into());
        let mut value: serde_json::Value = serde_json::from_slice(&raw).map_err(|_| error())?;
        if value["cases"]
            .as_array()
            .is_some_and(|cases| cases.len() > 32)
        {
            return Err(super::limit());
        }
        if !value.is_object()
            || value["cases"].as_array().is_some_and(Vec::is_empty)
            || value["cases"]
                .as_array()
                .into_iter()
                .flatten()
                .any(|v| !v.is_object() || v["exports"].as_array().is_some_and(Vec::is_empty))
        {
            return Err(error());
        }
        if frequency && value.get("frequency").is_none() {
            value["frequency"] = serde_json::json!({});
        }
        if value
            .get("frequency")
            .is_some_and(|f| !f.is_object() || f["ngrams"].as_array().is_some_and(Vec::is_empty))
        {
            return Err(error());
        }
        let s: Self = serde_json::from_value(value).map_err(|_| error())?;
        let mut names = BTreeSet::new();
        if s.frequency.as_ref().is_some_and(|f| s.redact || !f.valid())
            || s.modules.is_empty()
            || s.modules.iter().collect::<BTreeSet<_>>().len() != s.modules.len()
            || s.modules.iter().any(|m| !MODULES.contains(&m.as_str()))
            || !(1..=100).contains(&s.top)
            || !(1..=10000).contains(&s.window)
            || !(1..=10000).contains(&s.long_sentence)
            || !(2..=5).contains(&s.ngram)
            || s.cases.iter().any(|c| {
                !names.insert(&c.name)
                    || c.name.len() > 64
                    || !crate::substitute::is_pray_symbol_key(&c.name)
                    || c.exports.iter().collect::<BTreeSet<_>>().len() != c.exports.len()
                    || c.binds.iter().any(|(k, v)| {
                        !crate::substitute::is_pray_symbol_key(k) || !crate::inputs::argument(v)
                    })
            })
        {
            return Err(error());
        }
        Ok(s)
    }
}
