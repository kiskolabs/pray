use crate::client_trust::{
    best_rule, effective_trust_home, enforce_source_trust, gate_git_source, is_remote_git_url,
    load_policy,
};
use crate::git_upstream::{validate_commit, GitPin, GitUpstream, LockedGitUpstream};
use crate::git_upstream_command::{fork_git, git_text};
use crate::package_spec::PackageSpec;
use crate::resolve_git::{
    global_git_cache_directory, global_git_cache_ready, mark_git_cache_ready,
};
use crate::resolve_git_lock::{acquire_git_cache_lock, GitCacheLock};
use crate::resolve_session::{self, report, ResolutionProgress};
use crate::{PrayError, PrayResult};
use std::collections::BTreeMap;
use std::path::{Path, PathBuf};

#[path = "git_upstream_backup.rs"]
mod backup;

pub(crate) struct GitSnapshot {
    pub lock: LockedGitUpstream,
    pub files: BTreeMap<String, Vec<u8>>,
}

pub(crate) struct GitUpstreamCache<'a> {
    db: PathBuf,
    home: PathBuf,
    spec: &'a GitUpstream,
    _guard: GitCacheLock,
}

impl<'a> GitUpstreamCache<'a> {
    pub(crate) fn open(spec: &'a GitUpstream) -> PrayResult<Self> {
        let current_directory = std::env::current_dir()?;
        let home = current_directory.join(effective_trust_home()?);
        if load_policy(&home)?.is_some_and(|policy| !best_rule(&policy, &spec.url).allow) {
            return Err(PrayError::Integrity(
                "Git upstream source is blocked by trust policy".into(),
            ));
        }
        let db =
            current_directory.join(global_git_cache_directory(&spec.url).ok_or_else(|| {
                PrayError::Resolution("Git object cache is not configured".into())
            })?);
        let guard = acquire_git_cache_lock(&db)?;
        Ok(Self {
            db,
            home,
            spec,
            _guard: guard,
        })
    }

    pub(crate) fn locked(
        &self,
        locked: &LockedGitUpstream,
        offline: bool,
    ) -> PrayResult<GitSnapshot> {
        locked.check_mapping(self.spec)?;
        let snapshot = match self.read(&locked.commit) {
            Ok(snapshot) => snapshot,
            Err(error) if offline => return Err(error),
            Err(_) => {
                report(ResolutionProgress::FetchingGitUpstream);
                self.initialize(&locked.commit)?;
                self.fetch(&self.spec.url, &locked.commit, false, true)?;
                self.read(&locked.commit)?
            }
        };
        self.verify_locked(locked, &snapshot)?;
        Ok(snapshot)
    }

    pub(crate) fn selected(&self, offline: bool) -> PrayResult<GitSnapshot> {
        let revspec = self.spec.pin.revspec();
        if let GitPin::Commit(commit) = &self.spec.pin {
            if let Ok(snapshot) = self.read(commit) {
                self.trust(&snapshot.lock.commit)?;
                return Ok(snapshot);
            }
        }
        if offline {
            return Err(PrayError::Resolution(
                "the selected Git upstream is unavailable offline".into(),
            ));
        }
        if let Some(commit) = resolve_session::revision(&self.spec.url, &revspec) {
            self.trust(&commit)?;
            return self.read(&commit);
        }
        report(ResolutionProgress::FetchingGitUpstream);
        if !global_git_cache_ready(&self.db) {
            let object = match &self.spec.pin {
                GitPin::Commit(commit) => commit.clone(),
                _ => {
                    let output = git_text(
                        self.db.parent().unwrap(),
                        &["ls-remote", "--refs", "--", &self.spec.url, &revspec],
                        false,
                    )
                    .map_err(|_| {
                        PrayError::Resolution(format!("could not query Git upstream ref {revspec}"))
                    })?;
                    output
                        .lines()
                        .find_map(|line| {
                            let (object, reference) = line.split_once('\t')?;
                            (reference == revspec).then(|| object.to_owned())
                        })
                        .ok_or_else(|| {
                            PrayError::Resolution(format!(
                                "Git upstream ref {revspec} was not found"
                            ))
                        })?
                }
            };
            self.initialize(&object)?;
        }
        self.fetch(&self.spec.url, &revspec, false, false)?;
        let commit = git_text(
            &self.db,
            &["rev-parse", "--verify", "FETCH_HEAD^{commit}"],
            true,
        )?;
        if matches!(&self.spec.pin, GitPin::Commit(expected) if *expected != commit) {
            return Err(PrayError::Integrity(
                "Git revision is not the selected commit".into(),
            ));
        }
        self.trust(&commit)?;
        let snapshot = match self.read(&commit) {
            Err(PrayError::Resolution(_)) => {
                self.fetch(&self.spec.url, &commit, false, true)?;
                self.read(&commit)
            }
            result => result,
        }?;
        resolve_session::remember(&self.spec.url, &revspec, &commit);
        Ok(snapshot)
    }

