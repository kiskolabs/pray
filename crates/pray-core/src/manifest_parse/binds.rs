use super::{string_from_literal, BlockParser};
use crate::manifest::{Binds, Manifest};
use crate::statement_surface::split_symbol_assignment;
use crate::{PrayError, PrayResult};
use std::collections::BTreeMap;

pub(super) fn invalid(message: impl Into<String>) -> PrayError {
    PrayError::Parse {
        kind: "manifest",
        message: message.into(),
    }
}

impl BlockParser<'_> {
    pub(super) fn prayer_binds(&mut self, manifest: &mut Manifest, name: &str) -> PrayResult<()> {
        let mut values = Binds::new();
        let mut exports = BTreeMap::new();
        self.read_binds(&mut values, Some(&mut exports))?;
        if !values.is_empty() {
            merge(
                manifest.prayer_binds.entry(name.into()).or_default(),
                values,
            )?;
        }
        for (export, values) in exports {
            merge(
                manifest
                    .export_binds
                    .entry(name.into())
                    .or_default()
                    .entry(export)
                    .or_default(),
                values,
            )?;
        }
        Ok(())
    }

    pub(super) fn read_binds(
        &mut self,
        values: &mut Binds,
        mut exports: Option<&mut BTreeMap<String, Binds>>,
    ) -> PrayResult<()> {
        while let Some(statement) = self.next_statement()? {
            if statement == "end" {
                return Ok(());
            }
            if let Some(name) = statement
                .strip_prefix("export ")
                .and_then(|s| s.strip_suffix(" do"))
            {
                let map = exports
                    .as_mut()
                    .ok_or_else(|| invalid("export requires a prayer"))?;
                self.read_binds(map.entry(string_from_literal(name)?).or_default(), None)?;
                continue;
            }
            let (key, raw) = split_symbol_assignment(&statement)
                .ok_or_else(|| invalid("unsupported statement inside pray/template block"))?;
            if !crate::substitute::is_pray_symbol_key(&key) {
                return Err(invalid(format!("invalid pray symbol key `{key}`")));
            }
            if values.contains_key(&key) {
                return Err(invalid(format!("duplicate pray symbol `{key}`")));
            }
            let value = crate::inputs::json(crate::literal::parse_literal(&raw)?);
            if !crate::inputs::argument(&value) {
                return Err(invalid(format!("invalid bind for {key}")));
            }
            values.insert(key, value);
        }
        Err(invalid("missing 'end' for pray/template block"))
    }
}
fn merge(existing: &mut Binds, values: Binds) -> PrayResult<()> {
    for (key, value) in values {
        if existing.get(&key).is_some_and(|v| v != &value) {
            return Err(invalid(format!("conflicting bind {key}")));
        }
        existing.insert(key, value);
    }
    Ok(())
}
