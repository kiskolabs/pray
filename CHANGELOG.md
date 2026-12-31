# CHANGELOG

## 2.1.1 (2026-12-31)

- Preserve closing parentheses inside quoted arguments such as `compose("a)b.md") do`.
- Find the source to edit and review moved or changed blocks with `pray analyze --layout` in the Rust CLI. Add `--base DIR` to locate changes outside intact pairs without printing file text.
- Keep local edits when a nonempty composed file loses every marker pair recorded in `Prayfile.lock`. Planning and writing now stop and leave the file and lock unchanged.
- Run `pray verify --strict` before writing to an existing installation. If markers are missing, save a copy outside the project and reconcile local edits before restoring the markers or moving the file aside to regenerate it.

## 2.1.0 (2026-12-27)

- Inspect fragment positions, owners and marker sizes with `pray analyze --layout` or `--markers` in the Rust CLI. See which fragments moved or changed since installation.
- Run `pray analyze --budget 32768b` in the Rust CLI to see which fragments fit, get cut short or fall outside each file's byte limit. Compare the installed file with a projection that omits marker lines without rewriting the file.
- Share locks across Rust, Ruby and Node when a Prayfile declares publish destinations or uses `only` or `except` folder filters. If an older Ruby or Node lock reports a manifest change, review `pray plan`, run `pray install` and check the lock diff before using frozen mode.
- Start new projects with `compose` blocks in all three CLIs. Use only ASCII letters, digits, underscores and hyphens in `pray init --targets` names.
- Add `tree ".agents/skills"` to new Node projects if you need a skills folder. `pray init` no longer includes it by default.
- Clarify what `pray verify --strict` checks in composed files. Local text outside managed blocks belongs to the project. Moving a marker can still cause position drift.

## 2.0.0 (2026-12-26)

- Send feedback to the selected package source. Choose one decision and one package or installed span. Check with the recipient before resending an unconfirmed submission.
- Keep feedback notes out of public package pages. Treat feedback as unauthenticated.
- Restore locked local registry packages from a complete new vendor copy. Preserve the hidden archive and metadata files. Recheck the receiving project's publisher policy before use.
- Refuse denied registry sources and require verified Ed25519 signatures for publisher allowlists.
- Sign packages in Rust, Ruby and TypeScript with `--signing-key PATH` or `PRAY_SIGNING_KEY`. Check the 32-byte Ed25519 seed even during a dry run.
- Preserve valid signatures on unchanged versions. Use `pray publish --root PATH --resign` with a signing key to rebuild from local source and replace the signature. Keep the original publication time and yank state.
- Preserve existing restrictions when creating a narrower trust rule. Reject malformed policies and ambiguous scope changes. Ruby and TypeScript now support `trust set-require-signed-packages`. Review existing child rules when changing a parent.
- Record the package signing key's fingerprint when publishing with an Ed25519 key. Report the bound port when starting a server with `--port 0`.
- Use `namespace/name` when publishing. Keep bare names for local path dependencies.
- Restore a unique row per package name in older locks. Check span ownership and source checksums with `pray verify --strict`. Readers refuse unsupported lock evidence with exit 8.
- Repair a Ruby 1.27.0 path-only lock missing its empty source list with `pray install --offline`. Review the destination diff before accepting the repair.
- Read command help through global project options. Commands unavailable in a port now explain which CLI to use.
- Request the boundary second again with `replay_from` on the experimental federation index.
- Keep using `prayfile "1"` and existing lockfiles. The deprecated keywords scheduled for removal still work in 2.0.0.
- Include a listed `LICENSE` or `LICENSE-<suffix>` when packaging a declared license. For publication, supply the license, authors or copyright, and a source URI for declared conversions and forks.
- Check for omitted license and notice files with `pray package --strict` or `pray publish --strict --dry-run` in all three CLIs. Use `--metadata-only` only when redistribution permits omitting the license text.
- Inspect locked licenses, sources, credits and notice paths offline with `pray license`. Review declared licenses in search results, plans and install output.
- Preserve upstream attribution and change statements in Rust, Ruby and TypeScript packages. Include declared license and project links in new catalog versions.
- Refresh the shared Git mirror on a fresh online install when no revision is pinned.
- Withdraw a version from new selections with `pray yank` and restore it with `--undo` in Ruby and TypeScript.
- Update Rust struct literals for the new fields on `PackageSpec`, `RegistryPackageVersion`, `RegistrySearchHit` and `PackageVersion`. Use `..` when matching a subset of fields.
- Set `ConfessionSubmission.span_id` to `None` for package feedback or `Some(id)` for a selected passage when constructing the Rust struct.
- Match Rust and Ruby manifest hashes in Node when package roles are empty or bindings are absent. For affected Node locks, review `pray plan` and run `pray install` before verifying again.

## 1.33.0 (2026-12-23)

