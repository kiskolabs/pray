# Cargo, npm, and Ruby dependency audit and upgrade

## Participants

- Andrei Makarov

## Decisions

Audit the resolved graphs on main `769f746`, including Dependabot PR #82 and PR #83. Land one patch with the safe upgrades. Keep GitHub Actions pins out of this patch. Previous reviews kept those pins in their own change.

Upgrade:

- `zstd` 0.14.3 to 0.14.6. Hot path. Bundled zstd 1.5.7 is in CVE-2026-124851. See `docs/dependencies/20261223135239_zstd-cve-2026-124851.md`.
- `sha2` 0.11.1 to 0.11.3. Hot path. `crates/pray-core/src/hashing.rs` uses `Sha256`.
- `getrandom` 0.4.3 to 0.4.4. Hot path. Auth, trust, and owner tokens call `getrandom::fill`.
- `tar` 0.4.46 to 0.4.47. Hot path. Package archives use `tar::Archive`.
- `zip` 9.9.0 to 9.10.1. Hot path parent `pray-core`. PR #82 listed 9.10.0.
- `rusqlite` 0.41.1 to 0.44.0. Optional auth store. Call sites use prepared statements and `rusqlite::params!`.
- `jsonschema` 0.60.2 to 0.67.0. Dev schema tests call `Validator::new` and `iter_errors`. PR #82 listed 0.66.1.
- `tokio` 1.54.1 to 1.55.0. Hot path. CLI publish and sync build a current-thread runtime. PR #82 listed 1.54.2.
- npm `typescript` 7.0.2 to 7.1.2. Dev compiler. CI Node 22.
- npm `@biomejs/biome` 2.6.5 to 2.6.11. Dev lint. Latest 2.6.12 published 2026-12-22T20:10:54Z. Deno 2 default minimum dependency age refused 2.6.12 during `npm run test:deno`.
- npm `@types/node` 22.20.5 to 22.20.8. Stay on major 22. Dependabot ignores Node type majors.
- Ruby `json` 3.1.0 to 3.3.2. Runtime parse and generate.
- Ruby `polyrun` 3.3.1 to 3.3.2, `rbs` 4.2.0 to 4.4.0, `parser` 3.3.14.0, `regexp_parser` 2.13.4, and rspec patch releases.

Keep:

- `@types/node` major 22.
- `rubocop` 1.91.0 because `standard` 1.57.0 pins `~> 1.91.0`.
- `diff-lcs` 1.6.2 because `rspec-expectations` pins `< 2.0`.
- npm runtime `semver` 7.8.6 and `smol-toml` 1.9.1.
- Ruby runtime `base64` 0.3.0 and `perfect_toml` 0.9.1.
- GitHub Actions checkout, setup-node, and setup-ruby pins. `taiki-e/install-action` `501bf359` lags a later v2 revision.

No remove, replace, or absorb candidate had call-site evidence.

## Effects

Audit depth: full. Commands and results below are from this session on arm64 macOS.

On main:

- `cargo deny check advisories licenses bans sources` passed.
- `bundle exec bundler-audit check --update` in `rubygems/pray-cli` reported no vulnerabilities.
- `npm audit` and `npm audit --omit=dev` reported 0 vulnerabilities.
- `cargo-libyear --sort libyear --top 10` reported 79.27 libyears behind across 309 packages.
- `bundle exec rake libyears` reported 8.3 libyears behind.
- `make libyears-npm` printed a libyear table and exited 1 because drift 98.71 exceeded the tool limit of 2.

Upgrade impact:

- `zstd` 0.14.5 and 0.14.6 notes map to the archive decoder. `cargo test --locked --workspace` passed after the bump.
- `rusqlite` 0.42 through 0.44 release notes: auth store tests `cargo test -p pray-core --test auth_token_security --locked` passed 4 tests.
- `jsonschema` 0.67: `cargo test -p pray-core --test schema_validation --locked` passed 11 tests. Tests stringify errors. Unused upstream breaks include containment helpers and `ValidationErrorKind::RegexEngineFailure`.
- TypeScript 7.1.2: `npm run typecheck` in both npm packages passed.
- Biome 2.6.11 formatted `DestinationEntry` onto one line in `npmjs/pray-core/src/manifest/types.ts`. `biome check .` then reported infos only. `npm run lint` passed in both packages.
- Deno lock `npmjs/deno.lock` moved with the TypeScript and Biome ranges. Frozen Deno tests passed.

After the upgrade:

- `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings`, and `cargo machete` passed.
- `cargo llvm-cov --workspace --summary-only --fail-under-lines 65` reported TOTAL line coverage 78.50%.
- `npm --prefix npmjs/pray-core run test:coverage` passed 322 tests. All-files line coverage 74.70%.
- `npm --prefix npmjs/pray-cli test` passed 109 tests.
- Bun, Deno, and Workers smokes passed. JSR dry-run passed for both npm packages.
- `make test-rb` and `make test-release` passed. Ruby Polyrun line coverage 82.36% (6436 / 7814).
- `make loc-check` reported 238 warnings and 0 failures.
- `make size-check` stayed inside budgets. Rust binary 9240448 bytes. Ruby gem 147456 bytes. npm packed 156669 bytes.
- `cargo-libyear` reported 37.63 libyears behind. Ruby libyears reported 3.6.

Upgrade resource compare used isolated checkouts of main `769f746` and the upgrade tree. Probe: `pray --help` after one warmup, three alternating samples. Host class: local arm64 macOS. Started after installs on 2026-12-23.

Install storage, `du -sk`:

- npm tree (`npmjs/node_modules` plus nested package `node_modules`): 154784 KiB to 211076 KiB. Head nested Biome platform packages under both workspaces.
- Ruby bundle path: 51580 KiB to 52368 KiB.
- `target/release/deps`: 347028 KiB to 348740 KiB.

Shipped bytes, n=1:

- Rust release binary: 9174224 to 9240448.
- Ruby gem: 147456 to 147456.
- npm `pray-core` packed: 156666 to 156669. Unpacked: 476599 to 476600.

Boot RSS bytes, median of three:

- Rust: 2670592 to 2752512.
- Node: 69681152 to 69763072.
- Ruby: 40108032 to 39944192.

Rust boot CPU from `/usr/bin/time -l` rounded to 0.00 user and sys seconds on both revisions. Node user CPU median stayed 0.09 s. Ruby user CPU median stayed 0.11 s. No cheaper, smaller, or faster claim follows from these samples.

`CHANGELOG.md` stays unchanged. These are library and tool upgrades without a public CLI contract change.

## Next

- Review and merge the single upgrade pull request. Close PR #82 and PR #83 after that merge.
- After Biome 2.6.12 is older than the Deno minimum dependency age, decide whether to take 2.6.12.
- Review the lagging `taiki-e/install-action` pin in a GitHub Actions change.
- Remaining Ruby lag: `diff-lcs` 2.x, `rubocop` 1.93.0, `rubocop-performance`, `rubocop-rspec`, `rubocop-ast`, and Ruby 4.0.10.
- Hardening episode if wanted: engineering-audit then pressure-benchmarking on the upgraded graphs.

## Source

- [PR #82](https://github.com/kiskolabs/pray/pull/82)
- [PR #83](https://github.com/kiskolabs/pray/pull/83)
- [CVE-2026-124851 record](../dependencies/20261223135239_zstd-cve-2026-124851.md)
- [Prior Dependabot Rust audit](20261216112036_dependabot-rust-audit.md)
- [Prior TypeScript 7 audit](20261106114500_dependabot-ts7-gha-audit.md)
