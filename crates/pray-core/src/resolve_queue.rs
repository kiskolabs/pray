#[path = "resolve_parent.rs"]
mod parent;
use crate::manifest::{ManifestPackage, ManifestSource};
use crate::package_spec::PackageDependency;
use crate::resolve::ResolvedPackage;
use crate::{PrayError, PrayResult};
use parent::{no_candidate, ParentSearch};
use std::collections::{BTreeMap, HashMap, HashSet, VecDeque};

pub(crate) struct ResolveAllOutcome {
    pub packages: Vec<ResolvedPackage>,
    pub errors: Vec<String>,
    pub saw_network_error: bool,
    pub contract_error: Option<PrayError>,
    unavailable: Vec<String>,
}

#[derive(Debug, Default)]
pub(crate) struct ResolveQueue {
    pub order: VecDeque<String>,
    pub declarations: HashMap<String, ManifestPackage>,
    pub explicit: HashSet<String>,
}

impl ResolveQueue {
    pub fn seed(packages: &[ManifestPackage]) -> Self {
        let mut queue = Self::default();
        for declaration in packages {
            queue.explicit.insert(declaration.name.clone());
            queue.push_declaration(declaration.clone());
        }
        queue
    }

    fn push_declaration(&mut self, declaration: ManifestPackage) {
        if let Some(existing) = self.declarations.get_mut(&declaration.name) {
            merge_constraint(&mut existing.constraint, &declaration.constraint);
            if existing.source.is_none() {
                existing.source = declaration.source;
            }
            if existing.path.is_none() {
                existing.path = declaration.path;
            }
        } else {
            self.order.push_back(declaration.name.clone());
            self.declarations
                .insert(declaration.name.clone(), declaration);
        }
    }

    pub fn resolve_all(
        &mut self,
        manifest_packages: &[ManifestPackage],
        sources: &BTreeMap<String, ManifestSource>,
        mut resolve_one: impl FnMut(&ManifestPackage) -> PrayResult<ResolvedPackage>,
    ) -> ResolveAllOutcome {
        let mut search = ParentSearch::default();
        let mut outcome = self.resolve_pass(
            manifest_packages,
            sources,
            VecDeque::new(),
            &mut search,
            &mut resolve_one,
        );
        while search.reorder || !outcome.errors.is_empty() {
            if !outcome.errors.is_empty() {
                if outcome.errors.len() != outcome.unavailable.len() {
                    break;
                }
                match search.repair(
                    manifest_packages,
                    &mut outcome.packages,
                    &mut outcome.unavailable,
                    &mut resolve_one,
                ) {
                    Ok(true) => search.reordered.clear(),
                    Ok(false) => break,
                    Err(error) => {
                        outcome.saw_network_error = matches!(error, PrayError::Network(_));
                        outcome.errors.push(error.to_string());
                        break;
                    }
                }
            }
            search.reorder = false;
            outcome = Self::rebuild(
                manifest_packages,
                sources,
                outcome.packages,
                &mut search,
                &mut resolve_one,
            );
        }
        outcome
    }

    fn rebuild(
        manifest_packages: &[ManifestPackage],
        sources: &BTreeMap<String, ManifestSource>,
        packages: Vec<ResolvedPackage>,
        search: &mut ParentSearch,
        mut resolve_one: impl FnMut(&ManifestPackage) -> PrayResult<ResolvedPackage>,
    ) -> ResolveAllOutcome {
        let order = crate::resolve_deps::parent_order(&packages);
        let mut previous: HashMap<_, _> = packages
            .into_iter()
            .map(|package| (package.declaration.name.clone(), package))
            .collect();
        Self::seed(manifest_packages).resolve_pass(
            manifest_packages,
            sources,
            order,
            search,
            |declaration| match previous.remove(&declaration.name) {
                Some(package) if package.declaration == *declaration => Ok(package),
                _ => resolve_one(declaration),
            },
        )
    }