- Run `pray install --adopt` to keep edits and deletions when importing a copied Git fork. Pin each new fork to the exact commit you copied.
- Lock registry and tarball archives separately from their unpacked contents. For older locks, review `pray plan`, run `pray install` with the source available and refresh vendored copies with `pray vendor` before going offline.
- Reject stale cached packages during frozen installs. Restore direct tarball contents from the archive.
- Skip prereleases for wildcard requests. Select a prerelease with an exact pin or an explicit prerelease range.
- Detect changes in declaration order for legacy destinations. Reject duplicate marker IDs within a target.
- Preserve the original publication time when restoring a missing torrent descriptor. Reject invalid calendar dates.
- Round moving-average type-token ratios consistently across Rust, Ruby and Node.

## 1.32.0 (2026-12-22)

- Show package resolution, Git transfers and cache waits in the Rust, Ruby and TypeScript CLIs. Use `-v` to see progress outside a terminal. Keep update results until writes succeed.
- Refresh each Git catalog and upstream branch once per update, including previews. Reuse the selected commit when constraints change.
- In Rust, check the configured catalog subdirectory before saving an update.
- In Ruby, make `outdated --remote` check Git catalogs for newer packages and show versions blocked by constraints.
- In Node, wait for a busy Git cache without consuming a CPU core.

## 1.31.0 (2026-12-20)

- In Ruby and Node, keep the previous archive if the resolved specification or package contents change before packing. Reject linked package files.
- In Node, use a temporary tar file when packing so compression can finish without waiting for input.
- In Rust, recheck parent directories for symbolic links when finishing local package resolution.
- Reduce startup memory for local commands on supported Apple silicon Macs. The first HTTPS request can increase peak memory. Intel builds keep the usual startup behavior.
- Reject sparse package files, including GNU sparse maps in PAX headers. Skip unused PAX values without buffering the whole header. Report failures to create or write temporary files as I/O errors. Ruby and Node on supported Unix systems now use temporary disk space during decompression.
- In Rust, recheck local package directories before packaging or applying an update plan. On macOS and Linux, keep reads in the same directory during resolution and reject conflicting copies of the specification read through a hard link.
- In Rust, stop if the package output directory changes during preparation. Preserve the backup if a writer edits old files during replacement. Check it before retrying.
- Compare managed text using the same line endings as rendering. Keep interior blank lines and trailing spaces when checking for edits.
- In Rust, keep existing packages, vendor directories and cached versions when a replacement fails validation. Refuse changed package inputs and linked source files.
- Reject incomplete Rust package archives and enforce the 64 MiB limit across the entire decompressed stream, including padding and later frames.
- Preserve the current Rust login when the old and new session paths coincide. Stop migration if the saved session is unreadable or the old directory is redirected.
- Use the latest Rust login for new publications, including after signing back in to a previously used server. Importing an older project session keeps the current publisher.
- Sync only with configured peers. Reject HTTP redirects during sync. Review existing `v1/peers.json` files for peers learned by older versions.
- Reject incomplete or oversized HTTP requests while reading the request line and headers.
- Preserve quoted prayspec values containing ` = ` in Ruby. Stop unpacking an oversized Ruby package as soon as it crosses the limit.
- Declare typed inputs and defaults in a prayspec. Bind strings, booleans, integers and lists. Override project values for a prayer or one export (RFC 0127).
- Override project strings for one local compose file. Write `((literal:pray:key))` to keep a placeholder unchanged.
- Narrow a tree prayer with `only:` and `except:` paths.
- Inspect which input values take precedence with `pray plan`. Accept `symbols policy: :legacy`, `:declared` and `:strict`. Enable `:strict` to reject undeclared placeholders and unknown keys.
- Reject joined list values over 8 MiB, including publisher defaults.
- Reject duplicate keys in literal maps and duplicate symbol bindings.
- Preserve prayer, export and local bindings when running `pray format`. Keep a selected file export when a package has two compatible file exports.
- Copy input types and defaults on a clean path-fork refresh. Preserve local input declarations on a dirty fork.
- Analyze installed instructions and local edits with `pray analyze`. Choose word, sentence, diversity, phrase, duplicate and keyword reports (RFC 0128).
- Configure analysis modules, ranking limits and stop words with `pray analyze --config FILE`.
- Compare named input cases before installation with `pray analyze --prayspec FILE --config FILE`.
- Include ranked text in the default analysis JSON. Use `--format text` for a count summary. Use `--format counts` to omit text, paths and case names from successful reports. Use `"redact": true` to hide ranked terms while retaining paths and locations.
- Export word, sentence and phrase frequencies in JSON, JSONL or CSV with `pray analyze --frequency`, `--format jsonl` or `--format csv`. Include original spellings, per-file counts and every occurrence. Reject `"redact": true` in a frequency export.
- Filter repeated sentences by word count, rank by excess words and check whether all original forms match exactly.
- Preserve the following package when `pray remove` deletes a block with a trailing comment.
- Respect `--path` when running `pray vendor` in Rust.
- Resolve local projects without a home directory in Rust and recognize Windows home directories through `USERPROFILE` or `HOMEDRIVE` with `HOMEPATH`.
- Vendor registry packages in Ruby with `pray vendor` for offline installs.
- Preserve the complete report when piping large JSON results from the Node.js CLI.

## 1.30.0 (2026-12-19)

