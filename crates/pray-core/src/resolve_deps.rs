use crate::resolve::ResolvedPackage;
use crate::{PrayError, PrayResult};
use std::collections::{BTreeMap, HashMap, VecDeque};

/// Visit parents before their dependencies on the repair pass. The original
/// queue still covers new edges and any nodes blocked by an old cycle.
pub(crate) fn parent_order(packages: &[ResolvedPackage]) -> VecDeque<String> {
    let mut incoming = HashMap::new();
    let mut children = HashMap::new();
    for package in packages {
        let name = package.declaration.name.as_str();
        let edges = children.entry(name).or_insert_with(Vec::new);
        for edge in package
            .spec
            .dependencies
            .iter()
            .filter(|edge| !edge.optional)
        {
            edges.push(edge.name.as_str());
            *incoming.entry(edge.name.as_str()).or_insert(0usize) += 1;
        }
    }
    let mut order: VecDeque<_> = packages
        .iter()
        .map(|package| &package.declaration.name)
        .filter(|name| !incoming.contains_key(name.as_str()))
        .cloned()
        .collect();
    let mut cursor = 0;
    while let Some(name) = order.get(cursor) {
        // The rejected target has no package yet in a partial selection.
        let Some(edges) = children.get(name.as_str()) else {
            cursor += 1;
            continue;
        };
        for &child in edges {
            let count = incoming.get_mut(child).expect("counted required edge");
            *count -= 1;
            if *count == 0 {
                order.push_back(child.to_owned());
            }
        }
        cursor += 1;
    }
    order
}

pub(crate) fn reject_dependency_cycles(packages: &[ResolvedPackage]) -> PrayResult<()> {
    if packages.iter().all(|package| {
        package
            .spec
            .dependencies
            .iter()
            .all(|dependency| dependency.optional)
    }) {
        return Ok(());
    }
    let mut edges = BTreeMap::new();
    for package in packages {
        edges.insert(
            package.declaration.name.clone(),
            package
                .spec
                .dependencies
                .iter()
                .filter(|dependency| !dependency.optional)
                .map(|dependency| dependency.name.clone())
                .collect(),
        );
    }
    if let Some(cycle) = crate::dependency_graph::find_dependency_cycle(&edges) {
        return Err(PrayError::Resolution(format!(
            "dependency cycle detected: {}",
            cycle.join(" -> ")
        )));
    }
    Ok(())
}

pub(crate) fn validate_optional_referrals(packages: &[ResolvedPackage]) -> PrayResult<()> {
    if packages.iter().all(|package| {
        package
            .spec
            .dependencies
            .iter()
            .all(|dependency| !dependency.optional)
    }) {
        return Ok(());
    }
    let packages_by_name: BTreeMap<_, _> = packages
        .iter()
        .map(|package| (package.declaration.name.as_str(), package))
        .collect();
    for package in packages {
        for dependency in package
            .spec
            .dependencies
            .iter()
            .filter(|dependency| dependency.optional)
        {
            let Some(target) = packages_by_name.get(dependency.name.as_str()) else {
                continue;
            };
            if target
                .spec
                .satisfy_constraint(&dependency.constraint)
                .is_err()
            {
                return Err(PrayError::Resolution(format!(
                    "optional referral {} -> {} requires {}, but selected version is {}",
                    package.declaration.name,
                    dependency.name,
                    dependency.constraint,
                    target.spec.recorded_version()
                )));
            }
        }
    }
    Ok(())
}
