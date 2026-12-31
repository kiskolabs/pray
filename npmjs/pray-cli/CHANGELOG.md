# CHANGELOG

## 2.1.1 (2026-12-31)

- Preserve closing parentheses inside quoted arguments such as `compose("a)b.md") do`.
- Ship the CLI as a smaller bundle with separate `pray-cli/cli` and `pray-cli/parse` entry points.
- Keep local edits when a nonempty composed file loses every marker pair recorded in `Prayfile.lock`. Planning and writing now stop and leave the file and lock unchanged.
- Run `pray verify --strict` before writing to an existing installation. If markers are missing, save a copy outside the project and reconcile local edits before restoring the markers or moving the file aside to regenerate it.

## 2.1.0 (2026-12-27)

- Match Rust and Ruby manifest hashes when a `publish` destination uses the default package selection. If an older lock reports a manifest change, review `pray plan`, run `pray install` and check the lock diff before using frozen mode.
- Create a `compose` block per target with `pray init`. For example, `--targets tool_a,tool_b` selects `INSTRUCTIONS.md` and `TOOL_B.md`. Use only ASCII letters, digits, underscores and hyphens in target names.
- Declare `tree ".agents/skills"` explicitly if you need it. New starter files no longer include a skills folder by default.

## 2.0.0 (2026-12-26)

- Send feedback to the selected package source. Choose one decision and one package or installed span. Check with the recipient before resending an unconfirmed submission.
- Keep feedback notes out of public package pages. Treat feedback as unauthenticated.
- Restore locked local registry packages from a complete new vendor copy. Preserve the hidden archive and metadata files. Recheck the receiving project's publisher policy before use.
- Refuse denied registry sources and require verified Ed25519 signatures for publisher allowlists.
- Validate the 32-byte Ed25519 seed from `--signing-key PATH` or `PRAY_SIGNING_KEY` even during a dry run. Reject empty signatures during verification.
- Preserve valid signatures on unchanged versions. Use `pray publish --root PATH --resign` with a signing key to rebuild from local source without changing the publication time or yank state.
- Publish with a two-part registry name. Bare local path names still work.
- Reject repeated package names and unsupported lock evidence. Check span ownership and source checksums with `pray verify --strict`.
- Repair a path-only Ruby 1.27.0 lock missing its empty source list with `pray install --offline`.
- Include publications at the boundary second with `replay_from` on the experimental HTTP index.
- Show command help for `token` and `completion`. Executing these unsupported verbs returns exit 8.
- Keep using `prayfile "1"` and existing lockfiles. The deprecated keywords scheduled for removal still work in 2.0.0.
- Carry upstream attribution, license details and change statements into packaged guidance.
- Include the declared license, homepage, source and changelog links in new catalog versions. Preserve those fields during sync.
- Match Rust and Ruby manifest hashes in Node when package roles are empty or bindings are absent. For affected Node locks, review `pray plan` and run `pray install` before verifying again.
- List a license file when declaring a license. Supply authors or copyright for publication and identify the source of conversions and forks.
- Check every selected package with `pray publish --strict --dry-run`. Use `--metadata-only` to allow a declared license without packaged text.
- Review licenses in search, plan and install output. Run `pray license` offline to locate the documents for locked versions.
- Withdraw or restore a version in a local catalog with `pray yank` or `pray yank --undo`. Refresh the shared Git mirror for new online installs without a pinned revision.

## 1.33.0 (2026-12-23)

- Run `pray install --adopt` to keep edits and deletions when importing a copied Git fork. Pin each new fork to the exact commit you copied.
- Detect stale archive digests during frozen installs. Review `pray plan` and refresh older locks with `pray install` while the source is available.
- Skip prereleases for wildcard requests and detect reordered packages in legacy destinations.
- Keep the original publication time when restoring a missing torrent descriptor.
- Correct rounding in moving-average type-token ratios reported by `pray analyze`.

## 1.32.0 (2026-12-22)