- Preview updates with `pray update --dry-run --diff` and apply the reviewed plan only with `--expect ID` (RFC-0125).
- Print a JSON update preview with `pray update --dry-run --json` without file contents.
- Keep unrelated Git catalogs and packages locked during `pray update PKG`. Refuse the update if a shared catalog drops or replaces a locked release that must stay unchanged.
- List the same changed `compose`, `file:`, and `tree:` destinations in update previews and applied updates, including removed files.
- Include required dependency upgrades in the plan ID so `--expect` rejects a different release after review.
- Fix false version conflicts when packages share dependencies that vary by release.
- Apply changes to `compose` order without losing local text between managed blocks.
- Preserve unmarked local text in managed destinations. Refuse to replace a different nonempty file unless the lock already lists that output.
- Write required empty lock collections from the Ruby CLI and keep equivalent lock bytes on a no-op install.
- Refuse destination paths and redirected parents that leave the project before reading or writing files.
- Check complete managed marker pairs before verify, plan, and write. Leave the destination and lock unchanged when markers are damaged or duplicated.
- Report duplicate managed blocks in `pray render --check` and `pray drift` without crashing the Ruby CLI.
- Refuse an install that sees a changed recipe, lock, or local package file during the write. After an interrupted install, undo uncommitted destination writes unless a later local edit blocks recovery.
- Require hard links on the same filesystem for file replacement. The destination may briefly disappear during the write.
- Preserve edits between writes to the same file. Stop if pray detects a conflicting edit during replacement or removal.
- Avoid restoring the old file during rollback if another program deleted it or wrote the same content as pray.
- Stop checks and update previews when an interrupted write needs recovery. Back up local edits, keep `.pray/write-state` intact, and run `pray plan` with the updated CLI.
- Reduce time spent hashing in Node.js without changing manifest or lockfile hashes.
- Require `PRAY_RELEASE_PUBLIC_KEY` for a selected Rust `pray upgrade` origin manifest. A configured key blocks unsigned fallback.
- Keep Unix SSH agent sockets out of the Windows CLI compile and report that SSH agent login needs a Unix socket.

## 1.29.0 (2026-12-17)

- Prefer platform binaries in Rust `pray upgrade` from `PRAY_RELEASE_ORIGIN` (default `https://pray.kisko.dev`), then GitHub Releases, then `cargo install` with a temporary build directory removed afterward.
- Keep Git declarations inside packaged prayspecs and reject credential-shaped or query-bearing network Git URLs before opening the origin cache.
- Show bounded conflict excerpts and omitted-path counts when a path-fork update cannot merge cleanly.
- Group paths that received line merges in the update summary.
- Upgrade the Rust `zip` crate to 9.9.0 (RUSTSEC-2026-0545 and RUSTSEC-2026-0548).

## 1.28.0 (2026-12-16)

- Accept the installed layout of compose targets in `pray install --locked` and `--frozen` when their managed blocks follow locally arranged text.
- Detect missing or changed provisioned files in frozen installs.
- Explain how to preserve changes when a managed block prevents installation.
- Combine independent line edits when updating text files in a path fork (RFC 0114).
- Import and update path forks from Git with the Rust, Ruby, and TypeScript CLIs. Restore a missing merge base with `pray upstream recover` (RFC 0123).
- Resolve required transitive dependencies in TypeScript without composing their exports unless declared.
- Keep locked yanked releases in TypeScript installs and reject them with `--strict`.
- Sign TypeScript package publications with Ed25519 and apply registry signing policy during install.

## 1.27.1 (2026-12-03)

- Import confirmed Git signer keys into the default trust policy with `--trust --global`. Keep `--rm` trust state private and clean it up after failed commands.

## 1.27.0 (2026-12-02)

- Add experimental support for installing prayers from local RubyGems, npm, Cargo, Hex, and PyPI packages. Declare the host package in Prayfile and keep the lockfile portable across machines (RFC 0122).

## 1.26.3 (2026-11-12)

- Allow `pray install` to refresh the lock when a managed span already matches the fresh render but the lock ideal is stale. Keep failing when the on-disk body matches neither, and name move-aside recovery instead of a force flag.

## 1.26.2 (2026-11-06)

- Reduce wall and CPU time for package resolve, tree hashing, and related install work in the Rust, Ruby, and TypeScript CLIs without changing install results.

## 1.26.1 (2026-11-02)

- Separate required dependencies, optional versioned referrals, and advisory related prayers. Do not install an optional referral or count it as a dependency-cycle edge; validate its constraint when another declaration selects the target.
- Keep `pray drift` consistent with planning, verification, and writes by comparing destinations with the same reconciled render, including managed files that contain local content.

## 1.26.0 (2026-10-30)

- Add advisory `related` references to prayspecs and show them in `pray explain` without installing or resolving their targets.
- Align Rust, Ruby, and TypeScript render checks, planning, and writes around one reconciliation contract. Remove only unchanged managed spans retired by the previous lock; preserve edited retired and unknown spans for explicit review.
- Add Ruby and TypeScript `pray search` parity with the Rust distribution-index search through declared, local, and HTTP sources. Validate untrusted index names and label optional summaries as catalog claims.

## 1.25.0 (2026-10-26)

