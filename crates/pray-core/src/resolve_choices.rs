use super::{exact_pin, Change, HashMap, HashSet, ManifestPackage, PrayResult, ResolvedPackage};

type Pins = Vec<(String, String)>;

struct Pair {
    declaration: ManifestPackage,
    versions: [String; 2],
    pins: [Pins; 2],
}

#[derive(Default)]
pub(super) struct Observed {
    pairs: HashMap<String, Pair>,
    used: bool,
}

fn pins(package: &ResolvedPackage) -> Pins {
    package
        .spec
        .dependencies
        .iter()
        .filter(|edge| !edge.optional)
        .filter_map(|edge| Some((edge.name.clone(), exact_pin(&edge.constraint)?.to_owned())))
        .collect()
}

impl Observed {
    pub(super) fn remember(&mut self, parent: &ResolvedPackage, other: &ResolvedPackage) {
        if parent.explicit && !self.used {
            self.pairs
                .entry(parent.declaration.name.clone())
                .or_insert_with(|| Pair {
                    declaration: parent.declaration.clone(),
                    versions: [parent.spec.version.clone(), other.spec.version.clone()],
                    pins: [pins(parent), pins(other)],
                });
        }
    }

    // Only try one combination after ordinary backtracking is exhausted.
    // The following queue rebuild still checks every constraint and source.
    pub(super) fn combine(
        &mut self,
        roots: &[ManifestPackage],
        packages: &mut [ResolvedPackage],
        resolve_one: &mut impl FnMut(&ManifestPackage) -> PrayResult<ResolvedPackage>,
    ) -> PrayResult<bool> {
        if self.used || self.pairs.is_empty() {
            return Ok(false);
        }
        self.used = true;
        let mut parents: HashMap<_, _> = packages
            .iter_mut()
            .filter(|p| p.explicit)
            .map(|p| (p.declaration.name.clone(), p))
            .collect();
        let mut options = Vec::new();
        let mut variable = Vec::new();
        for root in roots {
            let Some(parent) = parents.remove(&root.name) else {
                continue;
            };
            if let Some(pair) = self.pairs.remove(&root.name).filter(|pair| {
                pair.declaration == parent.declaration
                    && pair.versions.contains(&parent.spec.version)
            }) {
                variable.push((options.len(), parent, pair.versions));
                options.extend(pair.pins);
            } else {
                let current = pins(parent);
                options.extend([current.clone(), current]);
            }
        }
        let Some(chosen) = compatible(&options) else {
            return Ok(false);
        };
        let mut changed = false;
        for (index, parent, [first, second]) in variable {
            let version = if chosen.contains(&index) {
                first
            } else {
                second
            };
            if version != parent.spec.version {
                Change {
                    declaration: parent.declaration.clone(),
                    previous: version,
                    chosen: parent.spec.version.clone(),
                }
                .restore(parent, resolve_one)?;
                changed = true;
            }
        }
        Ok(changed)
    }
}

// Adjacent literals are alternatives. A conflicting pin implies the
// opposite literal. Propagate each tentative choice before committing it.
fn compatible(options: &[Pins]) -> Option<HashSet<usize>> {
    let mut claims = HashMap::<_, Vec<_>>::new();
    for (index, pins) in options.iter().enumerate() {
        for (name, version) in pins {
            claims.entry(name).or_default().push((index, version));
        }
    }
    let mut chosen = HashSet::new();
    for index in (0..options.len()).step_by(2) {
        if chosen.contains(&index) || chosen.contains(&(index + 1)) {
            continue;
        }
        let force = |start: usize| {
            let mut pending = vec![start];
            let mut forced = HashSet::new();
            let mut expanded = HashMap::new();
            while let Some(choice) = pending.pop() {
                if chosen.contains(&choice) || !forced.insert(choice) {
                    continue;
                }
                if chosen.contains(&(choice ^ 1)) || forced.contains(&(choice ^ 1)) {
                    return None;
                }
                for (name, version) in &options[choice] {
                    if let Some(prior) = expanded.insert(name, version) {
                        if prior != version {
                            return None;
                        }
                        continue;
                    }
                    for &(other, pin) in &claims[name] {
                        if pin != version {
                            pending.push(other ^ 1);
                        }
                    }
                }
            }
            Some(forced)
        };
        let forced = force(index).or_else(|| force(index + 1))?;
        chosen.extend(forced);
    }
    Some(chosen)
}
