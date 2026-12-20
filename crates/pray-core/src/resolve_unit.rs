use super::{discover_distribution_root, project_root_from_manifest};
use std::fs;
use std::path::Path;

#[test]
fn project_root_from_manifest_uses_cwd_for_bare_filename() {
    let root = project_root_from_manifest(Path::new("Prayfile"));
    assert_eq!(root, Path::new("."));
}

#[test]
fn project_root_from_manifest_uses_parent_directory() {
    let root = project_root_from_manifest(Path::new("examples/simple-project/Prayfile"));
    assert_eq!(root, Path::new("examples/simple-project"));
}

#[test]
fn discover_distribution_root_finds_root_and_prayers_subdirectory() {
    let workspace =
        std::env::temp_dir().join(format!("pray-discover-distribution-{}", std::process::id()));
    let _ = fs::remove_dir_all(&workspace);
    let repo_root = workspace.join("repo");
    let prayers_root = repo_root.join("prayers");
    fs::create_dir_all(prayers_root.join("v1/packages")).expect("prayers distribution");
    fs::create_dir_all(repo_root.join("v1/packages")).expect("root distribution");

    assert_eq!(
        discover_distribution_root(&repo_root),
        Some(repo_root.clone())
    );

    fs::remove_dir_all(repo_root.join("v1")).expect("remove root distribution");
    assert_eq!(discover_distribution_root(&repo_root), Some(prayers_root));
    let _ = fs::remove_dir_all(&workspace);
}

#[test]
fn discover_distribution_root_returns_none_without_registry_layout() {
    let workspace =
        std::env::temp_dir().join(format!("pray-discover-missing-{}", std::process::id()));
    let _ = fs::remove_dir_all(&workspace);
    let repo_root = workspace.join("repo");
    fs::create_dir_all(&repo_root).expect("repo root");
    assert_eq!(discover_distribution_root(&repo_root), None);
    let _ = fs::remove_dir_all(&workspace);
}

#[test]
fn shared_dependency_failure_costs_one_lookup_even_with_many_constraints() {
    use crate::{package_spec::PackageDependency, resolve_queue::ResolveQueue, PrayError};
    let path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../fixtures/resolver/path-package/Prayfile");
    let template = super::resolve_project(&path).unwrap().packages.remove(0);
    for load in [1, 10, 100] {
        let roots: Vec<_> = (0..load)
            .map(|index| crate::manifest::ManifestPackage {
                name: format!("sample/p{index}"),
                ..template.declaration.clone()
            })
            .collect();
        let mut reads = 0;
        let mut queue = ResolveQueue::seed(&roots);
        let outcome = queue.resolve_all(&roots, &Default::default(), |declaration| {
            if declaration.name == "sample/common" {
                reads += 1;
                return Err(PrayError::Network("unavailable".into()));
            }
            let mut package = template.clone();
            package.declaration = declaration.clone();
            package.spec.dependencies = vec![PackageDependency {
                name: "sample/common".into(),
                constraint: if declaration.name == "sample/p0" {
                    "1.0.0"
                } else {
                    "~> 1.0"
                }
                .into(),
                optional: false,
            }];
            Ok(package)
        });
        assert!(outcome.saw_network_error);
        assert_eq!(
            reads, 1,
            "{load} parents retried the same unavailable package"
        );
        assert_eq!(outcome.errors.len(), 1);
    }
}

#[test]
fn shared_dependency_reselection_only_reloads_the_invalid_release() {
    use crate::{
        manifest::ManifestPackage, package_spec::PackageDependency, resolve_queue::ResolveQueue,
    };

    let path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../fixtures/resolver/path-package/Prayfile");
    let template = super::resolve_project(&path).unwrap().packages.remove(0);
    for load in [1, 10, 100] {
        let roots: Vec<_> = (0..=load)
            .map(|index| ManifestPackage {
                name: format!("sample/p{index}"),
                constraint: "*".into(),
                source: Some("dist".into()),
                ..Default::default()
            })
            .collect();
        let mut reads = 0;
        let outcome =
            ResolveQueue::seed(&roots).resolve_all(&roots, &Default::default(), |entry| {
                reads += 1;
                let mut package = template.clone();
                package.declaration = entry.clone();
                package.spec.name = entry.name.clone();
                package.registry_latest_version = Some("2.0.0".into());
                package.spec.version = if entry.constraint == "*" {
                    "2.0.0"
                } else {
                    "1.0.0"
                }
                .into();
                if entry.name != "sample/p0" {
                    package.spec.dependencies.push(PackageDependency {
                        name: "sample/p0".into(),
                        constraint: "~> 1.0".into(),
                        optional: false,
                    });
                }
                Ok(package)
            });
        assert!(outcome.errors.is_empty(), "{:?}", outcome.errors);
        assert_eq!(outcome.packages.len(), roots.len());
        assert_eq!(outcome.packages[0].spec.version, "1.0.0");
        assert_eq!(reads, roots.len() + 1);
    }
}