- Show package resolution, Git transfers and cache waits in the terminal or with `-v`. Report update results after the write succeeds.
- Refresh each Git catalog and upstream branch once per update, including previews. Use the same commit when constraints change.

## 1.31.0 (2026-12-20)

- Keep the previous archive if the resolved specification or package contents change before packing. Reject linked package files.
- Use a temporary tar file when packing so compression can finish without waiting for input from Node.
- Reject sparse package files, including GNU sparse maps in PAX headers. Skip unused PAX values without buffering the whole header. Report failures to create or write temporary files as I/O errors. Allow up to 64 MiB plus one byte of temporary disk space per unpack on Unix when Node can use the disk-backed reader.
- Compare managed text using the same line endings as rendering. Keep interior blank lines and trailing spaces when checking for edits.
- Keep `pray sync` downloads on the selected peer and reject HTTP redirects.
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
- Preserve the complete report when piping large JSON results to another command.

## 1.30.0 (2026-12-19)

- Preview updates with `pray update --dry-run --diff` and apply the reviewed plan only with `--expect ID` (RFC-0125).
- Print a JSON update preview with `pray update --dry-run --json` without file contents.
- Keep unrelated Git catalogs and packages locked during `pray update PKG`. Refuse the update if a shared catalog drops or replaces a locked release that must stay unchanged.
- List the same changed `compose`, `file:`, and `tree:` destinations in update previews and applied updates, including removed files.
- Include required dependency upgrades in the plan ID so `--expect` rejects a different release after review.
- Fix false version conflicts when packages share dependencies that vary by release.
- Apply changes to `compose` order without losing local text between managed blocks.
- Preserve unmarked local text in managed destinations. Refuse to replace a different nonempty file unless the lock already lists that output.
- Refuse destination paths and redirected parents that leave the project before reading or writing files.
- Check complete managed marker pairs before verify, plan, and write. Leave the destination and lock unchanged when markers are damaged or duplicated.
- Refuse an install that sees a changed recipe, lock, or local package file during the write. After an interrupted install, undo uncommitted destination writes unless a later local edit blocks recovery.
- Require hard links on the same filesystem for file replacement. The destination may briefly disappear during the write.
- Preserve edits between writes to the same file. Stop if pray detects a conflicting edit during replacement or removal.
- Avoid restoring the old file during rollback if another program deleted it or wrote the same content as pray.
- Stop checks and update previews when an interrupted write needs recovery. Back up local edits, keep `.pray/write-state` intact, and run `pray plan` with the updated CLI.
- Reduce time spent hashing in Node.js without changing manifest or lockfile hashes.

## 1.29.0 (2026-12-17)

- Keep Git declarations inside packaged prayspecs and reject credential-shaped or query-bearing network Git URLs before opening the origin cache.
- Show bounded conflict excerpts and omitted-path counts when a path-fork update cannot merge cleanly.
- Group paths that received line merges in the update summary.

## 1.28.0 (2026-12-16)

- Accept the installed layout of compose targets in `pray install --locked` and `--frozen` when their managed blocks follow locally arranged text.
- Detect missing or changed provisioned files in frozen installs.
- Explain how to preserve changes when a managed block prevents installation.
- Combine independent line edits when updating text files in a path fork (RFC 0114).
- Import and update path forks from Git. Restore a missing merge base with `pray upstream recover` (RFC 0123).
- Resolve required transitive dependencies without composing their exports unless declared.
- Keep locked yanked releases in installs and reject them with `--strict`.
- Sign package publications with Ed25519 and apply registry signing policy during install.

## 1.27.1 (2026-12-03)

- Run `pray --rm` with a temporary copy of persistent trust state.
- Import Git signer keys after confirmation with `--trust`. Add `--global` to use the default trust policy.

## 1.27.0 (2026-12-02)

- Let `pray install` use prayers from installed RubyGems, npm, Cargo, Hex, and PyPI packages declared in Prayfile (RFC 0122, experimental).

