use pray_core::client_trust::effective_trust_home;
use pray_core::{PrayError, PrayResult};
use serde::{Deserialize, Serialize};
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SessionFile {
    pub server_url: String,
    pub email: String,
    pub token: String,
    pub kind: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub signer_fingerprint: Option<String>,
}

#[derive(Serialize, Deserialize)]
#[serde(untagged)]
enum SessionDocument {
    Single(SessionFile),
    Multiple { sessions: Vec<SessionFile> },
}

pub fn persist_session(root: &Path, session: SessionFile) -> PrayResult<SessionFile> {
    let path = prepare_session_path(root)?;
    let mut sessions = load_sessions(&path)?.unwrap_or_default();
    sessions.retain(|existing| existing.server_url != session.server_url);
    sessions.push(session.clone());
    write_sessions(&path, sessions)?;
    Ok(session)
}

pub(crate) fn load_latest_session(root: &Path) -> PrayResult<Option<SessionFile>> {
    let path = match prepare_session_path(root) {
        Err(PrayError::Unsupported(_)) => return Ok(None),
        result => result?,
    };
    Ok(load_sessions(&path)?.and_then(|sessions| {
        sessions
            .into_iter()
            .rev()
            .find(|session| !session.email.trim().is_empty())
    }))
}

fn prepare_session_path(root: &Path) -> PrayResult<PathBuf> {
    let path = effective_trust_home()?.join("session.json");
    let legacy = root.join(".pray/session.json");
    if legacy.is_file() {
        let directory = root.join(".pray");
        if pray_core::paths::redirected(&fs::symlink_metadata(&directory)?) {
            return Err(PrayError::Integrity(
                "cannot migrate a session through a linked directory".into(),
            ));
        }
        if path.try_exists()? && fs::canonicalize(&path)? == fs::canonicalize(&legacy)? {
            return Ok(path);
        }
        let current = load_sessions(&path)?.unwrap_or_default();
        let mut sessions = load_sessions(&legacy)?.unwrap_or_default();
        sessions.retain(|old| {
            !current
                .iter()
                .any(|entry| entry.server_url == old.server_url)
        });
        sessions.extend(current);
        write_sessions(&path, sessions)?;
        fs::remove_file(legacy)?;
    }
    Ok(path)
}

fn load_sessions(path: &Path) -> PrayResult<Option<Vec<SessionFile>>> {
    let text = match pray_core::render::read_destination_text(path) {
        Ok(text) => text,
        Err(PrayError::Io(error)) if error.kind() == std::io::ErrorKind::NotFound => {
            return Ok(None)
        }
        Err(_) => return Err(PrayError::Integrity("cannot read the saved session".into())),
    };
    let document: SessionDocument = serde_json::from_str(&text).map_err(|_| PrayError::Parse {
        kind: "session file",
        message: "invalid session data".into(),
    })?;
    Ok(Some(match document {
        SessionDocument::Single(session) => vec![session],
        SessionDocument::Multiple { sessions } => sessions,
    }))
}

fn write_sessions(path: &Path, mut sessions: Vec<SessionFile>) -> PrayResult<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let document = if sessions.len() == 1 {
        SessionDocument::Single(sessions.remove(0))
    } else {
        SessionDocument::Multiple { sessions }
    };
    let bytes = format!(
        "{}\n",
        serde_json::to_string_pretty(&document)
            .map_err(|error| PrayError::Manifest(error.to_string()))?
    );
    let temporary = path.with_extension(format!("tmp-{}", std::process::id()));
    let mut options = OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let mut file = options.open(&temporary)?;
    let result = (|| {
        file.write_all(bytes.as_bytes())?;
        file.sync_all()?;
        drop(file);
        fs::rename(&temporary, path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(temporary);
    }
    Ok(result?)
}
