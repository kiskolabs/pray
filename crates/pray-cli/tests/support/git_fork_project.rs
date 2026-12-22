use super::origin::{assert_success, git_environment, Origin, EMAIL, MAPPED, SOURCE};
use pray_core::package_spec::PackageSpec;
use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Output};

const SPEC: &str = "fork/fork.prayspec";
const INTO: &str = "vendor/review";
pub const GUIDE: &str = "fork/vendor/review/SKILL.md";
pub const DETAILS: &str = "fork/vendor/review/details.md";

pub struct Project {
    pub root: PathBuf,
    pub origin: Origin,
}

impl Project {
    pub fn new() -> Self {
        let root = super::install_support::temporary_directory("pray-git-path-fork");
        let origin = Origin::new(&root);
        fs::create_dir(root.join("fork")).unwrap();
        let project = Self { root, origin };
        project.write(
            "Prayfile",
            include_str!("../../../../fixtures/resolver/git-path-fork/Prayfile"),
        );
        project.write(
            SPEC,
            include_str!("../../../../fixtures/resolver/git-path-fork/fork/fork.prayspec"),
        );
        project.write(
            "fork/local.md",
            include_str!("../../../../fixtures/resolver/git-path-fork/fork/local.md"),
        );
        project
    }

    pub fn pin(&self, kind: &str, value: &str) {
        let spec = self.read(SPEC);
        let declaration = format!(
            "  spec.upstream git: \"{SOURCE}\", {kind}: \"{value}\", path: \"{MAPPED}\", into: \"{INTO}\""
        );
        let original = spec
            .lines()
            .find(|line| line.trim_start().starts_with("spec.upstream "))
            .unwrap();
        self.write(SPEC, &spec.replace(original, &declaration));
    }

    pub fn policy(&self, policy: &str) {
        fs::create_dir_all(self.root.join("home")).unwrap();
        self.write("home/trust.toml", policy);
    }

    pub fn select_trusted_signed_commit(&self) -> String {
        let key = self.root.join("fixture-signing-key");
        let public_key = key.with_extension("pub");
        let generated = Command::new("ssh-keygen")
            .args(["-q", "-t", "ed25519", "-N", "", "-f"])
            .arg(&key)
            .output()
            .unwrap();
        assert_success(&generated);
        let tree = self
            .origin
            .git(&["rev-parse", &format!("{}^{{tree}}", self.origin.base)]);
        let signed = self.origin.git(&[
            "-c",
            "gpg.format=ssh",
            "-c",
            &format!("user.signingkey={}", key.display()),
            "commit-tree",
            "-S",
            &tree,
            "-p",
            &self.origin.base,
            "-m",
            "signed skill",
        ]);
        self.origin.branch(&signed);
        let home = self.root.join("home");
        let environment = pray_core::client_trust::trust_git_env(&home, SOURCE).unwrap();
        let allowed_signers = environment
            .iter()
            .find(|(key, _)| key == "GIT_CONFIG_VALUE_0")
            .unwrap();
        let public = fs::read_to_string(&public_key).unwrap();
        fs::write(&allowed_signers.1, format!("{EMAIL} {public}")).unwrap();
        let listed = Command::new("ssh-keygen")
            .arg("-lf")
            .arg(public_key)
            .output()
            .unwrap();
        assert_success(&listed);
        let fingerprint = String::from_utf8(listed.stdout).unwrap();
        self.policy(&format!(
            "[default]\nrequire_signed_commit = true\nallowed_signing_keys = [\"{}\"]\n",
            fingerprint.split_whitespace().nth(1).unwrap()
        ));
        signed
    }

    pub fn run(&self, arguments: &[&str]) -> Output {
        self.command(arguments).output().unwrap()
    }

    pub fn command(&self, arguments: &[&str]) -> Command {
        let origin_url = format!("file://{}", self.origin.path.display());
        let mut command = Command::new(env!("CARGO_BIN_EXE_pray"));
        git_environment(&mut command);
        command
            .current_dir(&self.root)
            .env_remove("PRAY_PATH")
            .env_remove("PRAY_FILE_PATH")
            .env_remove("PRAY_ENV")
            .env("PRAY_HOME", "home")
            .env("PRAY_CACHE", "cache")
            .env("PRAY_NO_VERSION_CHECK", "1")
            .env("GIT_CONFIG_COUNT", "3")
            .env("GIT_CONFIG_KEY_0", format!("url.{origin_url}.insteadOf"))
            .env("GIT_CONFIG_VALUE_0", SOURCE)
            .env("GIT_CONFIG_KEY_1", "protocol.allow")
            .env("GIT_CONFIG_VALUE_1", "never")
            .env("GIT_CONFIG_KEY_2", "protocol.file.allow")
            .env("GIT_CONFIG_VALUE_2", "always")
            .args(["--no-input"])
            .args(arguments);
        command
    }

    pub fn success(&self, arguments: &[&str]) -> String {
        let output = self.run(arguments);
        assert_success(&output);
        String::from_utf8(output.stdout).unwrap()
    }

    pub fn failure(&self, arguments: &[&str], diagnostics: &[&str]) {
        let output = self.run(arguments);
        assert!(!output.status.success(), "{output:?}");
        assert!(!String::from_utf8_lossy(&output.stdout)
            .lines()
            .any(|line| line.starts_with("plan: ")));
        let message = String::from_utf8(output.stderr).unwrap();
        for expected in diagnostics {
            assert!(
                message.contains(expected),
                "expected {expected:?} in {message:?}"
            );
        }
    }

    pub fn assert_lock(&self, commit: &str, content: &BTreeMap<String, String>) {
        let lockfile = self.read("Prayfile.lock");
        let section = lockfile
            .lines()
            .skip_while(|line| line.trim() != "[package.git_upstream]");
        // The reference CLI writes the Git pin in the lockfile's nested TOML table.
        let fields: BTreeMap<_, _> = section
            .skip(1)
            .take_while(|line| !line.trim_start().starts_with('['))
            .filter_map(|line| line.split_once('='))
            .map(|(key, value)| (key.trim(), value.trim().trim_matches('"')))
            .collect();
        let bytes = content
            .iter()
            .map(|(path, content)| (path.clone(), content.as_bytes().to_vec()))
            .collect();
        let tree_hash = PackageSpec::tree_hash_from_file_bytes(&bytes).unwrap();
        assert_eq!(fields.get("commit").copied(), Some(commit));
        assert_eq!(fields.get("tree_hash").copied(), Some(tree_hash.as_str()));
        assert_eq!(fields.get("url").copied(), Some(SOURCE));
        assert_eq!(fields.get("path").copied(), Some(MAPPED));
        assert_eq!(fields.get("into").copied(), Some(INTO));
    }

    pub fn read(&self, relative: &str) -> String {
        fs::read_to_string(self.root.join(relative)).unwrap()
    }

    pub fn write(&self, relative: &str, content: &str) {
        fs::write(self.root.join(relative), content).unwrap();
    }

    pub fn snapshot(&self) -> Vec<Option<Vec<u8>>> {
        [
            "Prayfile",
            SPEC,
            "Prayfile.lock",
            "AGENTS.md",
            "fork/local.md",
            GUIDE,
            DETAILS,
        ]
        .iter()
        .map(|path| read_if_present(&self.root.join(path)))
        .collect()
    }
}

impl Drop for Project {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.root);
    }
}

fn read_if_present(path: &Path) -> Option<Vec<u8>> {
    match fs::read(path) {
        Ok(bytes) => Some(bytes),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => None,
        Err(error) => panic!("{}: {error}", path.display()),
    }
}
