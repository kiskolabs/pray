use super::LockedPackage;
use crate::package_reader::PackageReader;
use crate::package_spec::{parse_package_spec, PackageSpec};
use crate::paths::ProjectRelativePath;
use crate::{PrayError, PrayResult};
use std::path::Path;

impl LockedPackage {
    /// Inspect the installed copy without contacting the source or repairing the cache.
    pub fn installed_spec(&self, project_root: &Path) -> PrayResult<PackageSpec> {
        let relative = ProjectRelativePath::parse(&self.path)?;
        let (root, check) = crate::source_path::checked_directory(
            project_root,
            relative.as_str(),
            "locked package",
        )?;
        let mut reader = PackageReader::open(&root, Some(&check))?;
        let path = reader.discover()?;
        let text = reader.read_spec(&path)?;
        let spec = parse_package_spec(&text)?;
        if spec.name != self.name || spec.recorded_version() != self.version {
            return Err(PrayError::Integrity(format!(
                "installed package does not match {} {}",
                self.name, self.version
            )));
        }
        let files = crate::resolve_exports::load_resolved_files(&reader, &spec, &path, &text)?;
        if PackageSpec::tree_hash_from_file_bytes(&files)? != self.tree_hash {
            return Err(PrayError::Integrity(format!(
                "{} does not match the locked tree hash",
                self.name
            )));
        }
        if (relative.as_path().starts_with(".pray/cache/registry")
            || relative.as_path().starts_with(".pray/vendor"))
            && !crate::registry_cache::artifact_matches(&root, Some(&self.artifact_hash))
        {
            return Err(PrayError::Integrity(format!(
                "{} does not match the locked artifact receipt",
                self.name
            )));
        }
        check.verify(&root)?;
        Ok(spec)
    }
}
