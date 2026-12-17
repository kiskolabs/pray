# serde_json advisories on the Rust lockfile

## Participants

- Andrei Makarov

## Dependency

`serde_json` 1.0.154 on main at `ad247eb`. Dependabot PR #79 pins 1.0.157. The focused update selects 1.0.157 in `Cargo.lock` and sets that minimum in the four workspace manifests that depend on it.

## Symptom

The advisory check rejected the Rust graph at 1.0.154. Two findings involve raw JSON values. The third involves direct deserialization into maps keyed by booleans.

## Evidence

The earlier CI review recorded the same three alerts for PRs #73 and #78. This pass ran `cargo deny --offline --locked --manifest-path <snapshot>/Cargo.toml --config <audit-config> check advisories` against isolated copies with the same advisory database. The old lock failed with RUSTSEC-2026-0649, RUSTSEC-2026-0650, and RUSTSEC-2026-0659. The focused update passed. The dependency list in the lock is identical apart from the `serde_json` version and checksum.

The CLI and transport use JSON for registry and HTTP payloads. Version 1.0.155 adjusts precision on the optional `arbitrary_precision` path and buffers small writes when displaying a JSON value. Version 1.0.156 fixes the error path for deserializing a boolean key. Version 1.0.157 fixes raw-value validation and nesting. The CLI's resolved graph with all CLI features enables neither `raw_value` nor `arbitrary_precision`. The workspace search found no direct use of `RawValue` or maps with boolean keys. The scanner failures describe the resolved versions. The audit did not establish runtime exposure in every transitive or downstream graph.

The arm64 macOS comparison built the released CLI with `cargo build --offline --locked --release -p pray-cli` in both snapshots. `pray search review-guide --root catalog` read a 2,400,070-byte local index with 100,001 package names and returned identical output. Two warmup processes per version preceded five measured processes per version in alternating order. CPU, peak process RSS, and wall time came from the child process and a monotonic timer. Release binaries were 9,111,440 bytes in both builds. `wc -c` measured the cached crate at 158,079 and 160,492 bytes. `du -sk` measured unpacked source at 988 and 1,000 KiB.

Raw search samples, each in CPU milliseconds, peak RSS bytes, and wall milliseconds.

```text
1.0.154  15.715 16728064 17.855
         14.244 16728064 16.333
         14.010 16728064 15.962
         13.667 16760832 15.274
         13.282 16711680 14.999
1.0.157  15.242 16744448 17.277
         14.894 16760832 17.124
         14.604 16744448 16.539
         13.757 16711680 15.571
         13.797 16728064 15.520
```

Median CPU was 14.010 and 14.604 ms. Median peak RSS was 16,728,064 and 16,744,448 bytes. Median wall time was 15.962 and 16.539 ms. These measurements overlap and establish no directional latency or utilization change.

`cargo test --offline --locked --workspace -- --test-threads=1` passed 655 tests with 11 ignored. `npm test --prefix npmjs/pray-core` passed 280 tests. The final `cargo deny` run passed advisories, bans, licenses, and sources. `cargo clippy --offline --locked --workspace --all-targets -- -D warnings`, `cargo fmt --all --check`, `npm run lint --prefix npmjs/pray-core`, `make loc-check`, `make size-check`, and `git diff --check` passed.

## Suggested fix

The worktree applies the advisory fixes through the focused 1.0.157 update. The archive-byte changes from PR #79 remain in that PR's dependency review.

## Source

- [RUSTSEC-2026-0649](https://rustsec.org/advisories/RUSTSEC-2026-0649)
- [RUSTSEC-2026-0650](https://rustsec.org/advisories/RUSTSEC-2026-0650)
- [RUSTSEC-2026-0659](https://rustsec.org/advisories/RUSTSEC-2026-0659)
- [serde_json 1.0.155 release](https://github.com/serde-rs/json/releases/tag/v1.0.155)
- [serde_json 1.0.157 release](https://github.com/serde-rs/json/releases/tag/v1.0.157)
- [Dependency and CI review](../issues/20261216112036_dependabot-rust-audit.md)