## 1.26.3 (2026-11-12)

- Allow `pray install` to refresh the lock when a managed span already matches the fresh render but the lock ideal is stale. Keep failing when the on-disk body matches neither, and name move-aside recovery instead of a force flag.

## 1.26.2 (2026-11-06)

- Reduce wall and CPU time for resolve and tree hashing through the shared `pray-core` path without changing install results.

## 1.26.1 (2026-11-02)

- Show required dependencies and optional versioned referrals separately in `pray explain`.
- Keep render checks consistent with planning and writes for managed files that contain local content.

## 1.26.0 (2026-10-30)

- Show package `related` references in `pray explain` without resolving or fetching them.
- Add `pray search` for deterministic distribution-index substring search through declared, local, and HTTP sources. Optional latest-version summaries are labeled as unverified catalog claims.
- Make render checks and planning use the reconciled bytes that writes produce, removing only unchanged retired spans and preserving edited retired or unknown spans for review.

## 1.25.0 (2026-10-26)

- Publish this CLI package to jsr.io as `@kiskolabs/pray-cli` (version synced with npm). Library imports stay on `pray-core` / `@kiskolabs/pray-core`.
- Support Deno and Bun for `runCli` and the `pray` binary. Support Cloudflare Workers and browsers through `pray-cli/parse` (jsr `@kiskolabs/pray-cli/parse`), which re-exports `pray-core/parse`.

## 1.24.0 (2026-10-26)

- Depend on `pray-core` for library behavior. This package is the `pray` CLI only; library imports use `pray-core` / `@kiskolabs/pray-core`.

## 1.23.0 (2026-10-26)

- Leave package catalog JSON bytes alone when publish reports a version unchanged. A load and rewrite round trip no longer strips trailing newlines or reorders keys such as `artifact_hash` relative to `yanked`.
- Publish the TypeScript library to jsr.io as `@kiskolabs/pray-cli` with version synced to npm.
- Refuse private, parent-relative, and symbolic-link paths from distribution readers. Reject symbolic-link source files and package paths.
- Treat `~> 1.4` as allowing later 1.x releases and keep `~> 1.4.0` within the 1.4 patch line.
- Render every legacy target output and enforce `max_bytes`.
- Require an existing unchanged lock for `install --locked` and `--frozen`. Make frozen install and `render --check` verify current destinations without opening a write transaction.
- Refuse two packages or exports that claim the same provisioned destination, and name both owners in the error.
- Return usage errors for covered invalid command arguments and remove URL userinfo from shared HTTP errors.
- Reduce repeated parser and render scans. The packed npm package is about 43 percent smaller and no longer ships production source maps.

## 1.22.0 (2026-10-22)

- Keep and create catalog `derived_metadata` on publish. Unchanged republishes and version appends no longer strip historical summaries, topics, or embeddings.
- Ignore leftover project git full clones when resolving a shared bare or stub catalog. Install renames those leftovers so they cannot shadow the locked revision.
- Print a pray-level recovery hint when a locked git revision is missing from the shared bare or when catalog checkout fails.
- On path-fork upstream merge conflict, name the reset-then-rebrand workflow and tag the error as `upstream_merge_conflict`. `pray update --help` documents the same steps.
- Print `published` / `unchanged` lines and a count footer after `pray publish` (same shape as `--dry-run`). Add global `-q`/`--quiet` and `-v`/`--verbose` for non-error status stdout across publish, apply, install, plan, doctor, unlock, update, outdated, and would-conflict. Redact URL userinfo in publish and doctor lines.
- Conflict when a path fork deleted an upstream file and upstream later changes that file, instead of restoring it silently.
- Publish shared bare git clones through a temporary directory, `*.lock.d`, and `.pray-ready` marker. Prefer `git show` for lazy catalog fill; set `GIT_NO_LAZY_FETCH` when offline.
- Bound git catalog archive and `git show` blob fills to the same size ceilings as `.praypkg` unpack; probe sizes before buffering; unpack through the shared tar validators instead of system tar.
- Publish project git catalogs through staging, an advisory lock, and atomic rename; refuse stub `.pray-git-dir` paths that are not the expected shared bare.
- Recover stale git cache lock directories after ten minutes; wait up to about one minute for a live lock; name the lock path on timeout.
- Lock catalog file fill and publish blobs through a partial rename; re-check catalog match under the materialize lock.
- Refuse absolute federation and torrent artifact URLs; refuse URL-shaped registry and catalog artifact paths; validate prayspec member paths on parse and tree hash.
- Make `pray update --latest --dry-run` list would-conflict path-fork paths before write.

