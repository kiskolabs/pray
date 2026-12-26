# Releasing pray

Manual release checklist for the reference CLI and library packages.

Publishing is not automated in CI. Operators run the scripts under
`scripts/release/`. A full `make release-all` publishes language registries,
then creates and pushes the annotated `vX.Y.Z` tag at HEAD, then writes the
GitHub Release notes. Skip those post-steps only with
`./scripts/release/all.sh --publish --skip-tag --skip-github` when a surface
must move alone.

## Package names

| Surface | Package name | Executable |
|---------|--------------|------------|
| [crates.io](https://crates.io/crates/pray-cli) | `pray-core`, `pray-transport`, `pray-cli` | `pray` (from `pray-cli`) |
| [npm](https://www.npmjs.com/package/pray-cli) | `pray-core`, `pray-cli` (CLI depends on core) | `pray` (from `pray-cli`) |
| [jsr.io](https://jsr.io/@kiskolabs/pray-core) | `@kiskolabs/pray-core`, `@kiskolabs/pray-cli` | library import; CLI via `@kiskolabs/pray-cli` (global `pray` still from npm) |
| [RubyGems](https://rubygems.org/gems/pray-cli) | `pray-cli` only (Ruby exception: no separate core gem) | `pray` |
| Nix flake | root `flake.nix` | `pray` (`nix run .#pray-cli`) |
| AUR recipe | `packaging/aur/pray-cli` | `pray` (after AUR adoption) |
| pray distribution point | prayers under `prayers/` (see [repository-layouts.md](repository-layouts.md)) | n/a |

The crates.io name `pray` is already taken by an unrelated project, so the Rust CLI publishes as `pray-cli` while keeping the binary name `pray`.

Default packaging for every language except Ruby: publish `pray-core` (library) and `pray-cli` (CLI depending on core). Ruby keeps a single gem with `require "pray"` versus `require "pray-cli"`. Host-language ports (Elixir, Haskell, Python, and others) live in [pray_compat](https://github.com/amkisko/pray_compat), not under this repository. This repo's `make release-all` covers only the reference Rust, TypeScript, and Ruby surfaces above.

## Version sync

Keep these equal before a full language-registry publish (`make release-all`):

- workspace `Cargo.toml` (`[workspace.package].version`)
- `npmjs/pray-core/package.json`
- `npmjs/pray-cli/package.json`
- `npmjs/pray-core/jsr.json`
- `npmjs/pray-cli/jsr.json`
- `npmjs/pray-core/src/lockfile/types.ts` (`PACKAGE_VERSION`)
- `rubygems/pray-cli/lib/pray/version.rb`

The next version crates.io, npm, and RubyGems may share is the max of those numbers. A max held by one surface only cannot be aligned, whether that cut was a patch or a minor. The other surfaces skip that number and jump to the next patch. 1.18.1 is a Ruby-only example; an npm-only 1.19.0 or a crates-only 1.19.0 would likewise be skipped, with the next shared cut at 1.19.1 or later.

`make release-all` still requires all surfaces equal. After a successful full publish it runs `make clean` so `target/` does not keep release and tooling build residue. Calling `scripts/release/all.sh` directly does not clean. `make release-crates`, `make release-npm`, and `make release-rubygems` may publish a one-surface version when that surface is uniquely ahead, print the next coordinated version, and leave the other registries where they are. A shared publish refuses a version that is missing from the root, npm, or Ruby changelog.

Resume a interrupted `make release-all` with `FROM=<step>` or `ONLY=<step>`
(`crates`, `npm`, `jsr`, `rubygems`, `distribution`, `tag`, `github`). Example:
`make release-all FROM=tag`. The script also prints that hint after Ctrl+C or a
failed step. Re-running without `FROM` is safe for language registries because
already-published versions are skipped.

## Commands

Build and check the workspace publisher, rehearse a disposable distribution, then run the language registry checks. The rehearsal leaves the selected destination untouched.

```sh
make release-dry-run
# or
./scripts/release/all.sh --dry-run --root ./prayers
```

Publish crates.io (order is handled by the script). A crate whose version is already on crates.io is skipped so `make release-all` can resume:

```sh
./scripts/release/crates.sh --publish
```

Publish npm (core then CLI), JSR, and RubyGems. Each script skips when that version is already on the registry so `make release-all` can resume:

```sh
./scripts/release/npm.sh --publish
./scripts/release/jsr.sh --publish
./scripts/release/rubygems.sh --publish
```

First JSR publish of `@kiskolabs/pray-core` and `@kiskolabs/pray-cli` needs the `@kiskolabs` scope and both packages created on [jsr.io](https://jsr.io/new). For JSR score and provenance: set each package description and runtime compatibility (Node.js and Deno at minimum) under the package Settings tab; link the GitHub repository; prefer publishing via `.github/workflows/publish-jsr.yml` (OIDC) so the version gets a transparency-log provenance entry. Token publish from `scripts/release/jsr.sh` does not create provenance. Optional OS packaging notes live under [packaging/README.md](../packaging/README.md).

Publish local prayer packages to a distribution point:

```sh
./scripts/release/distribution.sh --root ./prayers
./scripts/release/distribution.sh --server https://pray-offline.a403e82c/pray --signing-key ~/.config/pray/ed25519.seed
```

See `scripts/release/README.md` for flags, credentials, and orchestration details.

## Man page

The committed man page is `docs/man/pray.1`. `cargo install` does not install it automatically.

From a checkout:

```sh
man ./docs/man/pray.1
# or
install -d "$(manpath | cut -d: -f1)/man1"
install -m 644 docs/man/pray.1 "$(manpath | cut -d: -f1)/man1/pray.1"
```

Exit codes for operators: `docs/cli-exit-codes.md` (normative table in RFC 0040).

## After language registry publish

`make release-all` already runs the tag and GitHub Release steps below unless
`--skip-tag` / `--skip-github` were passed to `all.sh`. When publishing a
single language surface, finish with the same post-steps so the cut is not
registry-only.

1. Create and push the annotated tag `vX.Y.Z` at HEAD (or a chosen commit). Run `make release-tag` (or `./scripts/release/tag.sh --publish`). The message is `pray X.Y.Z` plus the CHANGELOG body for that version. An existing tag at the same commit is skipped; a tag at another commit fails. Default remote is `origin` (`PRAY_RELEASE_GIT_REMOTE` or `--remote` overrides). When `origin` lists several push URLs, every `github.com` URL must succeed; other mirrors are best-effort warnings so a broken GitLab SSH push URL cannot block the GitHub Release step. Refuse confirmation exits non-zero so the release stays incomplete on purpose.
2. Create a GitHub Release for `vX.Y.Z` so `pray` upgrade notices can resolve the latest tag. Run `make release-github` (or `./scripts/release/github.sh --publish`). The title is `vX.Y.Z`. Notes are that version's `CHANGELOG.md` heading and bullets only. When the annotated tag already exists, the script uses `gh release create --verify-tag` or `gh release edit` and omits `--target`. `--target` accepts a branch or full commit SHA; a short SHA returns HTTP 422. Creating a version other than the workspace version passes `--latest=false`. Preview notes with `./scripts/release/github.sh --notes-only`. Rewrite every existing GitHub Release from `CHANGELOG.md` with `make release-github-sync`. Refuse confirmation exits non-zero.
3. Build platform CLI archives with `.github/workflows/build-cli-release.yml` (tag push `v*` or Actions `workflow_dispatch`). The workflow always produces unsigned macOS universal, Linux x86_64, and Windows x86_64 archives plus checksums as artifacts. Each archive includes a `SIGNING` sidecar (`status=unsigned`, `sign_path=local`, plus the platform identity from repo vars: `team_id`, `cosign_identity`, or `signer_subject`). Codesign, notarization, Trusted Signing, and cosign run on the operator host against those CI binaries, not in Actions. The attach job and `make release-github` share the same tag and CHANGELOG notes contract: if the GitHub Release already exists, the workflow only uploads (or replaces) archives; if it is missing, the workflow creates the release from that CHANGELOG section then uploads. `make release-github` still creates or edits notes only and leaves existing assets in place. The annotated tag must exist on the remote before either path can create a release. Before tagging, check that the Windows release build passed for the chosen commit, except for the [1.31.0 platform decision](issues/20261220212326_prepare-1-31-0-release.md#decisions). Attachment checks tag identity and each archive digest before upload and requires six nonempty assets afterward. In this checkout Rust requires `PRAY_RELEASE_PUBLIC_KEY` for a selected manifest at `PRAY_RELEASE_ORIGIN`. A pinned key disables automatic fallback. With no key and an unavailable index, GitHub checksum sidecars and Cargo remain separate fallback paths. Follow [RFC 0124](../rfcs/0124-signed-cli-release-origin.md) before enabling the origin. Set `PRAY_UPGRADE_SOURCE=auto|binary|source` to select the chain. Signed objects on `pray.kisko.dev` remain the primary publish goal (see `docs/issues/20261027144200_signed-platform-binaries-on-tag.md`). npm/Ruby `pray upgrade` stay registry installs.
4. Optionally bump Homebrew with `make bump-homebrew` once the tag exists.
5. Optionally refresh the AUR recipe with `make bump-aur` once the tag exists (does not upload to AUR).
6. Confirm install paths:

```sh
pray upgrade
cargo install pray-cli --locked
npm install -g pray-cli
npx jsr add @kiskolabs/pray-core
npx jsr add @kiskolabs/pray-cli
gem install pray-cli
nix run github:kiskolabs/pray
```

## Registry release feeds

Subscribe in a feed reader to watch publishes land:

| Surface | Feed | Notes |
|---------|------|-------|
| crates.io | https://static.crates.io/rss/crates/pray-cli.xml | Per-crate RSS (also site-wide `crates.xml` / `updates.xml` under the same host) |
| RubyGems | https://rubygems.org/gems/pray-cli/versions.atom | Per-gem Atom (linked as RSS on the gem page) |
| npmjs | — | No first-party per-package RSS/Atom; registry only exposes a global recent-updates feed at `https://registry.npmjs.org/-/rss` |

For npm, poll package metadata (`https://registry.npmjs.org/pray-core` and `https://registry.npmjs.org/pray-cli`) or use a third-party feed if you need per-package notifications.
