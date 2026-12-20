#[path = "resolve_alternative.rs"]
mod alternative;
#[path = "resolve_choices.rs"]
mod choices;
use super::{ManifestPackage, PrayError, PrayResult, ResolvedPackage};
use alternative::{accepts, Change};
use std::collections::{HashMap, HashSet};

// Only an empty registry version domain permits a different parent choice.
// A missing archive, failed verification or unavailable source must still fail.
pub(super) fn no_candidate(error: &PrayError, declaration: &ManifestPackage) -> bool {
    matches!(error, PrayError::Resolution(message)
        if *message == crate::registry_select::no_version_message(&declaration.name, &declaration.constraint))
}

#[derive(Default)]
pub(super) struct ParentSearch {
    pub(super) reorder: bool,
    pub(super) reordered: HashSet<(String, String, String, String)>,
    pub(super) misses: HashMap<String, (ManifestPackage, String)>,
    history: Vec<Change>,
    observed: choices::Observed,
    tried: HashMap<(String, String, String), Vec<Option<String>>>,
}

impl ParentSearch {
    pub(super) fn reorder_for(
        &mut self,
        parent: &ResolvedPackage,
        target: &ResolvedPackage,
    ) -> bool {
        if target.registry_latest_version.is_none() {
            return false;
        }
        // Each rebuild may reveal another late edge. Stop if the same pair of
        // releases would trigger the same rebuild again.
        self.reorder = self.reorder
            || self.reordered.insert((
                parent.declaration.name.clone(),
                parent.spec.version.clone(),
                target.declaration.name.clone(),
                target.spec.version.clone(),
            ));
        self.reorder
    }

    pub(super) fn repair(
        &mut self,
        roots: &[ManifestPackage],
        packages: &mut [ResolvedPackage],
        unavailable: &mut [String],
        mut resolve_one: impl FnMut(&ManifestPackage) -> PrayResult<ResolvedPackage>,
    ) -> PrayResult<bool> {
        let mut parents = HashMap::<String, Vec<usize>>::new();
        for (index, package) in packages.iter().enumerate() {
            for edge in package
                .spec
                .dependencies
                .iter()
                .filter(|edge| !edge.optional)
            {
                parents.entry(edge.name.clone()).or_default().push(index);
            }
        }
        // No incoming edge can be relaxed for an unavailable standalone root.
        if unavailable.iter().any(|name| !parents.contains_key(name)) {
            return Ok(false);
        }
        let pins: HashMap<_, _> = roots
            .iter()
            .filter_map(|root| exact_pin(&root.constraint).map(|rule| (root.name.as_str(), rule)))
            .collect();
        if conflicting_pins(packages, &pins)? {
            return Ok(false);
        }
        unavailable.sort();
        let mut targets = unavailable.to_vec();
        let mut cursor = 0;

        while let Some(target) = targets.get(cursor).cloned() {
            cursor += 1;
            let Some(mut indices) = parents.remove(&target) else {
                continue;
            };
            let pin = pins.get(target.as_str());
            indices.sort_by_key(|&index| &packages[index].declaration.name);
            indices.dedup();
            let mut changed = false;
            // Undoing a peer reopens choices tried under that peer. Track one
            // active name instead of enumerating all subsets of changed parents.
            let branch = indices
                .iter()
                .map(|&i| &packages[i])
                .find(|parent| self.history.iter().any(|change| change.applies(parent)))
                .map(|parent| parent.declaration.name.clone());
            for index in indices {
                let parent = &mut packages[index];
                if let Some(version) = pin {
                    if accepts(parent, &target, version)? {
                        continue;
                    }
                }
                targets.push(parent.declaration.name.clone());
                if !self.replace(parent, &target, &pins, branch.as_deref(), &mut resolve_one)? {
                    continue;
                }
                // Every explicit parent must accept a fixed root. Other edges
                // can disappear, so recompute reachability before changing more.
                if pin.is_none() || !parent.explicit {
                    return Ok(true);
                }
                changed = true;
            }
            if changed {
                return Ok(true);
            }
        }
        // Unrelated changes may already solve another component.
        while let Some(index) = self
            .history
            .iter()
            .rposition(|change| targets.contains(&change.declaration.name))
        {
            let change = self.history.remove(index);
            if let Some(parent) = packages.iter_mut().find(|p| change.applies(p)) {
                change.restore(parent, &mut resolve_one)?;
                return Ok(true);
            }
        }
        self.observed.combine(roots, packages, &mut resolve_one)
    }

    fn replace(
        &mut self,
        parent: &mut ResolvedPackage,
        target: &str,
        pins: &HashMap<&str, &str>,
        branch: Option<&str>,
        resolve_one: &mut impl FnMut(&ManifestPackage) -> PrayResult<ResolvedPackage>,
    ) -> PrayResult<bool> {
        let declaration = &parent.declaration;
        if parent.registry_latest_version.is_none()
            || declaration
                .constraint
                .split(',')
                .any(|rule| rule.trim().trim_start_matches('=').trim() == parent.spec.version)
        {
            return Ok(false);
        }
        let version = &parent.spec.version;
        let branch = branch.filter(|_| !self.history.iter().any(|change| change.applies(parent)));
        let attempts = self
            .tried
            .entry((target.to_owned(), declaration.name.clone(), version.clone()))
            .or_default();
        // Cover both peers of a three-parent conflict. Always reserve the
        // original context so that a later undo can reopen it.
        if attempts.iter().any(|old| old.as_deref() == branch)
            || (branch.is_some() && attempts.iter().flatten().count() >= 2)
        {
            return Ok(false);
        }
        attempts.push(branch.map(str::to_owned));
        let Some(mut replacement) =
            alternative::find(parent, target, pins, &self.history, resolve_one)?
        else {
            return Ok(false);
        };
        // A release that rejects a fixed root cannot be part of a solution.
        if !pins.contains_key(target) {
            self.observed.remember(parent, &replacement);
            self.history.push(Change {
                declaration: declaration.clone(),
                previous: version.clone(),
                chosen: replacement.spec.version.clone(),
            });
        }
        replacement.declaration = declaration.clone();
        replacement.explicit = parent.explicit;
        *parent = replacement;
        Ok(true)
    }
}

fn exact_pin(constraint: &str) -> Option<&str> {
    let rule = constraint.trim().trim_start_matches('=').trim();
    semver::Version::parse(rule).ok().map(|_| rule)
}

// A required exact dependency of an exact root cannot be relaxed.
fn conflicting_pins(packages: &[ResolvedPackage], pins: &HashMap<&str, &str>) -> PrayResult<bool> {
    let mut fixed = HashMap::new();
    for package in packages {
        if !pins.contains_key(package.declaration.name.as_str()) {
            continue;
        }
        for edge in &package.spec.dependencies {
            if edge.optional {
                continue;
            }
            if let Some(version) = exact_pin(&edge.constraint) {
                if let Some(prior) = fixed.insert(&edge.name, version) {
                    if !crate::constraint::version_satisfies(prior, &edge.constraint)? {
                        return Ok(true);
                    }
                }
            }
        }
    }
    Ok(false)
}
