use std::cell::RefCell;
use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};

#[derive(Clone, Copy)]
#[non_exhaustive]
pub enum ResolutionProgress {
    Resolving,
    CloningGitCatalog,
    FetchingGitCatalog,
    FetchingGitUpstream,
    WaitingForGitCache,
}

struct Session {
    progress: Option<fn(ResolutionProgress)>,
    revisions: BTreeMap<(String, String), String>,
    catalogs: BTreeSet<PathBuf>,
}

thread_local! {
    static CURRENT: RefCell<Option<Session>> = const { RefCell::new(None) };
}

struct Restore(Option<Session>);

impl Drop for Restore {
    fn drop(&mut self) {
        CURRENT.set(self.0.take());
    }
}

/// Share exact Git revisions across synchronous resolution passes of one project command.
/// Each pass still verifies trust and reads the requested catalog or fork path.
pub fn with_resolution_session<T>(
    progress: Option<fn(ResolutionProgress)>,
    operation: impl FnOnce() -> T,
) -> T {
    let _restore = enter(progress);
    operation()
}

fn enter(progress: Option<fn(ResolutionProgress)>) -> Restore {
    Restore(CURRENT.replace(Some(Session {
        progress,
        revisions: BTreeMap::new(),
        catalogs: BTreeSet::new(),
    })))
}

pub(crate) fn begin_resolution() -> Option<impl Drop> {
    let scope = CURRENT.with_borrow(Option::is_none).then(|| enter(None));
    report(ResolutionProgress::Resolving);
    scope
}

pub(crate) fn report(event: ResolutionProgress) {
    if let Some(progress) = CURRENT.with_borrow(|current| current.as_ref()?.progress) {
        progress(event);
    }
}

pub(crate) fn revision(url: &str, reference: &str) -> Option<String> {
    CURRENT.with_borrow(|current| {
        current
            .as_ref()?
            .revisions
            .get(&(url.into(), reference.into()))
            .cloned()
    })
}

pub(crate) fn remember(url: &str, reference: &str, revision: &str) {
    CURRENT.with_borrow_mut(|current| {
        if let Some(session) = current {
            session
                .revisions
                .insert((url.into(), reference.into()), revision.into());
        }
    });
}

pub(crate) fn refreshed_catalog(path: &Path) -> bool {
    CURRENT.with_borrow(|current| {
        current
            .as_ref()
            .is_some_and(|session| session.catalogs.contains(path))
    })
}

pub(crate) fn remember_catalog(path: &Path) {
    CURRENT.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.catalogs.insert(path.to_owned());
        }
    });
}
