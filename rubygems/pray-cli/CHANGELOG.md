# CHANGELOG

## 2.1.1 (2026-12-31)

- Preserve closing parentheses inside quoted arguments such as `compose("a)b.md") do`.
- Load the HTTP client on the first HTTP request, saving memory on local commands.
- Keep local edits when a nonempty composed file loses every marker pair recorded in `Prayfile.lock`. Planning and writing now stop and leave the file and lock unchanged.
- Run `pray verify --strict` before writing to an existing installation. If markers are missing, save a copy outside the project and reconcile local edits before restoring the markers or moving the file aside to regenerate it.

## 2.1.0 (2026-12-27)

- Match Rust and Node manifest hashes for `publish` destinations and the `only` and `except` folder filters. If an older Ruby lock reports a manifest change, review `pray plan`, run `pray install` and check the lock diff before using frozen mode.
- Generate `compose` blocks with `pray init` so new projects install without deprecated keyword warnings. Use only ASCII letters, digits, underscores and hyphens in `--targets` names.

## 2.0.0 (2026-12-26)

- Send feedback to the selected package source. Choose one decision and one package or installed span. Check with the recipient before resending an unconfirmed submission.
- Keep feedback notes out of public package pages. Treat feedback as unauthenticated.
- Restore locked local registry packages from a complete new vendor copy. Preserve the hidden archive and metadata files. Recheck the receiving project's publisher policy before use.
- Refuse denied registry sources and require verified Ed25519 signatures for publisher allowlists.
- Sign local and server publications with `--signing-key PATH` or `PRAY_SIGNING_KEY`. Reject an invalid Ed25519 seed even during a dry run.
- Preserve valid signatures on unchanged versions. Use `pray publish --root PATH --resign` with a signing key to rebuild from local source without changing the publication time or yank state.
- Publish with a two-part registry name. Bare local path names still work.
- Reject repeated package names and unsupported lock evidence. Check span ownership and source checksums with `pray verify --strict`.
- Repair a path-only Ruby 1.27.0 lock missing its empty source list with `pray install --offline`.
- Include publications at the boundary second with `replay_from` on the experimental HTTP index.
- Show command help for `upgrade`, `token` and `completion`. Executing these unsupported verbs returns exit 8.
- Keep using `prayfile "1"` and existing lockfiles. The deprecated keywords scheduled for removal still work in 2.0.0.
- Keep upstream attribution, license details and change statements when reading and packaging guidance.
- Include the declared license, homepage, source and changelog links in new catalog versions. Preserve those fields during federation and sync.
- List a license file when declaring a license. Supply authors or copyright for publication and identify the source of conversions and forks.
- Validate the full selection in `Pray::Publish.publish_to_root` and `publish_to_server` before writing or contacting a registry.
- Check every selected package with `pray publish --strict --dry-run`. Use `--metadata-only` to allow a declared license without packaged text.
- Review licenses in search, plan and install output. Run `pray license` offline to locate the documents for locked versions.
- Withdraw or restore a version in a local catalog with `pray yank` or `pray yank --undo`. Refresh the shared Git mirror for new online installs without a pinned revision.

## 1.33.0 (2026-12-23)

- Run `pray install --adopt` to keep edits and deletions when importing a copied Git fork. Pin each new fork to the exact commit you copied.
- Check archive and tree digests during frozen installs. Review `pray plan`, run `pray install` with the source available and refresh vendored copies with `pray vendor`.
- Skip prereleases for wildcard requests and align partial version comparisons with the Rust and Node clients.
- Preserve the lock environment when converting to and from a hash. Detect reordered packages in legacy destinations.
- Keep the original publication time when restoring a missing torrent descriptor.
- Correct rounding in moving-average type-token ratios reported by `pray analyze`.

## 1.32.0 (2026-12-22)

- Show package resolution, Git transfers and cache waits in the terminal or with `-v`. Report update results after the write succeeds.
- Refresh each Git catalog and upstream branch once per update, including previews. Use the same commit when constraints change.
- Make `outdated --remote` check Git catalogs for newer packages and show versions blocked by constraints.

## 1.31.0 (2026-12-20)

