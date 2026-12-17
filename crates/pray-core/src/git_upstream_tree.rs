use crate::git_upstream::{validate_commit, validate_subtree_path};
use crate::git_upstream_command::{fork_git, git_text};
use crate::package_upstream::is_identity_path;
use crate::resource_limits::{
    MAX_ARCHIVE_ENTRIES, MAX_ARCHIVE_ENTRY_BYTES, MAX_ARCHIVE_TOTAL_BYTES,
};
use crate::{PrayError, PrayResult};
use std::collections::BTreeMap;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::Path;
use std::process::Stdio;

pub(crate) fn read_tree(
    db: &Path,
    commit: &str,
    path: &str,
) -> PrayResult<BTreeMap<String, Vec<u8>>> {
    let target = format!("{commit}:{path}");
    if git_text(db, &["cat-file", "-t", &target], true)? != "tree" {
        return Err(PrayError::Integrity(format!(
            "Git upstream path {path} is not a directory"
        )));
    }
    let entries = tree_entries(db, &target)?;
    let mut child = fork_git(db, true)
        .args(["cat-file", "--batch"])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()?;
    let mut input = child.stdin.take().unwrap();
    let mut output = BufReader::new(child.stdout.take().unwrap());
    let result = read_blobs(entries, &mut input, &mut output);
    drop(input);
    drop(output);
    if result.is_err() {
        let _ = child.kill();
    }
    let status = child.wait()?;
    if result.is_ok() && !status.success() {
        return Err(PrayError::Resolution(
            "Git could not read the upstream files".into(),
        ));
    }
    result
}

fn tree_entries(db: &Path, tree: &str) -> PrayResult<BTreeMap<String, String>> {
    let mut child = fork_git(db, true)
        .args(["ls-tree", "-r", "-z", "--full-tree", tree])
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()?;
    let output = BufReader::new(child.stdout.take().unwrap());
    let result = parse_entries(output.take(MAX_ARCHIVE_TOTAL_BYTES + 1));
    if result.is_err() {
        let _ = child.kill();
    }
    let status = child.wait()?;
    if result.is_ok() && !status.success() {
        return Err(PrayError::Resolution(
            "Git could not list the upstream directory".into(),
        ));
    }
    result
}

fn parse_entries(mut output: impl BufRead) -> PrayResult<BTreeMap<String, String>> {
    let mut entries = BTreeMap::new();
    let mut record = Vec::new();
    let mut total = 0u64;
    loop {
        record.clear();
        let bytes = output.by_ref().take(65_536).read_until(0, &mut record)?;
        if bytes == 0 {
            return Ok(entries);
        }
        total += bytes as u64;
        if total > MAX_ARCHIVE_TOTAL_BYTES
            || record.pop() != Some(0)
            || entries.len() == MAX_ARCHIVE_ENTRIES
        {
            return Err(PrayError::Integrity(
                "Git upstream directory exceeds package listing limits".into(),
            ));
        }
        let entry = std::str::from_utf8(&record)
            .map_err(|_| PrayError::Integrity("Git upstream path is not UTF-8".into()))?;
        let (header, path) = entry
            .split_once('\t')
            .ok_or_else(|| PrayError::Integrity("invalid Git tree entry".into()))?;
        validate_subtree_path(path)?;
        let fields: Vec<_> = header.split_whitespace().collect();
        let ["100644" | "100755", "blob", object] = fields.as_slice() else {
            return Err(PrayError::Integrity(format!(
                "Git upstream entry {path} is not a regular file"
            )));
        };
        if path.split('/').any(is_identity_path) {
            return Err(PrayError::Integrity(format!(
                "Git upstream cannot import a prayspec path: {path}"
            )));
        }
        validate_commit(object)?;
        if entries.insert(path.into(), (*object).into()).is_some() {
            return Err(PrayError::Integrity(format!(
                "duplicate Git upstream path {path}"
            )));
        }
    }
}

fn read_blobs(
    entries: BTreeMap<String, String>,
    input: &mut impl Write,
    output: &mut impl BufRead,
) -> PrayResult<BTreeMap<String, Vec<u8>>> {
    let mut files = BTreeMap::new();
    let mut total = 0u64;
    for (path, object) in entries {
        writeln!(input, "{object}")?;
        input.flush()?;
        let mut header = String::new();
        output.take(256).read_line(&mut header)?;
        let fields: Vec<_> = header.split_whitespace().collect();
        let [actual, "blob", size] = fields.as_slice() else {
            return Err(PrayError::Resolution(format!(
                "Git upstream object for {path} is unavailable"
            )));
        };
        let length: u64 = size
            .parse()
            .map_err(|_| PrayError::Integrity(format!("invalid Git blob size for {path}")))?;
        if *actual != object
            || length > MAX_ARCHIVE_ENTRY_BYTES
            || total + length > MAX_ARCHIVE_TOTAL_BYTES
        {
            return Err(PrayError::Integrity(format!(
                "Git upstream file {path} exceeds package limits or has the wrong object ID"
            )));
        }
        total += length;
        let mut content = vec![0; length as usize];
        output.read_exact(&mut content)?;
        let mut newline = [0];
        output.read_exact(&mut newline)?;
        if newline != *b"\n" {
            return Err(PrayError::Integrity(format!(
                "invalid Git blob data for {path}"
            )));
        }
        files.insert(path, content);
    }
    Ok(files)
}