- Publish jsr.io `@kiskolabs/pray-cli` alongside `@kiskolabs/pray-core` at the same version (CLI package; library stays on pray-core).
- Restore the Prayfile positioning line in `pray-core` registry descriptions and README openers (npm, jsr.io module docs, crates.io) so search matches the pre-split `pray-cli` storefront copy.
- Support Deno and Bun for TypeScript `pray-core` and `pray-cli`. Support Cloudflare Workers and browsers through the `pray-core/parse` and `pray-cli/parse` parse surface only.
- Stop piping npm publish under `make release-all` (that broke browser/device 2FA). After a failed publish, wait for the npm version so E409 staged conflicts can skip and the run can continue. JSR publish allows a dirty tree on resume.
- Run `gem push` on the terminal under `make release-all` so the RubyGems MFA prompt is visible. After a failed push, skip when that version is already on RubyGems.

## 1.24.0 (2026-10-26)

- Split TypeScript into npm `pray-core` / jsr.io `@kiskolabs/pray-core` (library) and npm `pray-cli` (CLI depending on core). Library imports move off `pray-cli` / `@kiskolabs/pray-cli`.
- Upgrade the Rust `zstd` crate to 0.14.3 (RUSTSEC-2026-0391 context reuse leak).
- Skip npm, jsr.io, and RubyGems on `make release-all` when that version is already published, matching the crates.io resume path.
- Document the default two-package rule for every language except Ruby. Host-language ports stay in `pray_compat`; this repository does not hold Elixir or Haskell package trees.
- Document Ruby `require "pray"` versus `require "pray-cli"` as the unique single-gem exception.
- Improve the jsr.io package for `@kiskolabs/pray-core`: public API docs, typed exports without slow types, CI dry-run gate, and optional GitHub Actions OIDC publish for provenance. Description and runtime compatibility stay on the jsr.io Settings tab.

## 1.23.0 (2026-10-26)

- Leave package catalog JSON bytes alone when `pray publish` reports a version unchanged. A load and rewrite round trip no longer strips trailing newlines or reorders keys such as `artifact_hash` relative to `yanked`.
- Add jsr.io publish for `@kiskolabs/pray-cli` (`scripts/release/jsr.sh`, wired into `all.sh`) with `jsr.json` version synced to npm.
- Add a root Nix flake for `pray-cli`, an AUR `PKGBUILD` under `packaging/aur/pray-cli`, and deferred Debian/Fedora packaging notes.
- Refuse private, parent-relative, and symbolic-link paths from Rust, Ruby, and TypeScript distribution readers. Reject symbolic-link source files and package paths in Ruby and TypeScript.
- Apply dependency constraints when Rust resolves a package declared both directly and transitively. Treat `~> 1.4` as allowing later 1.x releases and keep `~> 1.4.0` within the 1.4 patch line in every implementation.
- Render every legacy target output and enforce `max_bytes` in the Ruby and TypeScript CLIs.
- Require an existing unchanged lock for TypeScript `install --locked` and `--frozen`. Make frozen install and `render --check` verify current destinations without opening a write transaction.
- Refuse two packages or exports that claim the same provisioned destination in Rust, Ruby, and TypeScript, and name both owners in the error.
- Emit valid TOML and JSON escapes for Ruby lock and manifest values containing control characters.
- Return usage errors for covered invalid TypeScript command arguments and remove URL userinfo from shared HTTP errors.
- Reduce repeated parser and render scans in all three implementations, add comparable digest-checked scale benchmarks, and gate release artifact sizes. The npm package is about 43 percent smaller when packed and no longer ships production source maps.

## 1.22.0 (2026-10-22)

- Keep and create catalog `derived_metadata` when the Ruby or TypeScript CLI publishes to a distribution root. Unchanged republishes and version appends no longer strip historical summaries, topics, or embeddings.
- Ignore leftover project git full clones when resolving a shared bare or stub catalog. Install renames those leftovers so they cannot shadow the locked revision.
- Print a pray-level recovery hint when a locked git revision is missing from the shared bare or when catalog checkout fails.
- On path-fork upstream merge conflict, name the reset-then-rebrand workflow and tag the error as `upstream_merge_conflict`. `pray update --help` documents the same steps.
- Print `published` / `unchanged` lines and a count footer after `pray publish` (same shape as `--dry-run`). Add global `-q`/`--quiet` and `-v`/`--verbose` for non-error status stdout across publish, apply, install, plan, doctor, unlock, update, outdated, and would-conflict. Redact URL userinfo in publish and doctor lines.
- Conflict when a path fork deleted an upstream file and upstream later changes that file, instead of restoring it silently.
- Publish shared bare git clones through a temporary directory, advisory lock, and `.pray-ready` marker. Rebuild a damaged shared bare without rewriting the calling repository remote.
- Prefer `git show` for lazy catalog file fill; accept catalog markers only at the materialized root for hex revisions under the global git cache; set `GIT_NO_LAZY_FETCH` when offline.
- Bound git catalog archive and `git show` blob fills to the same size ceilings as `.praypkg` unpack; probe sizes with `git cat-file -s` and `git ls-tree -r -l` before buffering; unpack through the shared tar validators in Ruby and TypeScript instead of system tar.
- Publish project git catalogs through staging, an advisory lock, and atomic rename; refuse stub `.pray-git-dir` paths that are not the expected shared bare.
- Recover stale git cache lock directories after ten minutes; wait up to about one minute for a live lock; name the lock path on timeout.
- Lock catalog file fill and publish blobs through a partial rename; re-check catalog match under the materialize lock.
- Refuse absolute federation and torrent artifact URLs; refuse URL-shaped registry and catalog artifact paths; validate prayspec member paths on parse and tree hash.
- Make `pray update --latest --dry-run` list would-conflict path-fork paths before write. Confirm a new git lock revision is materializable before update writes.
- Add `pray doctor` git cache layout report and optional `--migrate-git-cache` quarantine. Keep shallow plus partial clones as the distribution git default.
- Verify trust-signed git commits against the locked revision, and run that gate before unpacking the catalog.
- When trust policy requires signed packages, accept only `ed25519:` signatures and reject a `signer_fingerprint` that does not match `signer_public_key`.
- Require Rust 1.99 to build the pray crates. Development and CI build with exactly 1.99.1 from `rust-toolchain.toml`.