    pub(crate) fn recover(
        &self,
        locked: &LockedGitUpstream,
        backup: Option<&Path>,
    ) -> PrayResult<()> {
        locked.check_mapping(self.spec)?;
        if let Some(path) = backup {
            self.restore_backup(locked, path)?;
        } else {
            self.locked(locked, false)?;
        }
        self.retain(&locked.commit)
    }

    pub(crate) fn retain(&self, commit: &str) -> PrayResult<()> {
        let reference = format!("refs/pray/fork-bases/{commit}");
        if let Ok(current) = git_text(&self.db, &["rev-parse", "--verify", &reference], true) {
            if current == commit {
                return Ok(());
            }
            return Err(PrayError::Integrity(format!(
                "retained Git base {commit} has a different object ID"
            )));
        }
        let missing = "0".repeat(commit.len());
        git_text(
            &self.db,
            &["update-ref", &reference, commit, &missing],
            true,
        )?;
        Ok(())
    }

    pub(crate) fn ensure_ancestor(&self, base: &str, next: &str) -> PrayResult<()> {
        git_text(&self.db, &["merge-base", "--is-ancestor", base, next], true)
            .map(|_| ())
            .map_err(|_| {
                PrayError::Integrity(format!(
                    "Git commit {next} does not descend from locked commit {base}"
                ))
            })
    }

    fn read(&self, commit: &str) -> PrayResult<GitSnapshot> {
        validate_commit(commit)?;
        if !global_git_cache_ready(&self.db) {
            return Err(PrayError::Resolution(format!(
                "Git commit {commit} is unavailable in the cache"
            )));
        }
        self.read_at(&self.db, commit)
    }

    fn read_at(&self, repository: &Path, commit: &str) -> PrayResult<GitSnapshot> {
        let actual = git_text(
            repository,
            &["rev-parse", "--verify", &format!("{commit}^{{commit}}")],
            true,
        )?;
        if actual != commit {
            return Err(PrayError::Integrity(
                "locked Git object is not the exact commit".into(),
            ));
        }
        let files = crate::git_upstream_tree::read_tree(repository, commit, &self.spec.path)?;
        let tree_hash = PackageSpec::tree_hash_from_file_bytes(&files)?;
        Ok(GitSnapshot {
            lock: LockedGitUpstream {
                url: self.spec.url.clone(),
                path: self.spec.path.clone(),
                into: self.spec.into.clone(),
                commit: commit.into(),
                tree_hash,
            },
            files,
        })
    }

    fn verify_locked(&self, locked: &LockedGitUpstream, snapshot: &GitSnapshot) -> PrayResult<()> {
        self.trust(&locked.commit)?;
        if snapshot.lock.tree_hash != locked.tree_hash {
            return Err(PrayError::Integrity(
                "locked Git upstream tree hash mismatch".into(),
            ));
        }
        Ok(())
    }

    fn trust(&self, commit: &str) -> PrayResult<()> {
        self.trust_at(&self.db, commit)
    }

    fn trust_at(&self, repository: &Path, commit: &str) -> PrayResult<()> {
        if is_remote_git_url(&self.spec.url) {
            gate_git_source(&self.home, &self.spec.url, repository, Some(commit))
        } else {
            enforce_source_trust(&self.home, &self.spec.url, repository, Some(commit))
        }
    }

    fn initialize(&self, expected: &str) -> PrayResult<()> {
        validate_commit(expected)?;
        if !global_git_cache_ready(&self.db) {
            crate::git_upstream_command::initialize_bare(&self.db, expected)?;
            mark_git_cache_ready(&self.db)?;
        }
        Ok(())
    }

    fn fetch(
        &self,
        source: &str,
        revision: &str,
        local_only: bool,
        refetch: bool,
    ) -> PrayResult<()> {
        fetch_into(&self.db, source, revision, local_only, refetch)
    }
}

fn fetch_into(
    db: &Path,
    source: &str,
    revision: &str,
    local_only: bool,
    refetch: bool,
) -> PrayResult<()> {
    let mut arguments = vec![
        "fetch",
        "--no-tags",
        "--no-auto-gc",
        "--no-recurse-submodules",
        "--no-filter",
    ];
    if db.join("shallow").is_file() && !local_only {
        arguments.push("--unshallow");
    }
    if refetch && !local_only {
        arguments.push("--refetch");
    }
    arguments.extend(["--", source, revision]);
    let mut command = fork_git(db, local_only);
    if local_only {
        command.env("GIT_ALLOW_PROTOCOL", "file");
    }
    if command.args(arguments).output()?.status.success() {
        return Ok(());
    }
    Err(PrayError::Resolution(format!(
        "could not fetch Git revision {revision}"
    )))
}
