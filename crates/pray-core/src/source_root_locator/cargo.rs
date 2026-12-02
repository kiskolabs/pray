use super::{missing_host_package, HostPackageLocation};
use crate::{PrayError, PrayResult};
use serde::Deserialize;
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::process::Command;

#[derive(Deserialize)]
struct Metadata {
    packages: Vec<Package>,
}

#[derive(Deserialize)]
struct Package {
    name: String,
    manifest_path: PathBuf,
    version: String,
}

pub(crate) type CargoPackages = BTreeMap<String, Option<HostPackageLocation>>;

pub(super) fn locate(
    project_root: &Path,
    name: &str,
    cache: &mut Option<CargoPackages>,
) -> PrayResult<HostPackageLocation> {
    let packages =
        cache.get_or_insert_with(|| read_cargo_packages(project_root).unwrap_or_default());
    match packages.get(name) {
        Some(Some(location)) => Ok(location.clone()),
        Some(None) => Err(PrayError::Resolution(format!(
            "crate package {name} has multiple entries in the project install tree"
        ))),
        None => Err(missing_host_package("crate", name)),
    }
}

fn read_cargo_packages(project_root: &Path) -> Option<CargoPackages> {
    let output = Command::new("cargo")
        .args(["metadata", "--format-version", "1", "--frozen"])
        .current_dir(project_root)
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    let metadata: Metadata = serde_json::from_slice(&output.stdout).ok()?;
    let mut packages = BTreeMap::new();
    for package in metadata.packages {
        if let Some(root) = package
            .manifest_path
            .parent()
            .filter(|root| root.is_absolute())
        {
            let location = HostPackageLocation {
                install_root: root.to_path_buf(),
                version: Some(package.version),
            };
            packages
                .entry(package.name)
                .and_modify(|previous| *previous = None)
                .or_insert(Some(location));
        }
    }
    Some(packages)
}
