use super::*;

fn requirements(mask: usize, parent: usize, release: usize) -> (usize, usize) {
    let pair = mask >> (4 * parent + 2 * release);
    (pair & 1, (pair >> 1) & 1)
}

#[test]
fn shared_dependency_two_parent_catalogs_match_exhaustive_assignments() {
    check_catalogs(
        &["a", "b"],
        &[&["a", "b", "d"], &["d", "b", "a"]],
        &[true, false],
        35,
        0..4,
        false,
    );
}

#[test]
fn shared_dependency_three_parents_match_exhaustive_assignments() {
    check_catalogs(
        &["a", "b", "e"],
        &[&["a", "b", "e"]],
        &[false],
        85,
        0..8,
        false,
    );
}

#[test]
fn shared_dependency_four_parents_with_a_common_pair() {
    let names = ["a", "b", "e", "f"];
    check_catalogs(&names, &[&names], &[false], 97, 0..1, true);
}

#[test]
#[ignore = "exhaustive four-parent catalog, run with --release"]
fn shared_dependency_four_parents_match_exhaustive_assignments() {
    let names = ["a", "b", "e", "f"];
    std::thread::scope(|scope| {
        for start in (0..16).step_by(4) {
            scope.spawn(move || {
                check_catalogs(&names, &[&names], &[false], 112, start..start + 4, false)
            });
        }
    });
}

fn check_catalogs(
    names: &[&str],
    orders: &[&[&str]],
    pins: &[bool],
    budget: usize,
    preferences: std::ops::Range<usize>,
    common_pair: bool,
) {
    let path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../fixtures/resolver/path-package/Prayfile");
    let template = crate::resolve::resolve_project(&path)
        .unwrap()
        .packages
        .remove(0);
    let versions = VERSIONS.map(|version| RegistryPackageVersion {
        version: version.into(),
        ..Default::default()
    });
    let mut maximum = 0;
    let mut feasible = 0;
    let mut cases = 0;
    let mut missed = Vec::new();
    let choices = 1 << names.len();
    // Two releases per parent, each fixing one bit for C and one for D.
    for mask in 0..(1 << (4 * names.len())) {
        if common_pair
            && !(0..names.len()).all(|i| (0..2).any(|j| requirements(mask, i, j) == (0, 0)))
        {
            continue;
        }
        for &pinned in pins {
            let assignments: Vec<usize> = (0..choices)
                .filter(|bits| {
                    let pair = requirements(mask, 0, bits & 1);
                    (!pinned || pair.1 == 0)
                        && (1..names.len()).all(|i| requirements(mask, i, (bits >> i) & 1) == pair)
                })
                .collect();
            for order in orders {
                let roots: Vec<_> = order
                    .iter()
                    .map(|&name| ManifestPackage {
                        name: name.into(),
                        source: Some("dist".into()),
                        constraint: if pinned && name == "d" { "=1.0.0" } else { "*" }.into(),
                        ..Default::default()
                    })
                    .collect();
                for preferred in preferences.clone() {
                    cases += 1;
                    let mut reads = 0;
                    let resolve = |entry: &ManifestPackage| {
                        reads += 1;
                        assert!(
                            reads <= budget,
                            "lookup budget exceeded for {mask}, {pinned}, {order:?}, {preferred}"
                        );
                        let parent = names.iter().position(|name| *name == entry.name);
                        let metadata = RegistryPackageMetadata {
                            name: entry.name.clone(),
                            versions: versions.to_vec(),
                        };
                        let prior = parent
                            .filter(|index| preferred & (1 << index) != 0)
                            .map(|_| VERSIONS[0]);
                        let version =
                            select_package_version(&metadata, &entry.constraint, prior)?.version;
                        let mut package = template.clone();
                        package.declaration = entry.clone();
                        package.spec.name = entry.name.clone();
                        package.registry_latest_version = Some(VERSIONS[1].into());
                        package.spec.dependencies = if let Some(index) = parent {
                            let (c, d) =
                                requirements(mask, index, usize::from(version == VERSIONS[1]));
                            vec![edge("c", c), edge("d", d)]
                        } else {
                            Vec::new()
                        };
                        package.spec.version = version;
                        Ok(package)
                    };
                    let result = ResolveQueue::seed(&roots).resolve_all(
                        &roots,
                        &Default::default(),
                        resolve,
                    );
                    maximum = maximum.max(reads);
                    feasible += usize::from(!assignments.is_empty());
                    if !result.errors.is_empty() {
                        if !assignments.is_empty() {
                            missed.push((mask, pinned, order, preferred));
                        }
                        continue;
                    }
                    let selected = |name| {
                        let package = result
                            .packages
                            .iter()
                            .find(|p| p.spec.name == name)
                            .unwrap();
                        VERSIONS
                            .iter()
                            .position(|v| *v == package.spec.version)
                            .unwrap()
                    };
                    assert_eq!(result.packages.len(), names.len() + 2);
                    let bits = names
                        .iter()
                        .enumerate()
                        .fold(0, |bits, (i, &name)| bits | (selected(name) << i));
                    assert!(assignments.contains(&bits));
                    assert_eq!(
                        (selected("c"), selected("d")),
                        requirements(mask, 0, bits & 1)
                    );
                    for (root, package) in roots.iter().zip(&result.packages) {
                        assert_eq!(root.name, package.declaration.name);
                        if root.name != "d" {
                            assert_eq!(root.constraint, package.declaration.constraint);
                        }
                    }
                }
            }
        }
    }
    eprintln!(
        "preferences {preferences:?}, {feasible} feasible of {cases}, {} missed, maximum {maximum} lookups",
        missed.len()
    );
    assert!(missed.is_empty(), "first refusal {:?}", missed.first());
}