- Keep the previous archive if the resolved specification or package contents change before packing. Reject linked package files.
- Reject sparse package files, including GNU sparse maps in PAX headers. Skip unused PAX values without buffering the whole header. Report temporary file write failures as I/O errors. Allow up to 64 MiB plus one byte of temporary disk space per unpack.
- Compare managed text using the same line endings as rendering. Keep interior blank lines and trailing spaces when checking for edits.
- Sync only with configured peers. Review existing `v1/peers.json` files for peers learned by older versions.
- Reject incomplete or oversized HTTP headers and oversized trust feeds.
- Stop unpacking a package when it exceeds 64 MiB. Report corrupt compressed content as an integrity error.
- Preserve quoted prayspec values containing ` = `.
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
- Vendor registry packages with `pray vendor` for offline installs.

## 1.30.0 (2026-12-19)

- Preview updates with `pray update --dry-run --diff` and apply the reviewed plan only with `--expect ID` (RFC-0125).
- Print a JSON update preview with `pray update --dry-run --json` without file contents.
- Keep unrelated Git catalogs and packages locked during `pray update PKG`. Refuse the update if a shared catalog drops or replaces a locked release that must stay unchanged.
- List the same changed `compose`, `file:`, and `tree:` destinations in update previews and applied updates, including removed files.
- Include required dependency upgrades in the plan ID so `--expect` rejects a different release after review.
- Fix false version conflicts when packages share dependencies that vary by release.
- Apply changes to `compose` order without losing local text between managed blocks.
- Preserve unmarked local text in managed destinations. Refuse to replace a different nonempty file unless the lock already lists that output.
- Write required empty lock collections and keep equivalent lock bytes on a no-op install.
- Refuse destination paths and redirected parents that leave the project before reading or writing files.
- Check complete managed marker pairs before verify, plan, and write. Leave the destination and lock unchanged when markers are damaged or duplicated.
- Report duplicate managed blocks in `pray render --check` and `pray drift` without crashing.
- Refuse an install that sees a changed recipe, lock, or local package file during the write. After an interrupted install, undo uncommitted destination writes unless a later local edit blocks recovery.
- Require hard links on the same filesystem for file replacement. The destination may briefly disappear during the write.
- Preserve edits between writes to the same file. Stop if pray detects a conflicting edit during replacement or removal.
- Avoid restoring the old file during rollback if another program deleted it or wrote the same content as pray.
- Stop checks and update previews when an interrupted write needs recovery. Back up local edits, keep `.pray/write-state` intact, and run `pray plan` with the updated CLI.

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

## 1.27.1 (2026-12-03)

- Run `pray --rm` with a temporary copy of persistent trust state.
- Import Git signer keys after confirmation with `--trust`. Add `--global` to use the default trust policy.

## 1.27.0 (2026-12-02)

- Let `pray install` use prayers from installed RubyGems, npm, Cargo, Hex, and PyPI packages declared in Prayfile (RFC 0122, experimental).

## 1.26.3 (2026-11-12)

- Allow `pray install` to refresh the lock when a managed span already matches the fresh render but the lock ideal is stale. Keep failing when the on-disk body matches neither, and name move-aside recovery instead of a force flag.

## 1.26.2 (2026-11-06)

- Reduce wall and CPU time for package resolve, tree hashing, and related install work without changing install results.

## 1.26.1 (2026-11-02)

- Show optional package referrals separately in `pray explain`, exclude them from dependency cycles and trees, and validate their constraints when another declaration selects the target.
- Keep drift, render checks, planning, and writes consistent for managed files that contain local content.

## 1.26.0 (2026-10-30)

- Add validated `related` references to prayspec parsing, rendering, and `pray explain`.
- Make `render --check`, frozen install, and `plan` compare destinations with the bytes the write path would produce. Remove unchanged managed spans retired by the previous lock while preserving edited or unknown spans for explicit review.
- Add `pray search` parity with the stable distribution-index contract. Search package names by substring through a declared source, local distribution root, or registry URL, and label catalog summaries as unverified claims in help.

## 1.25.0 (2026-10-26)

- Bump the gem version to 1.25.0 with the coordinated language-registry cut.

## 1.24.0 (2026-10-26)

- Document `require "pray"` (library, no `Pray::CLI`) versus `require "pray-cli"` (library plus CLI).

## 1.23.0 (2026-10-26)

