use super::{ResolvedPackage, ResolvedProject};
use crate::hashing::sha256_hex;
use crate::lockfile::{LockedPackage, Lockfile};
use crate::package_spec::parse_package_spec;
use crate::update_preview::{Package, Pin, UpdatePlan};
use crate::{PrayError, PrayResult};

fn digest(hash: &str) -> Option<String> {
    Some(hash.trim_start_matches("sha256:").to_owned())
}

fn pin(entry: &LockedPackage, constraint: &str) -> Pin {
    if let Some(git) = &entry.git_upstream {
        return Pin {
            commit: Some(git.commit.clone()),
            tree: digest(&git.tree_hash),
            constraint: None,
            version: None,
            artifact: None,
        };
    }
    let (version, tree, artifact) = match &entry.upstream {
        Some(pin) => (&pin.version, &pin.tree_hash, &pin.artifact_hash),
        None => (&entry.version, &entry.tree_hash, &entry.artifact_hash),
    };
    Pin {
        commit: None,
        tree: digest(tree),
        artifact: digest(artifact),
        constraint: Some(constraint.to_owned()),
        version: Some(version.clone()),
    }
}

impl ResolvedPackage {
    fn verify_local(&self, applied: bool) -> PrayResult<()> {
        if self.declaration.path.is_none() {
            return Ok(());
        }
        self.verify_directory()?;
        let spec_path = crate::paths::find_prayspec_file(&self.root)?;
        let changed = || {
            PrayError::Integrity(format!(
                "{} changed. Run `pray plan` again.",
                self.declaration.name
            ))
        };
        let expected = self
            .fork_changes
            .as_ref()
            .filter(|_| applied)
            .map_or(&self.spec_before, |changes| &changes.next_spec);
        if crate::source_path::read_spec(&self.root, &spec_path)? != *expected {
            return Err(changed());
        }
        if let Some(changes) = &self.fork_changes {
            changes.verify(&self.root, applied)?;
        } else {
            let files = crate::resolve_exports::load_package_file_bytes(&self.root, &self.spec)?;
            if crate::package_spec::PackageSpec::tree_hash_from_file_bytes(&files)?
                != self.tree_hash
            {
                return Err(changed());
            }
        }
        Ok(())
    }
}

fn package_index(
    lock: Option<&Lockfile>,
) -> std::collections::HashMap<(&str, Option<&str>), &LockedPackage> {
    lock.into_iter()
        .flat_map(|lock| &lock.package)
        .map(|entry| ((entry.name.as_str(), entry.source.as_deref()), entry))
        .collect()
}

impl ResolvedProject {
    pub fn update_plan(
        &self,
        before: &str,
        after: &str,
        lock: Option<&str>,
        updated: &Lockfile,
        selected: Option<&str>,
    ) -> PrayResult<UpdatePlan> {
        let previous = lock.map(crate::lockfile::parse_lockfile).transpose()?;
        let original = crate::manifest::parse_manifest(before)?;
        let old_entries = package_index(previous.as_ref());
        let new_entries = package_index(Some(updated));
        let mut packages = Vec::new();
        for package in &self.packages {
            let declaration = &package.declaration;
            let name = &declaration.name;
            let key = (name.as_str(), declaration.source.as_deref());
            let old = old_entries.get(&key).copied();
            let new = new_entries.get(&key).copied();
            if selected.is_some_and(|s| s != name)
                && package.fork_changes.is_none()
                && old.map(|p| &p.version) == new.map(|p| &p.version)
            {
                continue;
            }
            let old_spec = parse_package_spec(&package.spec_before)?;
            let previous_constraint = old_spec
                .upstream
                .as_ref()
                .map(|u| &u.constraint)
                .or_else(|| {
                    original
                        .packages
                        .iter()
                        .find(|p| p.name == *name)
                        .map(|p| &p.constraint)
                })
                .unwrap_or(&declaration.constraint);
            let constraint = package
                .spec
                .upstream
                .as_ref()
                .map_or(&declaration.constraint, |u| &u.constraint);
            let changes = package.fork_changes.as_ref();
            let next = changes.map_or(&package.spec_before, |c| &c.next_spec);
            packages.push(Package {
                name: name.clone(),
                source: package
                    .upstream
                    .as_ref()
                    .and_then(|u| u.source.clone())
                    .or_else(|| declaration.source.clone()),
                from: old.map(|p| pin(p, previous_constraint)),
                to: new.map(|p| pin(p, constraint)),
                spec_before: Some(sha256_hex(package.spec_before.as_bytes())),
                spec_after: Some(sha256_hex(next.as_bytes())),
                paths: changes.map(|c| c.actions.clone()).unwrap_or_default(),
            });
        }
        Ok(UpdatePlan {
            version: 1,
            manifest_before: sha256_hex(before.as_bytes()),
            manifest_after: sha256_hex(after.as_bytes()),
            lock_before: lock.map(|s| sha256_hex(s.as_bytes())),
            packages,
        })
    }

    pub fn verify_update_inputs(&self) -> PrayResult<()> {
        self.verify_update(false)
    }

    pub fn verify_update_result(&self) -> PrayResult<()> {
        self.verify_update(true)
    }

    fn verify_update(&self, applied: bool) -> PrayResult<()> {
        for package in &self.packages {
            package.verify_local(applied)?;
        }
        Ok(())
    }

    pub fn update_diff(&self) -> String {
        crate::update_diff::format_diffs(
            self.packages
                .iter()
                .filter_map(|p| p.fork_changes.as_ref())
                .flat_map(|changes| {
                    changes.actions.iter().filter_map(|action| {
                        let edit = changes.edits.get(&action.path)?;
                        Some((action, edit.before.as_deref(), edit.after.as_deref()))
                    })
                }),
        )
    }
}