    fn resolve_pass(
        &mut self,
        manifest_packages: &[ManifestPackage],
        sources: &BTreeMap<String, ManifestSource>,
        mut order: VecDeque<String>,
        search: &mut ParentSearch,
        mut resolve_one: impl FnMut(&ManifestPackage) -> PrayResult<ResolvedPackage>,
    ) -> ResolveAllOutcome {
        let mut resolved_by_name = HashMap::new();
        let mut attempted = HashSet::new();
        let mut errors = Vec::new();
        let mut saw_network_error = false;
        let mut contract_error = None;
        let mut unavailable = Vec::new();
        let rebuilding = !order.is_empty();
        while let Some(name) = order.pop_front().or_else(|| self.order.pop_front()) {
            let Some(declaration) = self.declarations.get_mut(&name) else {
                continue;
            };
            if rebuilding && !attempted.insert(name.clone()) {
                continue;
            }
            if declaration.constraint.contains(',') {
                let mut seen = HashSet::new();
                declaration.constraint = declaration
                    .constraint
                    .split(',')
                    .filter(|clause| seen.insert(*clause))
                    .collect::<Vec<_>>()
                    .join(",");
            }
            if let Some((old, message)) = search.misses.get(&name) {
                if old == declaration {
                    errors.push(message.clone());
                    unavailable.push(name);
                    continue;
                }
            }
            match resolve_one(declaration) {
                Ok(mut package) => {
                    package.explicit = self.explicit.contains(&name);
                    if let Err(error) = self.enqueue_required_dependencies(
                        &package,
                        sources,
                        &resolved_by_name,
                        search,
                    ) {
                        errors.push(format!("{name}: {error}"));
                        continue;
                    }
                    resolved_by_name.insert(name, package);
                }
                Err(error) => {
                    let message = format!("{name}: {error}");
                    if matches!(error, PrayError::Render(_) | PrayError::Parse { .. }) {
                        errors.push(message);
                        contract_error = Some(error);
                        break;
                    }
                    if no_candidate(&error, declaration) {
                        search
                            .misses
                            .insert(name.clone(), (declaration.clone(), message.clone()));
                        unavailable.push(name.clone());
                    }
                    if matches!(error, PrayError::Network(_)) {
                        saw_network_error = true;
                    }
                    errors.push(message);
                }
            }
        }
        ResolveAllOutcome {
            packages: order_packages(manifest_packages, resolved_by_name),
            errors,
            saw_network_error,
            contract_error,
            unavailable,
        }
    }

    fn enqueue_required_dependencies(
        &mut self,
        parent: &ResolvedPackage,
        sources: &BTreeMap<String, ManifestSource>,
        selected: &HashMap<String, ResolvedPackage>,
        search: &mut ParentSearch,
    ) -> PrayResult<()> {
        for dependency in &parent.spec.dependencies {
            if dependency.optional {
                continue;
            }
            if let Some(target) = selected.get(&dependency.name) {
                if let Err(error) = target.spec.satisfy_constraint(&dependency.constraint) {
                    if !search.reorder_for(parent, target) {
                        return Err(error);
                    }
                }
            } else if let Some(pending) = self.declarations.get_mut(&dependency.name) {
                merge_constraint(&mut pending.constraint, &dependency.constraint);
            } else {
                self.push_declaration(synthetic_dependency_declaration(
                    parent, dependency, sources,
                )?);
            }
        }
        Ok(())
    }
}

fn order_packages(
    manifest_packages: &[ManifestPackage],
    mut resolved_by_name: HashMap<String, ResolvedPackage>,
) -> Vec<ResolvedPackage> {
    let mut packages = Vec::with_capacity(resolved_by_name.len());
    for declaration in manifest_packages {
        if let Some(package) = resolved_by_name.remove(&declaration.name) {
            packages.push(package);
        }
    }
    packages.extend(resolved_by_name.into_values());
    packages
}

fn merge_constraint(existing: &mut String, incoming: &str) {
    if existing == "*" || existing.is_empty() {
        incoming.clone_into(existing);
    } else if incoming != "*" && !incoming.is_empty() && existing != incoming {
        existing.push(',');
        existing.push_str(incoming);
    }
}

fn synthetic_dependency_declaration(
    parent: &ResolvedPackage,
    dependency: &PackageDependency,
    sources: &BTreeMap<String, ManifestSource>,
) -> PrayResult<ManifestPackage> {
    if let Some(source) = &parent.declaration.source {
        return Ok(ManifestPackage {
            name: dependency.name.clone(),
            constraint: dependency.constraint.clone(),
            source: Some(source.clone()),
            ..ManifestPackage::default()
        });
    }
    if let Some(parent_path) = &parent.declaration.path {
        let leaf = dependency
            .name
            .rsplit('/')
            .next()
            .unwrap_or(dependency.name.as_str());
        let sibling = std::path::Path::new(parent_path)
            .parent()
            .unwrap_or(std::path::Path::new("."))
            .join(leaf);
        return Ok(ManifestPackage {
            name: dependency.name.clone(),
            constraint: dependency.constraint.clone(),
            path: Some(sibling.to_string_lossy().into_owned()),
            ..ManifestPackage::default()
        });
    }
    if let Some(source) = crate::resolve::implied_source_name(&parent.declaration, sources)? {
        return Ok(ManifestPackage {
            name: dependency.name.clone(),
            constraint: dependency.constraint.clone(),
            source: Some(source),
            ..ManifestPackage::default()
        });
    }
    Err(PrayError::Resolution(format!(
        "cannot resolve transitive dependency {} of {}; declare a source or path for the parent",
        dependency.name, parent.declaration.name
    )))
}