- Leave package catalog JSON bytes alone when publish reports a version unchanged. A load and rewrite round trip no longer strips trailing newlines or reorders keys such as `artifact_hash` relative to `yanked`.
- Refuse private, parent-relative, and symbolic-link paths from distribution readers. Reject symbolic-link source files and package paths.
- Treat `~> 1.4` as allowing later 1.x releases and keep `~> 1.4.0` within the 1.4 patch line.
- Render every legacy target output and enforce `max_bytes`.
- Refuse two packages or exports that claim the same provisioned destination, and name both owners in the error.
- Emit valid TOML and JSON escapes for lock and manifest values containing control characters.
- Reduce repeated parser and render scans.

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

## 1.18.1 (2026-09-17)

- Fix `pray package` and `pray publish` when the CLI cannot create a staging directory.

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

- Rewrite a two-component pessimistic Prayfile pin on `pray update --latest` (`~> 2.2` to `~> 2.4` when registry latest is 2.4.0), matching the Rust and TypeScript CLIs. Install a newer version that the current constraint already allows.
- Resolve a local `.praypkg` from `tarball:`, including offline when the archive is on disk.
- Refuse two-package dependency cycles during resolve, matching the Rust CLI.
- Check dest files against `Prayfile.lock` managed spans without resolving packages (`inspect_locked_destinations`, RFC 0106).

## 1.15.0 (2026-09-15)

- Refresh path-fork trees with `pray update` (RFC 0114). Rewrite `spec.upstream` pins with `pray update --latest` when the pin does not admit the latest upstream version. Rewrite Prayfile constraints with `pray update --latest` when they do not admit the registry latest version. `pray update --latest --dry-run` prints the planned rewrite and does not write.
- Keep `spec.upstream` in the packaged prayspec. Published registry metadata does not copy that pin.
- Keep a listed package spec in `spec.files` when packing; refuse a repeated or aliased content path in the package archive.
- Use the current project for a later install after an earlier in-process command in another directory.

## 1.14.0 (2026-09-14)

- Keep an unchanged package version's artifact, first-publish time, and yank when `pray publish` runs again (RFC 0061).
- Write `published_at` as UTC Unix seconds in registry and federation JSON.
- Collapse trailing blank lines when composing so a composed file ends with a single newline, matching the other CLIs.
- Order `symbols` before `render` in the canonical manifest JSON so `manifest_hash` matches the other CLIs.

## 1.13.0 (2026-09-08)

- Record and verify package upstream pins in `.prayspec` and `Prayfile.lock`. Refuse path-fork updates until this CLI can refresh the path tree safely (RFC 0114).

## 1.12.1 (2026-09-08)

- Refresh a locked git catalog during `pray install` when a newly declared package is missing from the pinned revision, and name that revision with `pray update` if it is still missing.

## 1.12.0 (2026-09-07)

- Speed up planning for large package trees and reuse the resolved lock during installation.
- Report duplicate lockfile fields as parsing errors with lockfile context.
- Restore compose files, provisioned destinations, Prayfile, and lock after failed writes, and recover interrupted writes on the next install, plan, or verification on Unix.
- Preserve later local edits when recovery encounters changed files, and prevent cooperating Pray commands from writing the same project together.
- Limit destination reads to 32 MiB, saved transaction payload to 64 MiB across 10,000 writes, and grouped conflict details to 100 entries.
- Report conflicting file and tree destinations together before changing compose output, with steps that preserve local edits.
- Reject unsupported update options (`--latest`, `--major`, `--dry-run`, and `--json`) instead of silently ignoring them.

## 1.11.0 (2026-09-04)

- Read the whole eight byte tar checksum field so `.praypkg` archives whose checksum is written as seven octal digits unpack instead of failing integrity.
- Share the source-keyed registry cache path with the Rust and TypeScript CLIs.
- Add `pray clean --unused` for lockfile-driven registry cache cleanup.
- Reject unsafe registry package and version path segments.

## 1.10.0 (2026-09-02)