## 1.21.0 (2026-10-21)

- Read package catalogs whose `published_at` is an RFC 3339 string or JSON null.
- Keep prayer sources under `prayers/<name>/`, beside `prayers/v1/` when this project publishes. `prayers/v1/packages/` is catalog metadata. A root `packages/` folder is not a pray source convention.
- Prevent commands from changing the calling repository when a Git hook passes repository variables such as `GIT_DIR` or `GIT_WORK_TREE`. Explicit Git configuration, including CI credentials and URL rewrites, still applies.
- Refuse a damaged Git cache that resolves to a parent repository before changing its remote.

## 1.20.0 (2026-09-18)

- Fetch a locked git catalog revision during `pray install` when the local cache does not have that commit yet. `pray install --offline` still refuses a missing commit.
- Refuse `pray install --offline` when a git catalog is not already in the local cache, instead of cloning it. A global cache seed still works.
- Honour a locked git revision for a local file catalog. Install does not read the origin worktree after that checkout fails.
- Keep git catalog objects in the shared cache. The project catalog is a file tree without a git directory.
- When a locked git revision is missing from a shallow cache, fetch the missing history instead of only that one commit.
- Keep an unchanged published version when a later `pray publish` uses a different publisher label.
- Keep `pray drift` clean after `pray install` when a compose block adds a local file after a package dest already had.

## 1.19.0 (2026-09-18)

- Declare named `publish` remotes in Prayfile (RFC 0118). `pray publish` uses them when dest flags are omitted, and publishes only path-owned packages.

## 1.18.0 (2026-09-17)

- Clone a git catalog without unused package blobs, and fetch a used package file when install needs it.
- Skip cloning a git catalog when no package uses that source.
- Fetch a used git catalog once on `pray update` instead of fetching it twice.
- Keep packages from two git sources that share a clone URL when each source names a different `subdir`.
- Share one git object store for those subdirectory checkouts.
- Import signing keys with `pray trust import-repo` after a catalog was cloned only through `subdir` sources.
- Reuse registry package metadata during one command so `pray update --latest` does not download the same package JSON twice.
- Skip a second resolve when `pray update --latest` does not rewrite constraints or upstream pins, and still refresh path-fork files when needed.

## 1.17.0 (2026-09-16)

- Locate local prayers through a path source of any directory name (RFC 0117). `pray prayer init` adds `source "local"` when needed and declares `pray "local/project"` once. Version is optional until `pray package` or `pray publish`. `.agents/project.md` remains a compose shortcut for one local file.
- Copy upstream files into an empty path-fork tree on `pray install` and `pray update` (RFC 0116). Extra listed overlay files stay. `pray outdated` lists fork files that differ from the locked upstream. An identity-only fork uses empty `spec.files`; refresh lists content paths, not the prayspec file.
- Refuse a local path with `file:` and a local path inside `tree`. Compose still embeds local fragments. Package `file:` and package `tree` stay.
- Name dest versus lock on `pray verify`, dest versus a fresh render on `pray drift`, and dest write on `pray render`. Dry-run of a write is `pray plan`. Listed local compose files stay on `pray install`.
- Write `.praytorrent.json` when `v1/distribution.json` lists `protocols: ["torrent"]` (RFC 0062). `pray repo init` writes empty protocols.
- Parse `spec.maintainers` as a string array, and accept `spec.pray_version` as an alias for `spec.prayfile_version`.
- Re-embed a changed local compose source on `pray install`, `pray update`, and `pray plan`, and print its `sha256` as `checked` or `was`. List local checksum drift under `pray outdated`.

