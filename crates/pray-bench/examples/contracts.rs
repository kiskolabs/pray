//! Evaluate externally generated RFC vectors with the real library.
use pray_core::{
    constraint::version_satisfies,
    embed::resolve_project,
    package_license::ReleaseMode,
    registry::{select_package_version_for_test, RegistryPackageMetadata, RegistryPackageVersion},
    PrayError,
};
use serde_json::{json, Value};
use std::path::Path;

fn select(case: &Value) -> Result<Option<String>, PrayError> {
    let rows = case[0].as_array().unwrap();
    let metadata = RegistryPackageMetadata {
        name: "sample/base".into(),
        versions: rows
            .iter()
            .map(|row| RegistryPackageVersion {
                version: row[0].as_str().unwrap().into(),
                yanked: row[1].as_bool().unwrap(),
                ..Default::default()
            })
            .collect(),
    };
    match select_package_version_for_test(&metadata, case[1].as_str().unwrap(), case[2].as_str()) {
        Ok(v) => Ok(Some(v.version)),
        Err(PrayError::Resolution(msg)) if msg.starts_with("no registry version for ") => Ok(None),
        Err(error) => Err(error),
    }
}

fn releases(manifest: &str) -> Result<Vec<bool>, PrayError> {
    use ReleaseMode::{MetadataOnly, Standard, Strict};
    let project = resolve_project(Path::new(manifest))?;
    let [entry] = project.packages.as_slice() else {
        panic!("expected one package")
    };
    let mut results = Vec::new();
    for publish in [false, true] {
        for mode in [Standard, MetadataOnly, Strict] {
            results.push(match entry.check_release_license(publish, mode) {
                Ok(()) => true,
                Err(PrayError::Manifest(_)) => false,
                Err(error) => return Err(error),
            });
        }
    }
    Ok(results)
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let input: Value = serde_json::from_reader(std::io::stdin().lock())?;
    let mut ranges = Vec::new();
    for pair in input["ranges"].as_array().unwrap() {
        ranges.push(version_satisfies(
            pair[0].as_str().unwrap(),
            pair[1].as_str().unwrap(),
        )?);
    }
    let catalogs = input["catalogs"]
        .as_array()
        .unwrap()
        .iter()
        .map(select)
        .collect::<Result<Vec<_>, _>>()?;
    let mut packages = Vec::new();
    for path in input["packages"].as_array().unwrap() {
        packages.push(releases(path.as_str().unwrap())?);
    }
    println!(
        "{}",
        json!({"ranges":ranges,"catalogs":catalogs,"packages":packages})
    );
    Ok(())
}
