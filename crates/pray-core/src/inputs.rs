use crate::{
    literal::{parse_literal_map, LiteralValue},
    manifest::Binds,
    package_spec::PackageSpec,
    PrayError, PrayResult,
};
use serde_json::Value;
use std::collections::BTreeSet;

pub(crate) fn invalid(message: impl Into<String>) -> PrayError {
    PrayError::Parse {
        kind: "prayspec",
        message: message.into(),
    }
}

pub(crate) fn json(value: LiteralValue) -> Value {
    match value {
        LiteralValue::String(s) | LiteralValue::Symbol(s) => s.into(),
        LiteralValue::Bool(b) => b.into(),
        LiteralValue::Integer(n) => n.into(),
        LiteralValue::Null => Value::Null,
        LiteralValue::Array(a) => a.into_iter().map(json).collect(),
        LiteralValue::Map(m) => Value::Object(m.into_iter().map(|(k, v)| (k, json(v))).collect()),
    }
}

pub(crate) fn definitions(raw: &str) -> PrayResult<Binds> {
    Ok(parse_literal_map(raw)?
        .into_iter()
        .map(|(k, v)| (k, json(v)))
        .collect())
}

pub(crate) fn argument(v: &Value) -> bool {
    let scalar = |v: &Value| {
        v.is_boolean() || v.is_string() || v.as_i64().is_some_and(|n| i32::try_from(n).is_ok())
    };
    v.as_array()
        .map_or_else(|| scalar(v), |a| a.iter().all(scalar))
}