## 1.16.0 (2026-09-15)

- Resolve a local `.praypkg` from `tarball:`, including offline when the archive is on disk.
- Refuse two-package dependency cycles during resolve, matching the Rust CLI.
- Check dest files against `Prayfile.lock` managed spans without resolving packages (`inspect_locked_destinations`, RFC 0106).

## 1.15.0 (2026-09-15)

- Refresh path-fork trees with `pray update`. Rewrite `spec.upstream` pins with `pray update --latest` when the pin does not admit the latest upstream version. `pray update --latest --dry-run` prints the planned pin and does not write (RFC 0114). A rewritten fork spec keeps homepage, source URIs, prayfile version, and metadata.
- Keep a listed package spec in `spec.files` when packing; refuse a repeated or aliased content path in the package archive.
- Use the current project for a later install after an earlier in-process command in another directory.

## 1.14.0 (2026-09-14)

- Keep an unchanged package version's artifact, first-publish time, and yank when `pray publish` runs again (RFC 0061).
- Write `published_at` as UTC Unix seconds in registry and federation JSON.
- Emit absent package locators and an absent target `max_bytes` as null in the canonical manifest JSON so `manifest_hash` matches the other CLIs.

## 1.13.0 (2026-09-08)

- Record and verify package upstream pins in `.prayspec` and `Prayfile.lock`. Refuse path-fork updates until this CLI can refresh the path tree safely (RFC 0114).

## 1.12.1 (2026-09-08)

- Refresh a locked git catalog during `pray install` when a newly declared package is missing from the pinned revision, and name that revision with `pray update` if it is still missing.

## 1.12.0 (2026-09-07)

- Restore compose files, provisioned destinations, Prayfile, and lock after failed writes, and recover interrupted writes on the next install, plan, or verification on Unix.
- Preserve later local edits when recovery encounters changed files, and prevent cooperating Pray commands from writing the same project together.
- Limit destination reads to 32 MiB, saved transaction payload to 64 MiB across 10,000 writes, and grouped conflict details to 100 entries.
- Keep Prayfile constraints unchanged when `pray update --latest` cannot write destination files.
- Apply newer versions with `update --latest --json` even when the existing constraints already allow them, and check destination conflicts during `update --latest --dry-run`.
- Report conflicting file and tree destinations together before changing compose output, with steps that preserve local edits.

## 1.11.0 (2026-09-04)

- Read the whole eight byte tar checksum field so `.praypkg` archives whose checksum is written as seven octal digits unpack instead of failing integrity.
- Sort tree hash entries by UTF-8 bytes in the TypeScript CLI so a package hashes the same as where it was published, instead of following the host's locale collation.
- Share the source-keyed registry cache path with the Rust and Ruby CLIs.
- Add `pray clean --unused` for lockfile-driven registry cache cleanup.
- Reject unsafe registry package and version path segments.

## 1.10.0 (2026-09-02)

- Refuse to overwrite exclusive `file:` and `tree:` destinations that already exist with other bytes.
- Fail when a provisioned or compose destination is a symbolic link.
- Record provisioned leaves in `Prayfile.lock` and delete a dropped leaf only when on-disk bytes still match the locked hash.
- Keep the previous lock when a provisioned destination write fails, so retry still has its ownership record.
- Keep TypeScript lockfiles readable when a generated top-level section is empty.
- Reject destination paths that start with `~`.
- Print every provisioned path in `pray plan`.
- BREAKING: Drop unused `render` fields `section_markers` and `line_endings`; reject them at parse.
- Inline a UTF-8 `file` export into `compose` as a marked span. Exclusive `file:` stays unmarked.
- Write the Agent context banner on `AGENTS.md` by default. Other compose destinations opt in with `header: true`.
- Fail compose of JSON, binary, or an unknown file type and name `file:` as the unmarked path.
- Warn when Prayfile uses deprecated `skills`, export type `skill`, or `spec.skills`; prefer `tree` / `folder`. These forms will be removed in version 2.