## 1.21.0 (2026-10-21)

- Prevent the Rust, Ruby, and TypeScript CLIs from changing the calling repository or index when a Git hook passes repository variables such as `GIT_DIR` or `GIT_INDEX_FILE`. Explicit Git configuration, including CI credentials and URL rewrites, still applies.
- Refuse a damaged Git cache that resolves to a parent repository before changing its remote.
- Read package catalogs whose `published_at` is an RFC 3339 string or JSON null.
- Keep prayer sources under `prayers/<name>/`, beside `prayers/v1/` when this project publishes. `prayers/v1/packages/` is catalog metadata. A root `packages/` folder is not a pray source convention.
- Recalculate committed `Prayfile.lock` hashes after path sources moved under `prayers/`.
- Require Rust 1.91 to build the pray crates. `cargo install pray-cli` with an older compiler now stops with a message naming that minimum, instead of a compile error. Development and CI build with exactly 1.91.0 from `rust-toolchain.toml`.
- Make `pray render --check` use the same layout as `pray plan` and `pray install`, so preserved unmarked text or earlier managed-span ordering no longer causes a false stale result.

## 1.20.0 (2026-09-18)

- Fetch a locked git catalog revision during `pray install` when the local cache does not have that commit yet. `pray install --offline` still refuses a missing commit.
- Refuse `pray install --offline` when a git catalog is not already in the local cache, instead of cloning it. A global cache seed still works.
- Honour a locked git revision for a local file catalog. Install does not read the origin worktree after that checkout fails.
- Keep git catalog objects in the shared cache. The project catalog is a file tree without a git directory.
- When a locked git revision is missing from a shallow cache, fetch the missing history instead of only that one commit.
- Skip a crate on `make release-all` when that version already exists on crates.io.
- Add `pray publish --resign` for local distribution roots to sign existing package versions with a new key while keeping their yank state and first-publish time.
- Keep an unchanged published version when a later `pray publish` uses a different publisher label.
- Label publisher names as claims and distinguish package signatures from content digests on distribution package pages.
- Keep `pray drift` clean after `pray install` when a compose block adds a local file after a package dest already had.

## 1.19.0 (2026-09-18)

- Declare named `publish` remotes in Prayfile (RFC 0118). `pray publish` uses them when dest flags are omitted, and publishes only path-owned packages.

## 1.18.1 (2026-09-17)

- Fix Ruby `pray package` and `pray publish` when the CLI cannot create a staging directory.

## 1.18.0 (2026-09-17)

- Clone a git catalog without unused package blobs, and fetch a used package file when install needs it.
- Skip cloning a git catalog when no package uses that source.
- Fetch a used git catalog once on `pray update` instead of fetching it twice.
- Keep packages from two git sources that share a clone URL when each source names a different `subdir`.
- Share one git object store for those subdirectory checkouts.
- Import signing keys with `pray trust import-repo` after a catalog was cloned only through `subdir` sources.
- Reuse registry package metadata during one command so `pray update --latest` does not download the same package JSON twice.
- Skip a second resolve when `pray update --latest` does not rewrite constraints or upstream pins, and still refresh path-fork files when needed.
- Fetch torrent piece lists only when a registry lists torrent.

## 1.17.0 (2026-09-16)

- Locate local prayers through a path source of any directory name (RFC 0117). `pray prayer init` adds `source "local"` when needed and declares `pray "local/project"` once. Version is optional until `pray package` or `pray publish`. `.agents/project.md` remains a compose shortcut for one local file.
- Copy upstream files into an empty path-fork tree on `pray install` and `pray update` (RFC 0116). Extra listed overlay files stay. `pray outdated` lists fork files that differ from the locked upstream. An identity-only fork uses empty `spec.files`; refresh lists content paths, not the prayspec file.
- Refuse a local path with `file:` and a local path inside `tree`. Compose still embeds local fragments. Package `file:` and package `tree` stay. RFC 0115 proposed those dest copies and is not adopted.
- Name dest versus lock on `pray verify`, dest versus a fresh render on `pray drift`, and dest write on `pray render`. Dry-run of a write is `pray plan`. `pray update` has a Packages-list description. Listed local compose files stay on `pray install`.
- Write `.praytorrent.json` when `v1/distribution.json` lists `protocols: ["torrent"]` (RFC 0062). `pray repo init` writes empty protocols. `pray serve` returns 404 for a missing file and 206 for a satisfiable Range.
- Parse `spec.maintainers` as a string array, and accept `spec.pray_version` as an alias for `spec.prayfile_version` (RFC 0011).
- Re-embed a changed local compose source on `pray install`, `pray update`, and `pray plan`, and print its `sha256` as `checked` or `was`.
- List local checksum drift under `pray outdated`. The Rust CLI install footer counts local files separately from packages.

