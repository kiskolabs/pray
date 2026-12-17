use pray_core::clear_repository_local_env;
use serde::Deserialize;
use std::collections::BTreeMap;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::process::{Command, Output, Stdio};

pub const SOURCE: &str = "https://pray-git.f1a7c92e/skills.git";
pub const EMAIL: &str = "pray@pray-git.f1a7c92e";
pub const MAPPED: &str = "skills/review";

#[derive(Deserialize)]
pub struct History {
    pub base: BTreeMap<String, String>,
    pub upstream: BTreeMap<String, String>,
    pub independent_local_edit: String,
    pub merged: String,
    pub conflicting_local_edit: String,
}

pub struct Origin {
    pub path: PathBuf,
    pub base: String,
    pub outside_change: String,
    pub updated: String,
    pub unrelated: String,
    pub history: History,
}

impl Origin {
    pub fn new(root: &Path) -> Self {
        let path = root.join("origin");
        std::fs::create_dir(&path).unwrap();
        let history: History = serde_json::from_str(include_str!(
            "../../../../fixtures/resolver/git-path-fork/history.json"
        ))
        .unwrap();
        git(
            &path,
            &["init", "--bare", "--template=", "-b", "main"],
            None,
        );
        for (file, content) in &history.base {
            entry(&path, "100644", &format!("{MAPPED}/{file}"), content);
        }
        entry(&path, "100644", "README.md", "Upstream repository notes.\n");
        let base = commit(&path, "initial skill", None);
        entry(
            &path,
            "100644",
            "README.md",
            "An unrelated documentation change.\n",
        );
        let outside_change = commit(&path, "outside change", Some(&base));
        for (file, content) in &history.upstream {
            entry(&path, "100644", &format!("{MAPPED}/{file}"), content);
        }
        let updated = commit(&path, "edit mapped files", Some(&outside_change));
        let unrelated = commit(&path, "unrelated replacement history", None);
        let origin = Self {
            path,
            base,
            outside_change,
            updated,
            unrelated,
            history,
        };
        origin.branch(&origin.base);
        origin.tag(&origin.base);
        origin
    }

    pub fn branch(&self, commit: &str) {
        self.git(&["update-ref", "refs/heads/main", commit]);
    }

    pub fn tag(&self, commit: &str) {
        self.git(&["tag", "-fa", "release", "-m", "annotated tag", commit]);
    }

    pub fn rejected_entry(&self, kind: &str) -> (String, String) {
        self.git(&["read-tree", &self.base]);
        let filename = match kind {
            "symlink" => {
                entry(
                    &self.path,
                    "120000",
                    &format!("{MAPPED}/link.md"),
                    "SKILL.md",
                );
                "link.md"
            }
            "submodule" => {
                let path = format!("{MAPPED}/nested");
                self.git(&[
                    "update-index",
                    "--add",
                    "--cacheinfo",
                    "160000",
                    &self.base,
                    &path,
                ]);
                "nested"
            }
            "prayspec" => {
                entry(
                    &self.path,
                    "100644",
                    &format!("{MAPPED}/upstream.prayspec"),
                    "Identity file\n",
                );
                "upstream.prayspec"
            }
            _ => panic!("unknown rejected fixture kind {kind}"),
        };
        (
            commit(&self.path, kind, Some(&self.base)),
            filename.to_string(),
        )
    }

    pub fn git(&self, arguments: &[&str]) -> String {
        git(&self.path, arguments, None)
    }

    pub fn blob(&self, commit: &str, path: &str) -> Vec<u8> {
        git_output(&self.path, &["show", &format!("{commit}:{path}")], None).stdout
    }
}

fn commit(path: &Path, message: &str, parent: Option<&str>) -> String {
    let tree = git(path, &["write-tree"], None);
    let mut arguments = vec!["commit-tree", &tree, "-m", message];
    if let Some(parent) = parent {
        arguments.extend(["-p", parent]);
    }
    git(path, &arguments, None)
}

fn entry(path: &Path, mode: &str, name: &str, bytes: &str) {
    let blob = git(path, &["hash-object", "-w", "--stdin"], Some(bytes));
    git(
        path,
        &["update-index", "--add", "--cacheinfo", mode, &blob, name],
        None,
    );
}

pub fn git(path: &Path, arguments: &[&str], input: Option<&str>) -> String {
    String::from_utf8(git_output(path, arguments, input).stdout)
        .unwrap()
        .trim_end_matches('\n')
        .to_string()
}

fn git_output(path: &Path, arguments: &[&str], input: Option<&str>) -> Output {
    let mut command = Command::new("git");
    git_environment(&mut command);
    let mut child = command
        .current_dir(path)
        .args(arguments)
        .stdin(if input.is_some() {
            Stdio::piped()
        } else {
            Stdio::null()
        })
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    if let Some(input) = input {
        child
            .stdin
            .take()
            .unwrap()
            .write_all(input.as_bytes())
            .unwrap();
    }
    let output = child.wait_with_output().unwrap();
    assert_success(&output);
    output
}

pub fn git_environment(command: &mut Command) {
    clear_repository_local_env(command);
    command
        .env_remove("GIT_CONFIG_COUNT")
        .env_remove("GIT_CONFIG_PARAMETERS")
        .env(
            "GIT_CONFIG_GLOBAL",
            if cfg!(windows) { "NUL" } else { "/dev/null" },
        )
        .env("GIT_CONFIG_NOSYSTEM", "1")
        .env("GIT_TERMINAL_PROMPT", "0")
        .env("GIT_AUTHOR_NAME", "Pray Fixture")
        .env("GIT_AUTHOR_EMAIL", EMAIL)
        .env("GIT_AUTHOR_DATE", "2000-01-01T00:00:00+00:00")
        .env("GIT_COMMITTER_NAME", "Pray Fixture")
        .env("GIT_COMMITTER_EMAIL", EMAIL)
        .env("GIT_COMMITTER_DATE", "2000-01-01T00:00:00+00:00");
}

pub fn assert_success(output: &Output) {
    assert!(output.status.success(), "{output:?}");
}
