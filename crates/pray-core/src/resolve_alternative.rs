use super::{no_candidate, ManifestPackage, PrayResult, ResolvedPackage};
use crate::resolve_queue::merge_constraint;
use std::collections::HashMap;

pub(super) struct Change {
    pub(super) declaration: ManifestPackage,
    pub(super) previous: String,
    pub(super) chosen: String,
}

impl Change {
    pub(super) fn applies(&self, parent: &ResolvedPackage) -> bool {
        parent.declaration == self.declaration && parent.spec.version == self.chosen
    }

    pub(super) fn restore(
        self,
        parent: &mut ResolvedPackage,
        resolve_one: &mut impl FnMut(&ManifestPackage) -> PrayResult<ResolvedPackage>,
    ) -> PrayResult<()> {
        // Reuse ordinary source and integrity checks without saving archive bodies.
        let mut choice = self.declaration.clone();
        merge_constraint(&mut choice.constraint, &format!("={}", self.previous));
        let mut restored = resolve_one(&choice)?;
        restored.declaration = self.declaration;
        restored.explicit = parent.explicit;
        *parent = restored;
        Ok(())
    }
}

pub(super) fn find(
    parent: &ResolvedPackage,
    target: &str,
    pins: &HashMap<&str, &str>,
    history: &[Change],
    resolve_one: &mut impl FnMut(&ManifestPackage) -> PrayResult<ResolvedPackage>,
) -> PrayResult<Option<ResolvedPackage>> {
    let declaration = &parent.declaration;
    let version = &parent.spec.version;
    // Keep the locked version out of both intervals, including intermediate probes.
    for higher in [true, false] {
        // A replacement was reached by scanning higher candidates already.
        if higher
            && (parent.registry_latest_version.as_ref() == Some(version)
                || history.iter().any(|change| change.applies(parent)))
        {
            continue;
        }
        let mut upper = (!higher).then(|| version.clone());
        loop {
            let mut choice = declaration.clone();
            if higher {
                merge_constraint(&mut choice.constraint, &format!(">{version}"));
            }
            if let Some(bound) = &upper {
                merge_constraint(&mut choice.constraint, &format!("<{bound}"));
            }
            let candidate = match resolve_one(&choice) {
                Ok(package) => package,
                Err(error) if no_candidate(&error, &choice) => break,
                Err(error) => return Err(error),
            };
            if !history.iter().any(|change| {
                change.declaration.name == declaration.name
                    && change.previous == candidate.spec.version
            }) && satisfies_pins(&candidate, pins)?
                && (pins.contains_key(target) || relaxes_dependency(parent, &candidate, target)?)
            {
                return Ok(Some(candidate));
            }
            upper = Some(candidate.spec.version);
        }
    }
    Ok(None)
}

fn satisfies_pins(package: &ResolvedPackage, pins: &HashMap<&str, &str>) -> PrayResult<bool> {
    for edge in package
        .spec
        .dependencies
        .iter()
        .filter(|edge| !edge.optional)
    {
        if let Some(version) = pins.get(edge.name.as_str()) {
            if !crate::constraint::version_satisfies(version, &edge.constraint)? {
                return Ok(false);
            }
        }
    }
    Ok(true)
}

pub(super) fn accepts(package: &ResolvedPackage, target: &str, version: &str) -> PrayResult<bool> {
    for edge in &package.spec.dependencies {
        if !edge.optional
            && edge.name == target
            && !crate::constraint::version_satisfies(version, &edge.constraint)?
        {
            return Ok(false);
        }
    }
    Ok(true)
}

// An unchanged edge or a narrower exact pin cannot make an empty intersection nonempty.
fn relaxes_dependency(
    old: &ResolvedPackage,
    new: &ResolvedPackage,
    target: &str,
) -> PrayResult<bool> {
    fn rules<'a>(package: &'a ResolvedPackage, target: &str) -> Vec<&'a str> {
        package
            .spec
            .dependencies
            .iter()
            .filter(|edge| !edge.optional && edge.name == target)
            .map(|edge| edge.constraint.as_str())
            .collect()
    }
    let old = rules(old, target);
    let new = rules(new, target);
    if old == new {
        return Ok(false);
    }
    for clause in new {
        let version = clause.trim_start_matches('=').trim();
        if semver::Version::parse(version).is_ok()
            && crate::constraint::version_satisfies(version, &old.join(","))?
        {
            return Ok(false);
        }
    }
    Ok(true)
}