## 1.16.0 (2026-09-15)

- Document `pray_core::embed` as the Rust library surface for parse, resolve, lock, render, and verify (RFC 0109).
- Run RFC 0100 parser, prayspec, lockfile, path-package, git, registry, and tarball resolver, cycle-reject, and compose render fixtures in the Rust, Ruby, and TypeScript suites.
- Resolve a local `.praypkg` from `tarball:` in the Rust, Ruby, and TypeScript libraries, including offline when the archive is on disk.
- Refuse two-package dependency cycles in the Ruby and TypeScript libraries during resolve, matching the Rust CLI.
- Check dest files against `Prayfile.lock` managed spans without resolving packages (`inspect_locked_destinations`, RFC 0106) in the Rust, Ruby, and TypeScript libraries.
- Rewrite a two-component pessimistic Prayfile pin on Ruby `pray update --latest` (`~> 2.2` to `~> 2.4` when registry latest is 2.4.0), and install a newer version that the current constraint already allows.

## 1.15.0 (2026-09-15)

- Refresh path-fork trees with `pray update` in the Rust, Ruby, and TypeScript CLIs (RFC 0114).
- Rewrite a path package `spec.upstream` pin with `pray update --latest` when the pin does not admit the latest upstream version, then refresh that tree. `pray update --latest --dry-run` prints the planned pin and does not write. The Ruby CLI still rejects `--json` and `--major` on update.
- Rewrite Prayfile constraints with `pray update --latest` in the Ruby CLI when the current constraint does not admit the registry latest version, matching the Rust and TypeScript CLIs.
- Keep `spec.upstream` in the packaged prayspec. Published registry metadata does not copy that pin (RFC 0114).
- Name the fork, both upstream versions, and every conflicting path when an upstream refresh merge fails.
- Keep a listed package spec in `spec.files` when packing; refuse a repeated or aliased content path in the package archive.
- Use the current project for a later Ruby or TypeScript install after an earlier in-process command in another directory.

## 1.14.0 (2026-09-14)

- Keep an unchanged package version's artifact, first-publish time, and yank when `pray publish` runs again (RFC 0061).
- Write `published_at` as UTC Unix seconds in registry and federation JSON.
- Collapse trailing blank lines when composing so a composed file ends with a single newline, matching the other CLIs.
- Order `symbols` before `render` in the canonical manifest JSON so `manifest_hash` matches the other CLIs.
- Emit absent package locators and an absent target `max_bytes` as null in the canonical manifest JSON so `manifest_hash` matches the other CLIs.

## 1.13.0 (2026-09-08)

- Record and verify package upstream pins in `.prayspec` and `Prayfile.lock`. Refresh path forks with the Rust CLI; refuse that update in the npm and RubyGems CLIs until they can refresh the path tree safely (RFC 0114).

## 1.12.1 (2026-09-08)

- Refresh a locked git catalog during `pray install` when a newly declared package is missing from the pinned revision, and name that revision with `pray update` if it is still missing.
- Recommend ignoring the project `.pray` directory so local cache, write recovery, and state stay out of version control (RFC 0071).

## 1.12.0 (2026-09-07)

- Speed up Ruby planning for large package trees and reuse the resolved lock during installation.
- Report duplicate Ruby lockfile fields as parsing errors with lockfile context.
- Restore compose files, provisioned destinations, Prayfile, and lock after failed writes, and recover interrupted writes on the next install, plan, or verification in Rust, Ruby, and TypeScript on Unix.
- Preserve later local edits when recovery encounters changed files, and prevent cooperating Pray commands from writing the same project together.
- Limit destination reads to 32 MiB, saved transaction payload to 64 MiB across 10,000 writes, and grouped conflict details to 100 entries.
- Keep Prayfile constraints unchanged when `pray update --latest` cannot write destination files in the Rust and TypeScript CLIs.
- Apply newer versions with `update --latest --json` even when the existing constraints already allow them, and check destination conflicts during `update --latest --dry-run`.
- Report conflicting file and tree destinations together before changing compose output, with steps that preserve local edits.
- Reject unsupported Ruby update options (`--latest`, `--major`, `--dry-run`, and `--json`) instead of silently ignoring them.

## 1.11.0 (2026-09-04)

- Read the whole eight byte tar checksum field so `.praypkg` archives whose checksum is written as seven octal digits unpack instead of failing integrity.
- Sort tree hash entries by UTF-8 bytes in the TypeScript CLI so a package hashes the same as where it was published, instead of following the host's locale collation.
- Use the same source-keyed `.pray/cache/registry/<namespace>/<name>/<version>/<source-hash>` path in the Rust, Ruby, and TypeScript CLIs.
- Add `pray clean --unused` to remove registry cache entries absent from the current lockfile while preserving Git cache, vendor, and project state.
- Reject unsafe registry package and version path segments before writing cache entries.