#[test]
fn shared_dependency_conflict_never_reopens_exact_parent_pins() {
    use crate::{
        manifest::ManifestPackage, package_spec::PackageDependency, resolve_queue::ResolveQueue,
        PrayError,
    };
    let path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../fixtures/resolver/path-package/Prayfile");
    let template = super::resolve_project(&path).unwrap().packages.remove(0);
    let lookups = [1, 10, 100].map(|load| {
        let roots: Vec<_> = (0..load)
            .map(|i| ManifestPackage {
                name: format!("sample/p{i}"),
                constraint: "1.0.0".into(),
                source: Some("dist".into()),
                ..Default::default()
            })
            .collect();
        let mut reads = 0;
        let result = ResolveQueue::seed(&roots).resolve_all(&roots, &Default::default(), |entry| {
            reads += 1;
            if entry.name == "sample/common" || entry.constraint != "1.0.0" {
                return Err(PrayError::Resolution(
                    crate::registry_select::no_version_message(&entry.name, &entry.constraint),
                ));
            }
            let mut package = template.clone();
            package.declaration = entry.clone();
            package.spec.name = entry.name.clone();
            package.spec.version = "1.0.0".into();
            package.registry_latest_version = Some("1.0.0".into());
            package.spec.dependencies = vec![PackageDependency {
                name: "sample/common".into(),
                constraint: "2.0.0".into(),
                optional: false,
            }];
            Ok(package)
        });
        assert_eq!(result.errors.len(), 1);
        reads
    });
    assert_eq!(lookups, [2, 11, 101]);
}

#[test]
fn shared_dependency_repairs_incompatible_roots_together_and_stops_on_io_failure() {
    use crate::{
        manifest::ManifestPackage, package_spec::PackageDependency, resolve_queue::ResolveQueue,
        PrayError,
    };
    let path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../fixtures/resolver/path-package/Prayfile");
    let template = super::resolve_project(&path).unwrap().packages.remove(0);
    for (load, fail) in [(1, false), (10, false), (100, false), (10, true)] {
        let mut roots: Vec<_> = (0..load)
            .map(|index| ManifestPackage {
                name: format!("sample/p{index}"),
                constraint: "*".into(),
                source: Some("dist".into()),
                ..Default::default()
            })
            .collect();
        roots.push(ManifestPackage {
            name: "sample/common".into(),
            constraint: "=1.0.0".into(),
            source: Some("dist".into()),
            ..Default::default()
        });
        let mut reads = 0;
        let result = ResolveQueue::seed(&roots).resolve_all(&roots, &Default::default(), |entry| {
            reads += 1;
            let common = entry.name == "sample/common";
            let version = if !common && entry.constraint == "*" {
                "2.0.0"
            } else {
                "1.0.0"
            };
            if !crate::constraint::version_satisfies(version, &entry.constraint)? {
                return Err(PrayError::Resolution(
                    crate::registry_select::no_version_message(&entry.name, &entry.constraint),
                ));
            }
            if fail && !common && version == "1.0.0" {
                return Err(PrayError::Network("archive unavailable".into()));
            }
            let mut package = template.clone();
            package.declaration = entry.clone();
            package.spec.name = entry.name.clone();
            package.spec.version = version.into();
            package.registry_latest_version = Some("2.0.0".into());
            if !common {
                package.spec.dependencies = vec![PackageDependency {
                    name: "sample/common".into(),
                    constraint: version.into(),
                    optional: false,
                }];
            }
            Ok(package)
        });
        if fail {
            assert!(result.saw_network_error);
            assert_eq!(reads, load + 2);
        } else {
            assert!(result.errors.is_empty(), "{:?}", result.errors);
            assert_eq!(result.packages.len(), roots.len());
            assert!(result
                .packages
                .iter()
                .all(|package| package.spec.version == "1.0.0"));
            assert!(result.packages[..load]
                .iter()
                .all(|package| package.declaration.constraint == "*"));
            assert_eq!(reads, 2 * load + 2);
        }
    }
}

#[test]
fn shared_dependency_repeated_late_conflict_in_a_cycle_stops() {
    use crate::{
        manifest::ManifestPackage, package_spec::PackageDependency, resolve_queue::ResolveQueue,
    };
    let path =
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../fixtures/resolver/path-package/Prayfile");
    let template = super::resolve_project(&path).unwrap().packages.remove(0);
    let roots = ["sample/a", "sample/b"].map(|name| ManifestPackage {
        name: name.into(),
        constraint: "*".into(),
        source: Some("dist".into()),
        ..Default::default()
    });
    let mut reads = 0;
    let result = ResolveQueue::seed(&roots).resolve_all(&roots, &Default::default(), |entry| {
        reads += 1;
        let mut package = template.clone();
        package.declaration = entry.clone();
        package.spec.name = entry.name.clone();
        package.spec.version = "2.0.0".into();
        package.registry_latest_version = Some("2.0.0".into());
        let first = entry.name == "sample/a";
        package.spec.dependencies = vec![PackageDependency {
            name: if first { "sample/b" } else { "sample/a" }.into(),
            constraint: if first { "*" } else { "1.0.0" }.into(),
            optional: false,
        }];
        Ok(package)
    });
    assert_eq!(result.errors.len(), 1);
    assert_eq!(reads, 2);
}
