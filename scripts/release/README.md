# Release scripts

Manual release helpers for language registries and pray distribution points.

Helper contracts live under `spec/` and run with RSpec from this directory:

```sh
bundle install
make test
```

Publishing is intentional and operator-driven. Scripts default to dry-run / build-only unless `--publish` is passed.

## Surfaces

| Script | Target | Default | Publish flag |
|--------|--------|---------|--------------|
| `crates.sh` | crates.io (`pray-core`, `pray-transport`, `pray-cli`) | `--dry-run` | `--publish` |
| `npm.sh` | npmjs (`pray-core` then `pray-cli`) | pack dry-run | `--publish` |
| `jsr.sh` | jsr.io (`@kiskolabs/pray-core`, then `@kiskolabs/pray-cli`) | publish dry-run | `--publish` |
| `rubygems.sh` | RubyGems (`pray-cli`) | build gem | `--publish` |
| `distribution.sh` | pray distribution point | requires `--root` / `--server` | omit `--dry-run` |
| `all.sh` | registries, then git tag, then GitHub Release | dry-run | `--publish` plus DP args; `--from` / `--only`; `--skip-*` |
| `tag.sh` | annotated git tag `vX.Y.Z` at HEAD | print plan | `--publish` (create if needed and push) |
| `github.sh` | GitHub Release for `vX.Y.Z` | print title and one CHANGELOG section | `--publish` (create or edit); `--all` rewrites existing releases |
| `aur_bump.sh` | `packaging/aur/pray-cli/PKGBUILD` | rewrite version and sha256 | n/a (no upload) |

Before release, run `ruby usr/scripts/verification/crates.rb` from the repository root with the pinned Cargo and a populated crates.io sparse cache. Optionally pass a new directory to retain the three checked archives. This offline rehearsal packages the working tree and validates each packaged lock in dependency order against an isolated local registry. It checks refusal when the preceding package is missing and installs the CLI from that registry. Cargo's initial `--no-verify` avoids the [temporary registry defect](../../docs/dependencies/20261220212732_cargo-offline-workspace-verification.md). Separate locked builds verify the staged packages. The rehearsal cannot confirm crates.io availability, permissions or index propagation.

The CLI executable remains `pray`. The crates.io package name is `pray-cli` because `pray` is already taken by an unrelated crate.

First crates.io publish must go in order: `pray-core`, then `pray-transport`, then `pray-cli`. Until `pray-core` exists on crates.io, `cargo publish --dry-run` for the later crates falls back to `cargo check`. A later `--publish` skips a crate whose version is already on crates.io. The same skip applies to npm (`pray-core`, then `pray-cli`), jsr.io (`@kiskolabs/pray-core`, then `@kiskolabs/pray-cli`), and RubyGems (`pray-cli`) when that version is already published.

## Prerequisites

- Version alignment across `Cargo.toml`, `npmjs/pray-core/package.json`, `npmjs/pray-cli/package.json`, `npmjs/pray-core/jsr.json`, `npmjs/pray-cli/jsr.json`, `npmjs/pray-core/src/lockfile/types.ts`, and `rubygems/pray-cli/lib/pray/version.rb` for `all.sh`. The next coordinated version is the max of crates, npm, and gem. A one-surface max (patch or minor) is skipped by the other registries. Each language script may publish when that surface is uniquely ahead. Both JSR versions must match npm `pray-core`.
- `cargo login` / `CARGO_REGISTRY_TOKEN` for crates.io
- `npm login` for npmjs
- jsr.io: create `@kiskolabs` / `pray-core` and `@kiskolabs` / `pray-cli` once; local publish uses browser auth; CI may set `JSR_TOKEN`. Provenance requires GitHub Actions OIDC via `.github/workflows/publish-jsr.yml` after each package is linked to this repository in JSR settings. Set package description and runtime compatibility (Node.js, Deno) on each jsr.io Settings tab for search score.
- `gem push` credentials (MFA) for RubyGems
- Install `libdeflate-gzip` for the release gem and `make size-check` (`libdeflate-tools` on Ubuntu or `libdeflate` on Homebrew). Both use the same RubyGems builder. A standalone `gem build` uses RubyGems' default compression and can produce a larger file.
- RubyGems release dependencies are installed under `rubygems/pray-cli/tmp/release-gems/` in a cache keyed by the complete Ruby build and platform. The release helper ignores user-installed gems so native extensions from another Ruby patch release cannot enter the build.
- A locked Cargo build of `target/release/pray` for distribution publishing. The helper builds it, checks the workspace version and refuses a different `PRAY` override.
- `gh` authenticated for `kiskolabs/pray` when creating or editing GitHub Releases
- Optional: `PRAY_RELEASE_YES=1` to skip confirmation prompts
- Optional: `PRAY_SIGNING_KEY` or `--signing-key` for ed25519 package signatures