fn name(s: &str) -> bool {
    !s.is_empty()
        && !s.as_bytes()[0].is_ascii_digit()
        && s.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')
}
fn builtin(s: &str) -> bool {
    matches!(s, "String" | "Int" | "Boolean" | "Email" | "Url")
}
fn definition<'a>(spec: &'a PackageSpec, key: &str) -> Option<&'a Value> {
    spec.types.as_ref()?.get(key)
}
fn element(s: &str) -> Option<&str> {
    let inner = s.strip_prefix('[')?.strip_suffix(']')?;
    Some(inner.strip_suffix('!').unwrap_or(inner))
}
fn fields(v: &Value, allowed: &[&str]) -> bool {
    v.as_object().is_some_and(|m| {
        m.iter().all(|(k, value)| {
            if k == "summary" {
                value.is_string()
            } else {
                allowed.contains(&k.as_str())
            }
        })
    })
}
fn valid_type(spec: &PackageSpec, key: &str, v: &Value) -> bool {
    if !name(key) || matches!(key, "String" | "Int" | "Boolean") {
        return false;
    }
    match v["kind"].as_str() {
        Some("scalar") => {
            fields(v, &["kind", "base", "pattern", "min_length", "max_length"])
                && v["base"].as_str().is_some_and(builtin)
                && ["min_length", "max_length"].iter().all(|k| {
                    v.get(*k)
                        .is_none_or(|n| n.as_u64().is_some_and(|n| n <= i32::MAX as u64))
                })
                && v["min_length"].as_u64().unwrap_or(0)
                    <= v["max_length"].as_u64().unwrap_or(u64::MAX)
                && v.get("pattern").is_none_or(|p| {
                    p.as_str()
                        .is_some_and(|s| crate::input_pattern::matches(s, "").is_some())
                })
        }
        Some("enum") => {
            fields(v, &["kind", "values"])
                && v["values"].as_array().is_some_and(|a| {
                    let mut seen = BTreeSet::new();
                    !a.is_empty()
                        && a.iter()
                            .all(|s| s.as_str().is_some_and(|s| name(s) && seen.insert(s)))
                })
        }
        Some("list") => {
            fields(v, &["kind", "of", "join"])
                && v.get("join").is_none_or(Value::is_string)
                && v["of"].as_str().is_some_and(|s| scalar_type(spec, s))
        }
        _ => false,
    }
}
fn scalar_type(spec: &PackageSpec, s: &str) -> bool {
    definition(spec, s).map_or_else(|| builtin(s), |v| v["kind"] != "list")
}
pub(crate) fn validate(spec: &PackageSpec) -> PrayResult<()> {
    let contracted = spec.inputs.is_some() || spec.types.is_some();
    for (key, v) in spec.types.iter().flatten() {
        if !valid_type(spec, key, v) {
            return Err(invalid(format!("{} invalid type {key}", spec.name)));
        }
    }
    for (key, v) in spec.inputs.iter().flatten() {
        let ty = v
            .get("type")
            .map_or(Some("String"), Value::as_str)
            .unwrap_or("");
        if !crate::substitute::is_pray_symbol_key(key)
            || !fields(v, &["type", "default", "required"])
            || v.get("required").is_some_and(|r| !r.is_boolean())
            || !element(ty).map_or_else(
                || builtin(ty) || definition(spec, ty).is_some(),
                |s| scalar_type(spec, s),
            )
        {
            return Err(invalid(format!(
                "{} invalid input {key} type {ty}",
                spec.name
            )));
        }
        if v.get("default")
            .is_some_and(|d| render(spec, ty, d).is_none())
        {
            return Err(PrayError::Render(format!(
                "{} invalid default for {key}, expected {ty}",
                spec.name
            )));
        }
    }
    for (export, entry) in &spec.exports {
        if contracted != entry.inputs.is_some() {
            return Err(invalid(format!(
                "{} export {export} requires inputs exactly when contracted",
                spec.name
            )));
        }
        let mut seen = BTreeSet::new();
        for key in entry.inputs.iter().flatten() {
            if !seen.insert(key) || !spec.inputs.as_ref().is_some_and(|m| m.contains_key(key)) {
                return Err(invalid(format!(
                    "{} export {export} invalid input {key}",
                    spec.name
                )));
            }
        }
    }
    Ok(())
}
fn base(ty: &str, v: &Value) -> Option<String> {
    match ty {
        "Boolean" if v.is_boolean() => Some(v.to_string()),
        "Int" if v.is_i64() => Some(v.to_string()),
        "String" => Some(v.as_str()?.to_owned()),
        "Email" | "Url" => {
            let s = v.as_str()?;
            if !s.bytes().all(|b| b.is_ascii_graphic()) {
                return None;
            }
            let valid = if ty == "Email" {
                s.split_once('@')
                    .is_some_and(|(a, b)| !a.is_empty() && !b.is_empty() && !b.contains('@'))
            } else {
                s.strip_prefix("https://")
                    .or_else(|| s.strip_prefix("http://"))
                    .is_some_and(|s| !s.is_empty() && !s.starts_with(['/', '?', '#']))
            };
            valid.then(|| s.to_owned())
        }
        _ => None,
    }
}
pub(crate) fn render(spec: &PackageSpec, ty: &str, v: &Value) -> Option<String> {
    if !argument(v) {
        return None;
    }
    let def = definition(spec, ty).unwrap_or(&Value::Null);
    if let Some(item) = element(ty).or_else(|| def["of"].as_str()) {
        let parts = v
            .as_array()?
            .iter()
            .map(|value| scalar(spec, item, value))
            .collect::<Option<Vec<_>>>()?;
        let Some(separator) = def["join"].as_str() else {
            return Some(v.to_string());
        };
        let separators = separator.len().checked_mul(parts.len().saturating_sub(1))?;
        let bytes = separators.checked_add(parts.iter().map(String::len).sum())?;
        return (bytes <= 8 * 1024 * 1024).then(|| parts.join(separator));
    }
    scalar(spec, ty, v)
}
fn scalar(spec: &PackageSpec, ty: &str, v: &Value) -> Option<String> {
    let Some(def) = definition(spec, ty) else {
        return base(ty, v);
    };
    if let Some(values) = def["values"].as_array() {
        return values
            .contains(v)
            .then(|| v.as_str().unwrap_or_default().to_owned());
    }
    let s = base(def["base"].as_str()?, v)?;
    let size = s.chars().count() as u64;
    if size < def["min_length"].as_u64().unwrap_or(0)
        || size > def["max_length"].as_u64().unwrap_or(u64::MAX)
    {
        return None;
    }
    if let Some(pattern) = def["pattern"].as_str() {
        if !crate::input_pattern::matches(pattern, &s)? {
            return None;
        }
    }
    Some(s)
}
