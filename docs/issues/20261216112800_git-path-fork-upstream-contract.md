# Git path-fork upstream contract

## Participants

- Andrei Makarov

## Decisions

Keep Git upstreams in RFC 0123 with branch, tag, or commit selection. A fork maintainer refreshes the mapped directory against the locked base. Packaged consumers use the resulting fork bytes.

Use `pray upstream recover PACKAGE [--from PATH]` to reconstruct the exact locked base from the declared origin or a local repository or bundle. Recovery verifies the current trust policy for the original URL and the locked subtree hash. It writes the cache only. If every copy is lost, the maintainer keeps the old fork and creates a new package before reapplying local edits.

Retain a base by commit in the shared origin cache before committing the project lock. Keep the reconstructed subtree available offline and preserve older refs through normal fetch, cleanup, and Git garbage collection.

## Effects

RFC 0123 specifies the Git declaration and lock table. RFC 0114 defines text merge, whole-file checks, and conflict line ranges. The package upstream implementation exercises those rules in Rust, Ruby, and TypeScript.

The local Git check resolved `refs/heads/main^{commit}` and `refs/tags/v1.25.0^{commit}` and identified the full release object `365a02f79ed71672c703420b018d9378cf437d73` as a commit. Between `365a02f` and `ad247eb`, `git diff --quiet 365a02f ad247eb -- rfcs` succeeded and the subtree object IDs were equal. The corresponding change list for `.github/workflows` had four paths. This shows how the mapped path can select a different outcome for the same pair of commits.

The Rust reference CLI now resolves branch, tag, and full commit pins in the shared origin cache. It reads raw Git blobs, verifies the locked commit and mapped tree, and retains verified bases by commit before exposing a new lock. It preserves outside files, merges path-owned updates with RFC 0114, and journals changed files, the prayspec, and the lock. The catalog source continues to use its own revision selection.

Recovery accepts the declared origin or a local Git repository or bundle. A local backup is verified in a separate repository before its exact commit and tree enter the retained cache. A warm cache cannot mask a backup that lacks the locked base. The current trust rules apply to the original URL in all recovery forms. Publishing omits the Git declaration from both the catalog metadata and packaged prayspec so consumers can install the published bytes after the origin disappears.

The Git suite moved all twelve CLI cases from ignored to ordinary tests. Before implementation, `cargo test -p pray-cli --test git_path_fork` reported four fixture checks passing and twelve CLI failures at the prayspec parser. Follow-up tests exposed unpublished file exports during previews, Git declarations in packaged prayspecs, and incorrect recovery from a wrong backup on a warm cache. The implementation passed the 22-case suite, which also exercises recovery from the original origin, current trust on a warm cache, preservation through Git garbage collection, and a changed mapping.

The cache owner regression failed when the stale-lock check removed a live owner's lock based on its age. `cargo test -p pray-core --lib clears_owner_lock_when_stamp_is_stale` passed after the cache began checking the recorded process on Unix. The CLI assessment used command help, a first import plan, a successful recovery, and rejected operations to check that the user can distinguish a preview, a restore, and a failure.

The local recovery audit also found that the CLI's general release notice could query GitHub after a successful recovery. `cargo test -p pray-core --lib skips_version_check_for_upgrade_version_and_upstream_commands` failed before excluding `upstream` from release checks and passed afterward.

The Git suite uses relative `PRAY_CACHE` and `PRAY_HOME` to cover commands launched from the project directory. The first import failed before anchoring those paths to the invocation directory. All 22 Git tests passed afterward, including commit signing policy and local backup recovery.

`cargo test --locked --workspace -- --test-threads=1` passed 655 tests with 11 ignored outside the Git fork suite. `cargo clippy --workspace --all-targets -- -D warnings`, `cargo fmt --all --check`, `make loc-check`, `make size-check`, and `git diff --check` passed.

Ruby and TypeScript now import and update path-owned Git forks and recover a locked base from its origin, a local Git repository, or a bundle. Both use the shared origin cache and retain verified bases before writing the lock. A partially cloned catalog cache fetches missing blobs before an offline install can rely on them. Ruby writes the empty lock collections needed by the TypeScript and Rust readers when a Git fork has no catalog sources or rendered targets.

The CLI checks covered help, the first-import plan, a successful recovery, and a merge conflict. A file export appears in the plan before the fork is written. On a conflict, the CLI names the fork and file. On a missing base, it names the commit and recovery command. Published archives contain the fork files and a portable prayspec.

The interoperability check used Git's SSH signer configuration and a disposable key. Ruby and TypeScript wrote matching Git upstream lock records. Each CLI recovered the other CLI's lock from the same bundle through a relative backup path. The original CLI then accepted a frozen offline install with unchanged lock bytes.

The port's validation used these commands:

- `RBENV_VERSION=4.0.10 BUNDLE_WITHOUT=development rspec` in `rubygems/pray-cli` passed 417 examples. After extracting the serializer helper, `RBENV_VERSION=4.0.10 BUNDLE_WITHOUT=development rspec spec/pray/git_fork_spec.rb spec/pray/lockfile_spec.rb` passed 13 examples.
- `npm test --workspace pray-core --workspace pray-cli` in `npmjs` passed 280 core tests and 84 CLI tests.
- `RBENV_VERSION=4.0.10 rubocop --cache false` in `rubygems/pray-cli` inspected 232 files without offenses.
- `npm run lint --workspace pray-core --workspace pray-cli` in `npmjs` passed Biome and import cycle checks.
- `make loc-check` reported 148 warnings and zero failures. `git diff --check` passed.

## Source

- [RFC 0123](../../rfcs/0123-git-path-fork-upstream.md)
- [RFC 0114](../../rfcs/0114-package-upstream.md)
- [Git fixtures](../../fixtures/resolver/git-path-fork/README.md)
