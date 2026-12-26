use crate::package_relation::{absolute_uri, uri_has_userinfo};
use crate::resolve::ResolvedPackage;
use crate::{PrayError, PrayResult};

fn is_license(file: &str) -> bool {
    file == "LICENSE"
        || file
            .strip_prefix("LICENSE-")
            .is_some_and(|suffix| !suffix.trim().is_empty() && !suffix.contains(['/', '\\']))
}

pub fn is_license_document(file: &str) -> bool {
    file == "NOTICE" || is_license(file)
}

#[derive(Default, Clone, Copy)]
pub enum ReleaseMode {
    #[default]
    Standard,
    Strict,
    MetadataOnly,
}

impl ResolvedPackage {
    pub fn check_release_license(&self, publish: bool, mode: ReleaseMode) -> PrayResult<()> {
        let strict = matches!(mode, ReleaseMode::Strict);
        let metadata_only = matches!(mode, ReleaseMode::MetadataOnly);
        let spec = &self.spec;
        spec.require_release_version()?;
        if publish {
            crate::paths::validate_registry_cache_identity(&self.declaration.name, &spec.version)?;
        }
        let required = publish || strict;
        let invalid = |reason: &str| PrayError::Manifest(format!("{}: {reason}", spec.name));
        let blank = |value: &Option<String>| value.as_ref().is_none_or(|v| v.trim().is_empty());
        if (required || metadata_only || spec.license.is_some()) && blank(&spec.license) {
            return Err(invalid(
                "set spec.license to the package license identifier",
            ));
        }
        if spec.license.is_some()
            && !spec.files.iter().any(|file| is_license(file))
            && !metadata_only
        {
            return Err(invalid("list LICENSE or LICENSE-* in spec.files"));
        }
        if required && spec.authors.iter().all(|v| v.trim().is_empty()) && blank(&spec.copyright) {
            return Err(invalid("declare spec.authors or spec.copyright"));
        }
        let converted = spec.upstream.is_some()
            || spec.git_upstream.is_some()
            || spec.upstream_uri.is_some()
            || spec.upstream_license.is_some()
            || spec.modified.is_some();
        if required && converted && blank(&spec.source_code_uri) {
            return Err(invalid("set spec.source_code_uri for a conversion or fork"));
        }
        for (field, uri) in [
            ("source_code_uri", &spec.source_code_uri),
            ("upstream_uri", &spec.upstream_uri),
            ("homepage", &spec.homepage),
            ("changelog_uri", &spec.changelog_uri),
        ] {
            if uri.as_ref().is_some_and(|value| {
                !absolute_uri(value)
                    || uri_has_userinfo(value)
                    || value.chars().any(|c| c.is_control() || c.is_whitespace())
            }) {
                return Err(invalid(&format!(
                    "use an absolute URI without credentials for spec.{field}"
                )));
            }
        }
        if spec
            .notice
            .as_ref()
            .is_some_and(|path| path != "NOTICE" || !spec.files.contains(path))
        {
            return Err(invalid(
                "spec.notice must point to NOTICE listed in spec.files",
            ));
        }
        if let Some(file) = &self.invalid_document {
            return Err(invalid(&format!("{file} must contain nonempty UTF-8 text")));
        }
        if strict {
            self.verify_directory()?;
            for entry in std::fs::read_dir(&self.root)? {
                let name = entry?.file_name();
                if let Some(file) = name.to_str().filter(|file| is_license_document(file)) {
                    if spec
                        .files
                        .binary_search_by(|path| path.as_str().cmp(file))
                        .is_err()
                    {
                        return Err(invalid(&format!("list {file} in spec.files")));
                    }
                }
            }
        }
        Ok(())
    }
}