## 1.9.2 (2026-09-01)

- Align package version with the 1.9.2 release.
- Reject `.praypkg` members that escape the package root or exceed size limits; unpack through staging into cache.
- Move login sessions to the user Pray home with owner-only permissions and migrate legacy repository sessions.
- Reject manifest and federation paths outside their roots; require registry hashes and recheck cached package trees.
- Bound server requests, connections, timeouts, and federation peers; expose readiness and per-request identifiers.
- Cap registry downloads at 64 MiB; unpack `.praypkg` tar members without system tar; reject absolute artifact URLs and check a present registry signature.
- Enforce a measured line-coverage floor in CI.

## 1.9.1 (2026-08-29)

- Rewrite every matching `pray` line when `pray update --latest` moves a package constraint, keeping indent and extra keywords.
- Preview those constraint moves with `pray update --latest --dry-run` without writing Prayfile.

## 1.7.0 (2026-07-29)

- Reshape CLI help around a `Usage` synopsis and `Options` block; cover every listed command; point unknown-command errors at `pray --help`.

## 1.6.0 (2026-07-29)

- Add `login` with passkey and ssh-agent modes; persist sessions in `.pray/session.json`.
- Add `upgrade` via `npm install -g pray-cli@latest`.
- Honor `update --major|--latest|--dry-run|--json`, `plan --remote`, and `outdated --remote`.
- Implement `trust import-repo` and `trust import-registry` for local and http(s) sources.

## 1.5.2 (2026-07-29)

- Put the Prayfile positioning line into the npm package description for registry search.

## 1.5.1 (2026-07-29)

- Sync `PACKAGE_VERSION` with the package version and add `prepublishOnly` build for npm publish.
- Rework package description and README opener to match Prayfile positioning.

## 1.5.0 (2026-07-27)

- Accept Gemfile-like Ruby surface sugar for Prayfile statements: `{…}` blocks, top-level `;`, and optional call parentheses.
- Add parser coverage for symbol maps and surface forms alongside substitute tests.
- Exercise the shared `testdata/shared` Prayfile corpus alongside Rust and Ruby.

## 1.3.0 (2026-07-26)

- Add destination DSL parsing: `compose`, `tree`, and `file:` blocks in `Prayfile` for scoped rendering and exact file bindings, matching `pray-core`.
- Add role-based export selection (`fragment`, `folder`, `file`) so packages without an explicit `export:` resolve unambiguous exports automatically.
- Add `format`/`fmt` command to rewrite a legacy `Prayfile` into the recommended destination DSL and normalize marker comments in rendered lockfile outputs.
- Emit `pray` as the canonical package declaration keyword when formatting or editing manifests, while still accepting `use`, `include`, `agent`, and `package` on read for backward compatibility.

## 1.1.0 (2026-07-14)

- Add environment-aware rendering with `group` blocks and `--env` or `PRAY_ENV`.
- Add global `--path` and `--file-path` flags with `PRAY_PATH`, `PRAY_FILE_PATH`, and project `.env` support.
- Record the selected environment in `Prayfile.lock`.
- Improve CLI help with grouped commands, per-command help, and suggestions for unknown commands.
- Add `--no-input` to skip interactive prompts.
- Honor `PRAY_NO_COLOR` and `NO_COLOR` for plain terminal output.
- Refresh git distribution caches on install when a locked revision is missing locally.

## 1.0.0 (2026-07-13)

- Initial npm release of `pray-cli`.
- Resolve local path packages and git distribution sources.
- Publish to local distribution roots and serve over HTTP.
- Install, update, render, verify, and drift workflows with `Prayfile.lock`.
- Git distribution integration tests for install, locked revision, and update.
