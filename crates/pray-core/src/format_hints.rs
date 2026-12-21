use super::PackageFormatHint;
use crate::destination::export_kind_matches_role;
use crate::manifest::ExportRole;
use crate::resolve::ResolvedProject;
use std::collections::BTreeMap;

pub fn classify_format_hints(project: &ResolvedProject) -> BTreeMap<String, PackageFormatHint> {
    let mut hints = BTreeMap::new();
    for package in &project.packages {
        let mut roles = Vec::new();
        let mut file_path = package.declaration.file.clone();
        for export_name in &package.selected_exports {
            let Some(export) = package.spec.exports.get(export_name) else {
                continue;
            };
            for role in [ExportRole::Fragment, ExportRole::Folder, ExportRole::File] {
                if export_kind_matches_role(&export.kind, role) && !roles.contains(&role) {
                    roles.push(role);
                }
            }
            if file_path.is_none() && export.kind == "file" {
                file_path = export
                    .default_path
                    .clone()
                    .or_else(|| Some(export_name.clone()));
            }
        }
        let ambiguous = roles.iter().any(|role| {
            package
                .spec
                .exports
                .values()
                .filter(|entry| export_kind_matches_role(&entry.kind, *role))
                .take(2)
                .count()
                > 1
        });
        let exports = if ambiguous {
            package.selected_exports.clone()
        } else {
            Vec::new()
        };
        hints.insert(
            package.declaration.name.clone(),
            PackageFormatHint {
                roles,
                file_path,
                exports,
            },
        );
    }
    hints
}