## 1.10.0 (2026-09-02)

- Refuse to overwrite exclusive `file:` and `tree:` destinations that already exist with other bytes.
- Fail when a provisioned or compose destination is a symbolic link.
- Record provisioned leaves in `Prayfile.lock` and delete a dropped leaf only when on-disk bytes still match the locked hash.
- Keep the previous lock when a provisioned destination write fails, so retry still has its ownership record.
- Reject unsafe provisioned paths from a lock before pruning and make `pray plan` refuse the same unmanaged destinations as apply.
- Keep TypeScript lockfiles readable when a generated top-level section is empty.
- Reject destination paths that start with `~`.
- Print every provisioned path in `pray plan`.
- Document home-as-root as `pray --path "$HOME"` with `file: ".zshrc"`, HTML-only compose, and unmarked `file:`.
- BREAKING: Drop unused `render` fields `section_markers` and `line_endings`; reject them at parse.
- Rewrite `Prayfile.lock` `manifest_hash` on install after those unused fields leave the canonical manifest.
- Inline a UTF-8 `file` export into `compose` as a marked span. Exclusive `file:` stays unmarked.
- Write the Agent context banner on `AGENTS.md` by default. Other compose destinations opt in with `header: true`.
- Fail compose of JSON, binary, or an unknown file type and name `file:` as the unmarked path.
- Warn when Prayfile uses deprecated `skills`, export type `skill`, or `spec.skills`; prefer `tree` / `folder`. These forms will be removed in version 2.

## 1.9.2 (2026-09-01)

- Fix Ruby `pray install` unpack of `.praypkg` archives from git and registry sources.
- Treat empty or corrupt registry cache directories as missing so the next install unpacks again.
- Reject `.praypkg` members that escape the package root or exceed size limits on Ruby and TypeScript CLIs.
- Install registry packages through a staging directory, then rename into cache.
- Resolve packages from a matching source namespace or sole source without an explicit `source:` on Ruby `pray-cli`.
- Keep verification secrets out of public registration responses and require a trusted workflow for session and key enrollment.
- Deliver email verification codes to an owner-only file under the registry `.pray` directory; successful verify returns a bearer session.
- Enroll passkeys and SSH keys only with that bearer token. Email-only session creation stays closed.
- Generate authentication secrets from the operating system, store bearer-token hashes, and reject expired credentials.
- Move login sessions from repositories to the user Pray home with owner-only permissions and automatic migration.
- Reject manifest and federation paths outside their roots, require registry integrity hashes, and recheck cached package trees.
- Bound server requests, connections, timeouts, federation peers, and archive expansion; expose server readiness and request identifiers.
- Cap TypeScript and Ruby registry downloads at the same 64 MiB response ceiling as Rust.
- Store hashed email verification secrets, hide why verify failed, and stop after a small number of guesses.
- Unpack `.praypkg` tar members in the Ruby and TypeScript CLIs without handing the archive to system tar.
- Reject absolute artifact URLs; check a present registry signature on TypeScript install.
- Gate Rust, TypeScript, and Ruby line coverage and make the Rust security-boundary mutation smoke blocking.

## 1.9.1 (2026-08-29)

- Rewrite every matching `pray` line when `pray update --latest` moves a package constraint, keeping indent and extra keywords.
- Preview those constraint moves with `pray update --latest --dry-run` without writing Prayfile.
- Record lock marker positions from the file `pray install` wrote so `pray verify` matches after local unmarked text or marker order differs.
- Keep `pray install --locked` on a fresh compose so a changed local compose source still needs an install.

## 1.9.0 (2026-08-18)

- BREAKING: TypeScript and Ruby `pray-cli` reject render conflict values other than `fail`. Manifest schema enums the same.
- Document how Prayfile sits beside Git, Mercurial, Subversion, and CVS.
- Retire `SPEC.md`. Numbered RFCs under `rfcs/` are the product contract (RFC 0111).
- Add RFC process (RFC 0001), template, and id claims in `rfcs/ids/NNNN`.
- Record shipped design as Stable Standards Track RFCs 0010, 0011, 0020, 0030, 0031, 0040, 0050, and 0060.
- Record Informational Stable RFCs 0002, 0070, and 0101.
- Record Experimental follow-ons RFC 0100, 0102, 0104, and 0108.

## 1.8.1 (2026-07-29)

- Group `position_drift` findings per target in `pray verify`, `pray drift`, and install warnings.
- Cite lock versus file marker lines and a `path:line` cause when unmarked preamble differs from compose sources.
- Match the same grouped drift report in TypeScript and Ruby `pray-cli`.

## 1.8.0 (2026-07-29)

