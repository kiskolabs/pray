use super::*;

/// How to handle path-owned Git forks without a locked base.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum GitImport {
    Standard,
    /// The caller attests that the local copy came from the pinned commit.
    Adopt,
}

pub fn resolve_project_in_context(
    manifest_path: &Path,
    project_root: &Path,
    options: &ResolveOptions,
) -> PrayResult<ResolvedProject> {
    resolve_project_with_git_import(manifest_path, project_root, options, GitImport::Standard)
}

pub fn resolve_project_with_git_import(
    manifest_path: &Path,
    project_root: &Path,
    options: &ResolveOptions,
    import: GitImport,
) -> PrayResult<ResolvedProject> {
    let manifest_text = crate::manifest::read_manifest_text(manifest_path)?;
    let manifest = crate::manifest::parse_manifest(&manifest_text)?;
    resolve_manifest(manifest_path, project_root, manifest, options, import)
}

pub fn resolve_manifest_in_context(
    manifest_path: &Path,
    project_root: &Path,
    manifest: Manifest,
    options: &ResolveOptions,
) -> PrayResult<ResolvedProject> {
    resolve_manifest(
        manifest_path,
        project_root,
        manifest,
        options,
        GitImport::Standard,
    )
}

fn resolve_manifest(
    manifest_path: &Path,
    project_root: &Path,
    manifest: Manifest,
    options: &ResolveOptions,
    import: GitImport,
) -> PrayResult<ResolvedProject> {
    let _session = crate::resolve_session::begin_resolution();
    let user_config = crate::config::load_user_config()?;
    let lockfile_path = project_root.join("Prayfile.lock");
    let lockfile_hints = match crate::lockfile::read_lockfile(&lockfile_path) {
        Ok(lockfile) => Some(lockfile),
        Err(PrayError::Io(error)) if error.kind() == std::io::ErrorKind::NotFound => None,
        Err(error) => return Err(error),
    };
    crate::environment::validate_environment(&manifest, options.environment.as_deref())?;
    let manifest_hash = manifest.manifest_hash()?;
    let sources = source_map(&manifest.sources);
    let mut selected = std::collections::BTreeSet::new();
    let scoped = options.refresh_source_revisions && !options.unlocked_packages.is_empty();
    if scoped {
        for entry in &manifest.packages {
            if !options.unlocked_packages.contains(&entry.name) {
                continue;
            }
            if entry.path.is_some() {
                selected.extend(
                    lockfile_hints
                        .iter()
                        .flat_map(|lock| &lock.package)
                        .filter(|p| p.name == entry.name)
                        .filter_map(|p| p.upstream.as_ref()?.source.clone()),
                );
            } else if entry.tarball.is_none() {
                selected.extend(implied_source_name(entry, &sources)?);
            }
        }
    }
    let host_sources = crate::resolve_host_sources::HostSourceSet::new(project_root, options);
    // Host-key discovery opens a connection. Selected SSH registries refuse
    // offline resolution before opening a session.
    let source_host_keys = if options.offline {
        BTreeMap::new()
    } else {
        prepare_pray_ssh_host_keys(&manifest.sources)?
    };
    // A required version may exist only in a newer revision of a second
    // catalog. Restart the whole graph once per newly admitted source so
    // siblings never resolve against different revisions of the same catalog.
    let (git_sources, outcome) = loop {
        let git_sources = crate::resolve_git_sources::GitSourceSet::new(
            project_root,
            &manifest.sources,
            lockfile_hints.as_ref(),
            options,
            scoped.then_some(&selected),
        );
        let mut additional = std::collections::BTreeSet::new();
        let mut queue = crate::resolve_queue::ResolveQueue::seed(&manifest.packages);
        let outcome = queue.resolve_all(&manifest.packages, &sources, |declaration| {
            let result = super::one::resolve_package(
                project_root,
                &sources,
                &git_sources,
                &host_sources,
                &user_config,
                declaration,
                lockfile_hints.as_ref(),
                options,
                import,
            );
            if scoped
                && result
                    .as_ref()
                    .is_err_and(|e| matches!(e, PrayError::Resolution(message) if resolution_may_benefit_from_git_source_refresh(message)))
                && !manifest.packages.iter().any(|root| {
                    root.name == declaration.name && root.constraint == declaration.constraint
                })
            {
                if let Some(name) = implied_source_name(declaration, &sources)? {
                    if sources.get(&name).is_some_and(|s| s.kind == "git") {
                        additional.insert(name);
                    }
                }
            }
            result
        });
        let count = selected.len();
        selected.extend(additional);
        if selected.len() == count {
            break (git_sources, outcome);
        }
    };

    if let Some(error) = outcome.contract_error {
        return Err(error);
    }
    if !outcome.errors.is_empty() {
        let message = outcome.errors.join("\n");
        return Err(if outcome.saw_network_error {
            PrayError::Network(message)
        } else {
            PrayError::Resolution(message)
        });
    }
    let packages = outcome.packages;
    if import == GitImport::Adopt
        && !packages
            .iter()
            .any(|p| p.git_upstream.is_some() && p.fork_changes.is_some())
    {
        return Err(PrayError::Resolution(
            "--adopt requires a first Git fork import with a commit pin".into(),
        ));
    }
    let mut local_files = Vec::new();
    let mut local_errors = Vec::new();
    for local in &manifest.local {
        if !crate::destination::local_is_compose_embed(&manifest, local) {
            continue;
        }
        match resolve_local_file(project_root, local) {
            Ok(resolved) => local_files.push(resolved),
            Err(error) => local_errors.push(format!("local {}: {error}", local.path)),
        }
    }
    if !local_errors.is_empty() {
        return Err(PrayError::Resolution(local_errors.join("\n")));
    }
    crate::resolve_deps::reject_dependency_cycles(&packages)?;
    crate::resolve_deps::validate_optional_referrals(&packages)?;
    Ok(ResolvedProject {
        manifest_path: manifest_path.to_path_buf(),
        project_root: project_root.to_path_buf(),
        manifest,
        manifest_hash,
        packages,
        local_files,
        source_revisions: {
            let mut revisions = git_sources.revisions();
            revisions.extend(host_sources.into_versions());
            revisions
        },
        source_host_keys,
        environment: options.environment.clone(),
    })
}
