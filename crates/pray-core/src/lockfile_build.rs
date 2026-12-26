use super::*;

#[allow(clippy::too_many_arguments)]
pub fn build_lockfile(
    manifest_hash: String,
    environment: Option<String>,
    project_root: &Path,
    manifest_sources: &[crate::manifest::ManifestSource],
    manifest_targets: &[crate::manifest::ManifestTarget],
    rendered: &[RenderedTarget],
    packages: &[crate::resolve::ResolvedPackage],
    source_revisions: &std::collections::BTreeMap<String, String>,
    source_host_keys: &std::collections::BTreeMap<String, String>,
) -> Lockfile {
    Lockfile {
        prayfile_lock: "1".to_string(),
        spec: "0.1".to_string(),
        generated_by: format!("pray {}", env!("CARGO_PKG_VERSION")),
        manifest_hash,
        environment,
        source: manifest_sources
            .iter()
            .map(|source| LockSource {
                name: source.name.clone(),
                kind: source.kind.clone(),
                url: source.url.clone(),
                revision: source_revisions.get(&source.name).cloned(),
                host_key_fingerprint: source_host_keys.get(&source.name).cloned(),
            })
            .collect(),
        package: packages
            .iter()
            .map(|package| {
                let path = relative_lockfile_path(project_root, &package.root);
                LockedPackage {
                    name: package.declaration.name.clone(),
                    version: package.spec.recorded_version().to_string(),
                    source: package.declaration.source.clone(),
                    tree_hash: package.tree_hash.clone(),
                    artifact_hash: package.artifact_hash.clone(),
                    artifact: normalize_lockfile_artifact(
                        project_root,
                        &package.artifact,
                        &package.root,
                        &path,
                    ),
                    path,
                    exports: package.selected_exports.clone(),
                    dependencies: package
                        .spec
                        .dependencies
                        .iter()
                        .map(|dependency| dependency.name.clone())
                        .collect(),
                    signer_fingerprint: package.signer_fingerprint.clone(),
                    upstream: package.upstream.clone(),
                    git_upstream: package.git_upstream.clone(),
                }
            })
            .collect(),
        target: manifest_targets
            .iter()
            .map(|target| LockedTarget {
                name: target.name.clone(),
                outputs: target.outputs.clone(),
            })
            .collect(),
        managed_span: rendered
            .iter()
            .flat_map(|target| target.managed_spans.iter().cloned())
            .collect(),
        provisioned: Vec::new(),
    }
    .canonicalized()
}
