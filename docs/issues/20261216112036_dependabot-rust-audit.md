# Dependabot Rust dependency and CI review

## Participants

- Andrei Makarov

## Decisions

Review the resolved graph from PR #79 in an isolated checkout. Treat the archive encoding change as a release consideration. Keep CI workflow and npm dependency changes in their own review.

## Effects

- The PR #79 base is `ad247eb5dd75c45cfaea4fb258d67aa40c90d710`, the current local and remote main. The PR head is `8417d4d4cf9cdf017c5f0e8f000b3c96026a9afd`. GitHub reported all three CI jobs green and review required.
- `rusqlite` 0.41.1 to 0.44.0 updates bundled SQLite and changes parameter handling through `ToSql`. The auth store uses prepared statements, bound parameters, and transactions. The virtual table, session, SQLCipher, and time-conversion interfaces listed in the upstream changes have no call sites in the auth store. The head passed `cargo test -p pray-core --test auth_token_security --locked` with four tests.
- `cargo deny --manifest-path <checkout>/Cargo.toml check advisories` failed on the base with RUSTSEC-2026-0649, RUSTSEC-2026-0650, and RUSTSEC-2026-0659. The PR head updated `serde_json` to 1.0.157 and passed the same command.
- Identical `cargo build --manifest-path <checkout>/Cargo.toml --locked --release -p pray-cli` commands passed on arm64 macOS. The stripped binary grew from 9,009,856 to 9,026,992 bytes. `du -sk <target>/release/deps` measured 293,988 to 294,436 KiB. Three alternating cold local compose installs per revision had median CPU 12.52 to 11.73 ms and peak RSS 8,028,160 to 7,995,392 bytes. The sample spread covers the CPU difference.
- `pray package` on `fixtures/resolver/path-package` generated different compressed digests on base and head. The tar digest after `zstd -dc` was identical, `bba4883b1172814858b5fd710864da721c3734f19149d8332cbb11d657919d24`. A head `pray publish --root <distribution>` over the base publication reported one unchanged package and retained both the original archive and metadata digest.
- PRs #73 and #78 failed the advisory check on the same three `serde_json` findings. Their logs also mentioned an unavailable musl toolchain for the advisory action. PR #78 changes newer action revisions than #76. PR #73 changes npm development tooling.

## Next

- Review the compressed archive byte change before accepting PR #79 as a group. The [focused serde_json update](../dependencies/20261216112037_serde-json-rustsec-findings.md) cleared the advisory check in the local worktree.
- Re-run #73 and #78 against a base with the advisory fixes. Keep the toolchain message in scope if it still affects the Rust job.

## Source

- [PR #79](https://github.com/kiskolabs/pray/pull/79)
- [PR #73 Rust log](https://github.com/kiskolabs/pray/actions/runs/49199514133/job/151353482174)
- [PR #78 Rust log](https://github.com/kiskolabs/pray/actions/runs/49199351355/job/151352966166)
- [rusqlite 0.42.0](https://github.com/rusqlite/rusqlite/releases/tag/v0.42.0)
- [rusqlite 0.43.0](https://github.com/rusqlite/rusqlite/releases/tag/v0.43.0)
- [rusqlite 0.44.0](https://github.com/rusqlite/rusqlite/releases/tag/v0.44.0)
