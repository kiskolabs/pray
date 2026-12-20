use crate::{
    manifest::ManifestPackage,
    package_spec::PackageDependency,
    registry::{RegistryPackageMetadata, RegistryPackageVersion},
    registry_select::select_package_version,
    resolve_queue::ResolveQueue,
};
use std::path::Path;

const VERSIONS: [&str; 2] = ["1.0.0", "2.0.0"];

fn edge(target: &str, version: usize) -> PackageDependency {
    PackageDependency {
        name: target.to_owned(),
        constraint: VERSIONS[version].to_owned(),
        optional: false,
    }
}

#[path = "resolve_catalogs.rs"]
mod catalogs;

#[test]
fn shared_dependency_impossible_pinned_branch_does_not_restore_rejected_releases() {
    let path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../fixtures/resolver/path-package/Prayfile");
    let template = super::resolve_project(&path).unwrap().packages.remove(0);
    for load in [1, 10, 100] {
        for (extra, rule, budget) in [
            (["shared", "absent"], "1.0.0", load + 2),
            (["x", "y"], "1.0.0", load + 3),
            (["x", "y"], "*", 8 * load + 21),
        ] {
            let mut roots: Vec<_> = (0..load)
                .map(|i| ManifestPackage {
                    name: format!("p{i}"),
                    source: Some("dist".into()),
                    constraint: "*".into(),
                    ..Default::default()
                })
                .collect();
            for name in extra {
                roots.push(ManifestPackage {
                    name: name.into(),
                    source: Some("dist".into()),
                    constraint: rule.into(),
                    ..Default::default()
                });
            }
            let mut calls = 0;
            let result =
                ResolveQueue::seed(&roots).resolve_all(&roots, &Default::default(), |entry| {
                    calls += 1;
                    assert!(
                        calls <= budget,
                        "excessive lookups for {load} parents: {calls}"
                    );
                    let mut metadata = RegistryPackageMetadata {
                        name: entry.name.clone(),
                        versions: Vec::new(),
                    };
                    if entry.name != "absent" {
                        metadata.versions = VERSIONS
                            .map(|v| RegistryPackageVersion {
                                version: v.into(),
                                ..Default::default()
                            })
                            .to_vec();
                    }
                    let selected = select_package_version(&metadata, &entry.constraint, None)?;
                    let mut package = template.clone();
                    package.declaration = entry.clone();
                    package.spec.name = entry.name.clone();
                    package.spec.version = selected.version;
                    package.registry_latest_version = Some(VERSIONS[1].into());
                    if entry.name != "shared" {
                        package.spec.dependencies = vec![edge(
                            "shared",
                            match entry.name.as_str() {
                                "x" => 0,
                                "y" => 1,
                                _ => usize::from(package.spec.version == VERSIONS[1]),
                            },
                        )];
                    }
                    Ok(package)
                });
            assert!(!result.errors.is_empty());
            eprintln!("{load} changing parents, {extra:?} at {rule}, {calls} calls");
            if rule != "*" {
                assert_eq!(calls, budget);
            }
        }
    }
}

#[test]
fn shared_dependency_disjoint_repairs_keep_solutions_and_bound_lookups() {
    let path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../fixtures/resolver/path-package/Prayfile");
    let template = super::resolve_project(&path).unwrap().packages.remove(0);
    for count in [1, 2, 10, 20] {
        let roots: Vec<_> = (0..count)
            .flat_map(|group| {
                ["a", "b", "e"].map(|name| ManifestPackage {
                    name: format!("{name}{group}"),
                    source: Some("dist".into()),
                    constraint: if name == "e" { "1.0.0" } else { "*" }.into(),
                    ..Default::default()
                })
            })
            .collect();
        let mut calls = 0;
        let result = ResolveQueue::seed(&roots).resolve_all(&roots, &Default::default(), |entry| {
            calls += 1;
            let (name, suffix) = entry.name.split_at(1);
            let metadata = RegistryPackageMetadata {
                name: entry.name.clone(),
                versions: VERSIONS
                    .iter()
                    .map(|version| RegistryPackageVersion {
                        version: version.to_string(),
                        ..Default::default()
                    })
                    .collect(),
            };
            let version = select_package_version(&metadata, &entry.constraint, None)?.version;
            let mut package = template.clone();
            package.declaration = entry.clone();
            package.spec.name = entry.name.clone();
            package.registry_latest_version = Some(VERSIONS[1].into());
            let high = version == VERSIONS[1];
            package.spec.version = version;
            let link = |child, release| edge(&format!("{child}{suffix}"), release);
            package.spec.dependencies = match (name, high) {
                ("a", true) | ("b", false) => vec![link("c", 1)],
                ("a", false) => vec![link("c", 0), link("d", 1), link("x", 0)],
                ("b", true) => vec![link("c", 0)],
                ("e", _) => vec![link("d", 0)],
                _ => Vec::new(),
            };
            Ok(package)
        });
        eprintln!("{count} independent groups, {calls} lookups");
        assert!(result.errors.is_empty(), "{:?}", result.errors);
        assert!(calls <= 14 * count);
        assert_eq!(result.packages.len(), 5 * count);
        for package in result.packages {
            let expected = match &package.spec.name[..1] {
                "a" | "c" => VERSIONS[1],
                "b" | "d" | "e" => VERSIONS[0],
                _ => panic!("unused release remained selected"),
            };
            assert_eq!(package.spec.version, expected);
        }
    }
}