## Examples

Dry-run all language registries:

```sh
scripts/release/all.sh
```

Publish crates only:

```sh
scripts/release/crates.sh --publish
```

Publish npm, JSR, and RubyGems:

```sh
scripts/release/npm.sh --publish
scripts/release/jsr.sh --publish
scripts/release/rubygems.sh --publish
```

After the GitHub tag exists, refresh the AUR recipe checksum (does not upload to AUR):

```sh
scripts/release/aur_bump.sh
# or
make bump-aur
```

Run `make release-dry-run` with the same local root as `make release-all`. The orchestrator checks the selected distribution before any registry push. It runs strict publish validation for every destination, packages the local source and installs a disposable catalog in a temporary project. A dry run cannot establish server authorization or availability. Reconcile accepted versions before resuming a partial release.

The 2.0 candidate uses `kiskolabs/prayer-publisher` 0.1.1. Update consumers to that name and review a fresh lock. The old bare 0.1.0 entry is absent from discovery. Its original metadata, artifact and torrent remain at their historical paths. Confirm control of the namespace at the destination before publishing.

Publish local prayers under `prayers/` to a distribution root:

```sh
scripts/release/distribution.sh --root ./prayers
```

Publish to a remote distribution point:

```sh
scripts/release/distribution.sh --server https://pray-offline.a403e82c/registry --signing-key ~/.config/pray/ed25519.seed
```

Full release including distribution point:

```sh
scripts/release/all.sh --publish --root ./prayers --server https://pray-offline.a403e82c/registry
```

`make release-all` runs the same publish path, then `make clean` (`cargo clean`) so workspace `target/` does not accumulate. The script alone does not clean.

If a full publish stops after Ctrl+C or a failure, resume from that surface:

```sh
make release-all FROM=npm
make release-all FROM=tag
make release-all ONLY=github
# or
./scripts/release/all.sh --publish --from jsr --root ./prayers
```

Steps in order: `crates`, `npm`, `jsr`, `rubygems`, `distribution`, `tag`, `github`.
`--from` runs that step and everything after; `--only` runs one step. A plain
`make release-all` also works: completed crates.io, npm, jsr.io, and RubyGems
versions are skipped automatically. On interrupt or failure, `all.sh` prints a
`FROM=` resume hint for the step that was running.

npm publish with account 2FA: set `NPM_OTP` to an authenticator code for that run (`NPM_OTP=123456 make release-npm`). The script does not pipe `npm publish` (that broke 2FA with EOTP). CI should use a granular token that can publish without OTP.

`gem push` uses the same rule: the script does not pipe it, so the RubyGems OTP or WebAuthn prompt stays on the terminal. Optional one-time code: `GEM_HOST_OTP_CODE`. After a failed push, a version already on RubyGems is skipped.

Create and push the annotated git tag, then create or edit the GitHub Release.
`all.sh --publish` runs both after language registries unless skipped:

```sh
scripts/release/tag.sh --publish
scripts/release/github.sh --publish
# or
make release-tag
make release-github
```

Refuse confirmation on either step exits non-zero so a registry-only cut cannot look finished. Default tag remote is `origin` (`PRAY_RELEASE_GIT_REMOTE` / `--remote`). Tag push prefers `github.com` push URLs and treats other mirrors as best-effort so a secondary GitLab SSH failure does not stop `github.sh`.

Platform CLI archives (always unsigned in CI) are built by `.github/workflows/build-cli-release.yml` after the tag exists. The attach job creates the GitHub Release from CHANGELOG when missing, or uploads assets onto the existing release. `github.sh` / `make release-github` only writes notes and does not remove assets. Operator codesign, notarize, Trusted Signing, and cosign stay local against those archives; see `docs/releasing.md` and `packaging/README.md`.

Rewrite notes on every GitHub Release that already exists:

```sh
scripts/release/github.sh --publish --all
```

## Makefile targets

From the repository root:

```sh
make release-dry-run
make release-crates
make release-npm
make release-jsr
make release-rubygems
make release-distribution ROOT=./prayers
make release-tag
make release-github
make release-github-sync
make bump-aur
```

`tag.sh` reads `CHANGELOG.md` for the annotated-tag message body. `github.sh` reads the same file for Release notes. Title is `vX.Y.Z` so the GitHub name is never empty. Notes stop at the next `##` version heading. `--all` edits releases that already exist; it does not create tags or notify for missing versions.
