use crate::{PrayError, PrayResult};
use std::collections::BTreeMap;

/// Strict placeholder form: `((pray:<path>))` with no spaces.
/// Resolver is fixed to `pray` in v1; grammar leaves room for other resolvers later.
const PLACEHOLDER_PREFIX: &str = "((pray:";
const PLACEHOLDER_SUFFIX: &str = "))";

pub fn is_pray_symbol_key(key: &str) -> bool {
    if key.is_empty() {
        return false;
    }
    key.chars().all(|character| {
        character.is_ascii_alphanumeric() || matches!(character, '.' | '_' | '/' | '-')
    })
}

pub fn substitute_pray_symbols(
    text: &str,
    symbols: &BTreeMap<String, String>,
) -> PrayResult<String> {
    expand(text, |key| {
        symbols.get(key).cloned().ok_or_else(|| {
            PrayError::Render(format!(
                "unknown pray symbol `{key}`; declare it in `pray do ... end`"
            ))
        })
    })
}

pub(crate) fn expand(
    text: &str,
    mut lookup: impl FnMut(&str) -> PrayResult<String>,
) -> PrayResult<String> {
    let mut output = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(index) = rest.find("((") {
        output.push_str(&rest[..index]);
        rest = &rest[index..];
        let literal = rest.starts_with("((literal:pray:");
        let Some(after) = rest.strip_prefix(if literal {
            "((literal:pray:"
        } else {
            PLACEHOLDER_PREFIX
        }) else {
            output.push('(');
            rest = &rest[1..];
            continue;
        };
        let (key, tail) = after
            .split_once(PLACEHOLDER_SUFFIX)
            .ok_or_else(|| PrayError::Render("unclosed ((pray:...) placeholder".into()))?;
        if !is_pray_symbol_key(key) {
            return Err(PrayError::Render(format!(
                "invalid ((pray:...)) path `{key}`"
            )));
        }
        if literal {
            output.push_str(&format!("((pray:{key}))"));
        } else {
            output.push_str(&lookup(key)?);
        }
        rest = tail;
    }
    output.push_str(rest);
    Ok(output)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn replaces_known_symbols() {
        let mut symbols = BTreeMap::new();
        symbols.insert(
            "support_email".to_string(),
            "a@pray-fixture.7c3e9a1b".to_string(),
        );
        symbols.insert(
            "security_email".to_string(),
            "b@pray-fixture.7c3e9a1b".to_string(),
        );
        let text = "write ((pray:support_email)) or ((pray:security_email))";
        assert_eq!(
            substitute_pray_symbols(text, &symbols).expect("ok"),
            "write a@pray-fixture.7c3e9a1b or b@pray-fixture.7c3e9a1b"
        );
    }

    #[test]
    fn rejects_unknown_symbol() {
        let symbols = BTreeMap::new();
        let error = substitute_pray_symbols("((pray:missing))", &symbols).unwrap_err();
        assert!(error.to_string().contains("unknown pray symbol"));
    }

    #[test]
    fn ignores_spaced_forms() {
        let mut symbols = BTreeMap::new();
        symbols.insert("email".to_string(), "a@pray-fixture.7c3e9a1b".to_string());
        let text = "(( pray:email )) ((pray : email))";
        assert_eq!(substitute_pray_symbols(text, &symbols).expect("ok"), text);
    }
}