- Refuse to overwrite exclusive `file:` and `tree:` destinations that already exist with other bytes.
- Fail when a provisioned or compose destination is a symbolic link.
- Record provisioned leaves in `Prayfile.lock` and delete a dropped leaf only when on-disk bytes still match the locked hash.
- Keep the previous lock when a provisioned destination write fails, so retry still has its ownership record.
- Reject destination paths that start with `~`.
- Print every provisioned path in `pray plan`.
- BREAKING: Drop unused `render` fields `section_markers` and `line_endings`; reject them at parse.
- Inline a UTF-8 `file` export into `compose` as a marked span. Exclusive `file:` stays unmarked.
- Write the Agent context banner on `AGENTS.md` by default. Other compose destinations opt in with `header: true`.
- Fail compose of JSON, binary, or an unknown file type and name `file:` as the unmarked path.
- Warn when Prayfile uses deprecated `skills`, export type `skill`, or `spec.skills`; prefer `tree` / `folder`. These forms will be removed in version 2.

## 1.9.2 (2026-09-01)

- Fix `.praypkg` unpack for git and registry installs when the Ruby process forces UTF-8 internal encoding.
- Treat empty or corrupt `.pray/cache/registry` directories as not ready so the next install unpacks again.
- Reject archive members that escape the package root or exceed size limits; unpack through staging into cache.
- Resolve packages from a matching source namespace or sole source without an explicit `source:`.
- Move login sessions to the user Pray home with owner-only permissions and migrate legacy repository sessions.
- Reject manifest paths outside the project; require registry hashes and recheck cached package trees.
- Bound server requests, headers, connections, and timeouts; expose a readiness endpoint.
- Cap registry downloads at 64 MiB; unpack `.praypkg` tar members without system tar; reject absolute artifact URLs.

## 1.9.1 (2026-08-29)

- Rewrite every matching `pray` line when a package constraint is updated, keeping indent and extra keywords.

## 1.7.0 (2026-07-29)

- Reshape CLI help around a `Usage` synopsis and `Options` block; cover every listed command; point unknown-command errors at `pray --help`.

## 1.6.0 (2026-07-29)

- Run tests with polyrun parallel RSpec, coverage gate, Makefile lint/test, and RBS validate.
- Implement HTTP `login` (passkey and ssh-agent), `confess`, and `sync`.
- Implement full `trust` CLI against `trust.toml` (list/show/add-key/remove-key/set-*/import-*/check).
- Serve federation discovery, sync index/package, and confession submit over HTTP.

## 1.5.2 (2026-07-29)

- Put the Prayfile positioning line into the gem summary for RubyGems search.

## 1.5.1 (2026-07-29)

- Add `rake build` / `rake release` for gem packaging and RubyGems push.
- Rework gem summary, description, and README opener to match Prayfile positioning.

## 1.5.0 (2026-07-27)

- Add `((pray:symbol))` templating with project-wide `pray do` / `template do` symbol maps.
- Substitute symbols in rendered fragments, local embeds, and UTF-8 provisioned files.
- Accept Gemfile-like Ruby surface sugar: `{…}` blocks, top-level `;`, and optional call parentheses.
- Accept `pray` / `use` / `include` / `package` as package declaration aliases of `agent`.
- Parse and apply `compose`, `tree`, and `file:` destinations with role-based export selection and scoped render/provision.
- Exercise the shared `testdata/shared` Prayfile corpus alongside Rust and TypeScript.
- Rewrite Prayfile with `pray format` (`fmt`) to the recommended compose/tree/file destination DSL.

## 1.1.0 (2026-07-14)

- Add environment-aware rendering with `group` blocks and `--env` or `PRAY_ENV`.
- Add global `--path` and `--file-path` flags with `PRAY_PATH`, `PRAY_FILE_PATH`, and project `.env` support.
- Record the selected environment in `Prayfile.lock`.
- Improve CLI help with grouped commands, per-command help, and suggestions for unknown commands.
- Add `--no-input` to skip interactive prompts.
- Honor `PRAY_NO_COLOR` and `NO_COLOR` for plain terminal output.
- Refresh git distribution caches on install when a locked revision is missing locally.

## 1.0.0 (2026-07-13)

- Initial RubyGems release of `pray-cli`.
- Resolve local path packages and git distribution sources.
- Publish to local distribution roots and serve over HTTP.
- Install, update, render, verify, and drift workflows with `Prayfile.lock`.
- Git distribution integration tests for install, locked revision, and update.
