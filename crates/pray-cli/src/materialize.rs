use crate::archive_members::{append_unique_archive_file, PackageEncoder};
pub(crate) use pray_core::paths::remove_path_if_exists;
use pray_core::resolve::ResolvedPackage;
use pray_core::{PrayError, PrayResult};
use std::collections::BTreeSet;
use std::fs;
use std::path::{Path, PathBuf};

#[cfg(test)]
fn materialize_package_directory(
    package: &ResolvedPackage,
    output_directory: &Path,
) -> PrayResult<()> {
    materialize_vendor(package, output_directory, |_| Ok(()))
}

pub(crate) fn materialize_vendor(
    package: &ResolvedPackage,
    output_directory: &Path,
    snapshot: impl FnOnce(&Path) -> PrayResult<()>,
) -> PrayResult<()> {
    let (spec_path, spec) = package.verified_prayspec()?;
    let name = spec_path
        .file_name()
        .ok_or_else(|| PrayError::Integrity("missing prayspec filename".into()))?;
    let files = package.verified_package_files()?;
    pray_core::paths::write_package_output(output_directory, true, |staging| {
        fs::create_dir(staging)?;
        fs::write(staging.join("metadata.json"), package_metadata(package)?)?;
        fs::write(staging.join(name), spec)?;
        for (file, contents) in files {
            let path = staging.join(file);
            if let Some(parent) = path.parent() {
                fs::create_dir_all(parent)?;
            }
            fs::write(path, contents)?;
        }
        use std::io::Write;
        fs::File::create_new(staging.join(".pray-artifact-hash"))?
            .write_all(package.artifact_hash.as_bytes())?;
        snapshot(staging)
    })
}

pub(crate) fn write_package_archive(
    package: &ResolvedPackage,
    output_path: &Path,
) -> PrayResult<()> {
    pray_core::paths::write_package_output(output_path, false, |staging| {
        fs::write(staging, build_package_archive_bytes(package)?)?;
        Ok(())
    })
}

pub(crate) fn build_package_archive_bytes(package: &ResolvedPackage) -> PrayResult<Vec<u8>> {
    let metadata = package_metadata(package)?;
    let (prayspec_path, prayspec_bytes) = archive_prayspec_bytes(package)?;
    let prayspec_name = prayspec_path
        .file_name()
        .ok_or_else(|| PrayError::Integrity("missing prayspec filename".to_string()))?;
    let prayspec_member = Path::new(prayspec_name);
    let files = package.verified_package_files()?;
    let mut encoder = PackageEncoder::new()?;
    {
        let mut archive = tar::Builder::new(&mut encoder);
        let mut written_paths = BTreeSet::new();
        append_unique_archive_file(
            &mut archive,
            &mut written_paths,
            Path::new("metadata.json"),
            metadata.as_bytes(),
            prayspec_member,
        )?;
        append_unique_archive_file(
            &mut archive,
            &mut written_paths,
            prayspec_member,
            prayspec_bytes,
            prayspec_member,
        )?;
        for file in &package.spec.files {
            let content = files
                .get(file)
                .ok_or_else(|| PrayError::Integrity(format!("package file missing: {file}")))?;
            append_unique_archive_file(
                &mut archive,
                &mut written_paths,
                Path::new(file),
                content,
                prayspec_member,
            )?;
        }
        archive.finish()?;
    }

    encoder.finish()
}

pub(crate) fn archive_prayspec_bytes(package: &ResolvedPackage) -> PrayResult<(PathBuf, &[u8])> {
    let (path, bytes) = package.verified_prayspec()?;
    if package.spec.git_upstream.is_some() {
        if let Some(name) = path.file_name() {
            if package
                .spec
                .files
                .iter()
                .any(|entry| Path::new(entry) == Path::new(name))
            {
                return Err(PrayError::Integrity(
                    "Remove the package's prayspec from spec.files before publishing the Git fork."
                        .into(),
                ));
            }
        }
    }
    Ok((path, bytes))
}

pub(crate) fn package_metadata(package: &ResolvedPackage) -> PrayResult<String> {
    serde_json::to_string_pretty(&serde_json::json!({
        "name": package.declaration.name,
        "version": package.spec.version,
        "tree_hash": package.tree_hash,
        "artifact_hash": package.artifact_hash,
        "exports": package.spec.exports.keys().cloned().collect::<Vec<_>>(),
        "files": package.spec.files,
        "dependencies": package
            .spec
            .dependencies
            .iter()
            .map(|dependency| serde_json::json!({
                "name": dependency.name,
                "constraint": dependency.constraint,
                "optional": dependency.optional,
            }))
            .collect::<Vec<_>>(),
    }))
    .map_err(|error| PrayError::Manifest(error.to_string()))
}

#[cfg(test)]
mod tests;