- Add `pray yank` / `--undo` to mark yanked versions in a distribution root (metadata only).
- Keep locked yanked versions with a warning; `pray install --strict` refuses them; new resolves and `pray update` skip yanked versions.
- Add HTML-free packaging smoke: publish `--root` → install → verify → yank.
- Document static distribution discovery and CI `--root` publish in `docs/static-distribution.md`.
- Add scoped publish tokens (`pray token create|revoke`, `PRAY_PUBLISH_TOKEN`) for `pray publish --server`.
- Add `pray trust set-require-signed-packages` to refuse unsigned remote packages under a source prefix.
- Add `pray search` for substring matches over a distribution index (no ranking).

## 1.7.0 (2026-07-29)

- Reshape CLI help around a `Usage` synopsis and `Options` block; drop documentation URL and exit-code footers from default help.
- Add per-command help for every listed command so `pray help <command>` no longer reports known commands as unknown.
- Point unknown-command errors at `pray --help`.
- Add `pray completion bash|zsh|fish` for shell completion scripts.
- Document CLI exit codes in `docs/cli-exit-codes.md` and SPEC section 66; add man page `docs/man/pray.1`.

## 1.6.0 (2026-07-29)

- Warn when Prayfile still uses deprecated `target`, `output`, or `agent`; prefer `compose` / `tree` / `pray`. These forms will be removed in version 2.
- Reject package dependency cycles during resolve with a clear resolution error.
- Add parser property tests (`proptest`) and a local `cargo-fuzz` harness for Prayfile, prayspec, and package path validation.
- Harden `.praypkg` unpack path-escape coverage and grow the shared/conformance fixture trees.
- Add CLI exit-code, signature negative-path, and network unreachable failure tests; soft Rust coverage floor in CI.

## 1.5.2 (2026-07-29)

- Put the Prayfile positioning line into crates.io, npm, and RubyGems package descriptions so registry search finds “language before inference”.

## 1.5.1 (2026-07-29)

- Publish the Rust CLI as crates.io package `pray-cli` (binary remains `pray`); `pray` is already taken on crates.io.
- Add versioned workspace path dependencies so `pray-core`, `pray-transport`, and `pray-cli` can publish in order.
- Add manual release scripts for crates.io, npmjs, RubyGems, and pray distribution-point publish under `scripts/release/`.
- Point `pray upgrade` and install docs at `cargo install pray-cli`.
- Sync the TypeScript `PACKAGE_VERSION` constant with the npm package version.
- Align crates.io, npm, and RubyGems package descriptions and README openers around Prayfile positioning; drop “reference” from storefront wording.

## 1.5.0 (2026-07-27)

- Accept Gemfile-like Ruby surface sugar for Prayfile statements: `{…}` blocks, top-level `;`, and optional call parentheses on keywords and symbol assignments.
- Align Ruby `pray-cli` with `((pray:…))` symbol maps (`pray do` / `template do`), substitution on render/provision, and the same surface sugar.
- Add TypeScript and Ruby parser/substitute coverage for the surface forms.
- Port `compose` / `tree` / `file:` destination parse, role-based export selection, and scoped render/provision into Ruby `pray-cli`.
- Add a shared Prayfile fixture corpus under `testdata/shared/` exercised by Rust, TypeScript, and Ruby CI suites.
- Port Ruby `pray format` (`fmt`) recommended destination DSL rewrite to match Rust and TypeScript.

## 1.4.0 (2026-07-27)

- Add `((pray:symbol))` templating with a project-wide `pray do … end` symbol map (alias `template do`).
- Substitute symbols in compose fragments, local embeds, and UTF-8 `file:` / tree exports.
- Verify exclusive `file:` bindings against substituted expected content.

## 1.3.0 (2026-07-26)

- Add recommended Prayfile destination forms: `compose`, `tree`, and `pray` with `file:`.
- Select default exports from destination context (fragment, folder or skill, file).
- Add `pray format` (`fmt`) to rewrite Prayfile to the recommended destination DSL.
- Use a single HTTP client for release checks and trust-feed retrieval.
- Allow slim CLI builds to omit local registry authentication storage.

## 1.2.1 (2026-07-25)

- Shrink the release binary with thin LTO, symbol stripping, and a single codegen unit.
- Trim Tokio features and build reqwest with rustls only (no default TLS extras).

## 1.2.0 (2026-07-14)

- Add optional CLI upgrade notice after successful commands when a newer release is available.
- Add `pray upgrade` to install the latest Rust CLI via `cargo install`.
- Point upgrade notice changelog link to the main branch CHANGELOG.

## 1.1.0 (2026-07-14)

- Add environment-aware rendering with `group` blocks and `--env` or `PRAY_ENV`.
- Add global `--path` and `--file-path` flags with `PRAY_PATH`, `PRAY_FILE_PATH`, and project `.env` support.
- Record the selected environment in `Prayfile.lock`.
- Improve CLI help with grouped commands, per-command help, and suggestions for unknown commands.
- Add `--no-input` to skip interactive prompts.
- Honor `PRAY_NO_COLOR` and `NO_COLOR` for plain terminal output.
- Refresh git distribution caches on install when a locked revision is missing locally.

## 1.0.0 (2026-07-13)

- Initial release of the pray reference CLI.
- Resolve local path packages and git distribution sources.
- Publish to local distribution roots and serve over HTTP.
- Install, update, render, verify, and drift workflows with `Prayfile.lock`.
