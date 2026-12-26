# Pray 2.0.0 timing and registry checks

## Participants

Andrei Makarov

## Decisions

Andrei approved a separate control-based recalibration of elapsed and CPU time after optimization if old limits still fail. Keep 50 measured iterations, five warmups, all existing RSS and resolution limits and the original results. Use the historical control `b60ac53` and the unoptimized candidate as a second cap. Use the lower of their two maximum observations times 1.15 rounded up, retaining tighter passing limits. No change to unbudgeted loads.

## Effects

Started 2026-12-26 06:44 UTC on macOS arm64, `main` at `0423091` with the [local candidate](../reviews/20261225114533_pray-2-local-release-candidate.md). Self-test passed. The first five-sample ladder missed eleven totals. At ten packages resolution dominated the direct probes. Ruby profiling pointed to file checks, allocation and parser scans. Node spent time opening files, listing directories, checking paths and parsing arguments. Preserve all path and signature checks. Focus first on repeated parsing and allocation, then test safe ways to remove redundant work. Use elapsed time at ten packages as the primary series unless stated otherwise.

### Measure the same work

`ruby scripts/pressure-bench.rb --self-test` separated parse, resolution, render and lock p95 at 9.5, 100584.04, 20 and 4714.04 µs. A direct run of each compatibility harness at ten packages with `PRAY_BENCH_ITERATIONS=50 PRAY_BENCH_WARMUP=5 PRAY_BENCH_PACKAGES=10` measured these stage p95 values separately from aggregate wall and CPU totals. All produced 489 bytes from 2,573 bytes with the same digest.

| Client | Parse µs | Resolve µs | Render µs | Lock µs | Wall ms | CPU ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Rust | 16.75 | 690.17 | 11.08 | 30.88 | 34.60 | 34.40 |
| Ruby | 575.29 | 1864.50 | 74.92 | 141.33 | 113.10 | 113.01 |
| Node | 268.04 | 1311.38 | 73.08 | 153.71 | 75.91 | 122.94 |

A three-second macOS sample of the Rust resolution probe put `openat`, `open` and `lstat` at the top. StackProf and Node CPU profiles also showed file system work. No cache across resolutions, omitted path checks, changed fixture, reduced iteration count or alternate filesystem was used to clear the budget. The compatibility probes use temporary local fixtures with no registry traffic or persistent cache growth. Peak RSS covers each process lifetime. CPU time is the resource proxy. Energy and per-stage RSS were not measured.

### Optimization trials

Run each client’s compatibility command from [the pressure driver](../../scripts/pressure-bench.rb) with the settings above. Alternate before and after in fresh processes, five per side at ten packages, nine for Rust. For every sample check the package count, iterations, warmups, byte counts and rendered digest. The following table gives before / after medians. A Ruby unchanged-source comparison differed by 5.11 ms. Small changes in a single measurement do not establish an improvement.

| Trial | Wall ms | CPU ms | Peak RSS bytes | Parse µs | Resolve µs | Render µs | Lock µs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 124.22 / 118.89 | 124.03 / 118.06 | 34783232 / 34455552 | 652.29 / 709.29 | 2255.29 / 2249.38 | 158.21 / 150.62 | 121.21 / 140.38 |
| 2 | 127.1 / 119.27 | 126.92 / 119.14 | 34652160 / 34521088 | 660.67 / 738.42 | 2398.25 / 2155.75 | 147.46 / 96.54 | 117.0 / 137.62 |
| 3 | 114.82 / 116.75 | 114.73 / 116.68 | 34455552 / 34766848 | 780.33 / 699.5 | 2026.0 / 2238.67 | 89.67 / 86.12 | 108.04 / 143.29 |
| 4 | 130.6 / 131.59 | 129.5 / 131.11 | 34390016 / 34340864 | 802.79 / 949.21 | 2398.25 / 2482.17 | 95.54 / 102.0 | 160.04 / 126.88 |
| 5 | 115.32 / 108.06 | 115.3 / 108.02 | 34308096 / 34881536 | 642.96 / 220.5 | 1933.54 / 1936.0 | 97.79 / 86.21 | 131.58 / 121.75 |
| 6 | 82.86 / 80.29 | 132.72 / 123.19 | 85098496 / 85000192 | 236.63 / 188.08 | 1542.38 / 1615.58 | 42.25 / 40.75 | 158.54 / 146.54 |
| 7 | 80.2 / 79.95 | 122.46 / 121.52 | 84983808 / 85032960 | 197.92 / 157.75 | 1543.13 / 1534.54 | 39.38 / 39.83 | 150.75 / 153.54 |
| 8 | 82.39 / 82.98 | 125.95 / 123.11 | 84983808 / 84901888 | 193.58 / 178.08 | 1595.67 / 1655.58 | 42.29 / 46.92 | 153.5 / 145.5 |
| 9 | 79.16 / 78.65 | 119.91 / 120.1 | 84656128 / 86048768 | 204.0 / 143.96 | 1501.96 / 1553.17 | 37.33 / 46.96 | 151.46 / 153.33 |
| 10 | 77.0 / 76.53 | 119.12 / 118.13 | 86048768 / 85835776 | 148.21 / 149.38 | 1494.58 / 1477.33 | 49.42 / 43.5 | 163.08 / 114.33 |
| 11 | 39.53 / 38.79 | 39.26 / 38.73 | 4702208 / 4718592 | 16.46 / 16.38 | 852.29 / 873.83 | 14.21 / 12.21 | 37.21 / 24.71 |

1. Ruby quoted range skipping. Discarded because character indexing can rescan multibyte input.
2. Ruby code point traversal. Kept character offsets without building per-character strings.
3. Ruby symbol regex. Discarded after higher elapsed time.
4. Ruby whitespace search. Discarded after higher elapsed time.
5. Ruby reuse of parsed arguments in ordinary and file declarations. Kept with trial 2.
6. TypeScript reuse of parsed arguments, including file block validation. Kept.
7. TypeScript delimiter presence test. No clear aggregate benefit. Discarded.
8. TypeScript string slicing for plain quotes. Discarded after higher elapsed time.
9. TypeScript skip brace and semicolon expansion when neither occurs. Kept with trial 6 based on the combined measurement and reduced parser p95.
10. TypeScript skip redundant lexical normalization on resolved POSIX paths without backslashes. Kept with 6 and 9. The lock stage p95 fell from 163.08 to 114.33 µs.
11. Rust reuse of the normalized package path when recording the same artifact location. The primary metric here was lock p95. It fell from 37.21 to 24.71 µs. Keep independent absolute artifact paths distinct.

In a nine-pair combined comparison Ruby wall time went from 124.56 to 112.31 ms and Node from 81.83 to 75.67 ms. CPU time went from 124.43 to 112.22 ms and 131.06 to 115.66 ms respectively. RSS rose from 34,897,920 to 35,012,608 and from 85,049,344 to 85,901,312 bytes, both within budget. A Rust build overlapped part of the Node comparison. These figures are observations, with no speed guarantee. After that comparison the Ruby keyword dispatch was consolidated to satisfy RuboCop and the separator lookup uses `ord`. Final gates cover the integrated versions.

### Timing calibration

Verified 925 tracked control paths from `b60ac53` against their Git blobs in `Cargo.toml Cargo.lock crates rubygems npmjs testdata/shared`. Used the identical pressure driver and library for both revisions. The command was `PRAY_PRESSURE_SAMPLES=5 ruby scripts/pressure-bench.rb --json` in the control and `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` in the candidate. Both used the legacy fixture, five warmups, 50 measured iterations and loads 1, 10 and 100. Input and output byte counts and output digests agreed. The control failed 15 historical limits on replay and the unoptimized candidate failed 11. During the optimization pass a full run failed 13, including both Rust resolution p95 limits. The two revisions do not establish a passing historical 50-iteration baseline.

Only total times over budget both before and during the optimization pass qualified. For each, the new limit is `ceil(1.15 × min(max(control), max(before)))`. The faster pre-optimization reference caps allowances, including the large historical Ruby and Node times. No measurement of the final candidate contributes to the limit. The table gives elapsed / CPU milliseconds.

| Client | Packages | Old limits | Control max | Before max | New limits |
| --- | ---: | ---: | ---: | ---: | ---: |
| Rust | 1 | 3 / 3 | 4.89 / 4.89 | 7.31 / 7.30 | 6 / 6 |
| Rust | 10 | 13 / 13 | 37.98 / 37.95 | 43.36 / 42.58 | 44 / 44 |
| Ruby | 1 | 16 / 16 | 33.79 / 33.54 | 23.16 / 23.09 | 27 / 27 |
| Ruby | 10 | 84 / 84 | 231.08 / 230.55 | 118.27 / 118.03 | 137 / 136 |
| Node | 1 | 17 / 30 | 26.36 / 43.34 | 19.69 / 30.30 | 23 / 30 |
| Node | 10 | 42 / 71 | 103.83 / 165.49 | 82.45 / 134.27 | 95 / 155 |

The former gate accepted a three-sample, 15-iteration Ruby run for loads 1 and 10. The regression self-test initially failed because a partial proposal dropped the workload. Now a mismatched fixture, warmup or iteration count fails before measuring against the [new limits](../../scripts/pressure-ceilings.json). An explicit 15-iteration run returned 1 and named the required 50. Observation-only mode remains available.

### Rust registry

The public sparse index last listed 1.33.0 for [pray-core](https://index.crates.io/pr/ay/pray-core), [pray-transport](https://index.crates.io/pr/ay/pray-transport) and [pray-cli](https://index.crates.io/pr/ay/pray-cli) at the check. No 2.0.0 entry was present. A local rehearsal therefore cannot establish public availability or future propagation.

`ruby usr/scripts/verification/crates.rb OUTPUT` staged 305 external packages from the offline sparse cache. The [check](../../usr/scripts/verification/crates.rb) uses Cargo 1.99.1's temporary index, a clean Cargo home for resolution and an isolated local replacement for crates.io. It builds each archive with its own packaged lock and unchanged manifest. There are no workspace path overrides. Before adding each prerequisite the next package failed with the expected missing name. Two complete staging runs produced identical archives.

| Package | Direct Pray requirements | Staged result |
| --- | --- | --- |
| `pray-core` | None | Built 2.0.0 |
| `pray-transport` | `pray-core ^2.0.0` | Refused without core, then built with 2.0.0 |
| `pray-cli` | `pray-core ^2.0.0`, `pray-transport ^2.0.0` | Refused without transport, then built with both at 2.0.0 |

`cargo install --offline --locked --debug` from that registry produced `pray 2.0.0`. This avoids [Cargo's temporary registry verification defect](../dependencies/20261220212732_cargo-offline-workspace-verification.md) during packaging and independently verifies the resulting locks. Rerun after changing the Cargo pin, cache format, dependency order or release inputs.

### Final verification

Two successive `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` runs passed after the other suites finished. Each used 45 fresh processes. Replaying the same samples against the former limits gave 11 failures (six elapsed, five CPU) and 10 (five elapsed, five CPU). The unchanged phase and peak memory limits passed both times. The calibration accounts for the change in gate status. The paired trials above measure the effect of code changes separately.

Both runs used the same 1,522 inputs under the [candidate selection](../reviews/20261225114533_pray-2-local-release-candidate.md#source-identity). The local record `target/pray-2.0.0-performance.json` includes the samples and both evaluations. Each cell below gives the median for run one / run two. Phase columns summarize per-process p95. The 100-package rows are observations only.

| Client | Packages | Wall ms | CPU ms | Peak RSS bytes | Parse µs | Resolve µs | Render µs | Lock µs |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| rust | 1 | 4.94 / 4.72 | 4.94 / 4.72 | 4243456 / 4227072 | 4.46 / 4.12 | 88.5 / 83.42 | 1.62 / 1.54 | 4.79 / 4.75 |
| rust | 10 | 38.25 / 35.61 | 38.11 / 35.52 | 4685824 / 4734976 | 15.71 / 15.04 | 781.08 / 636.33 | 13.54 / 11.88 | 28.58 / 27.62 |
| rust | 100 | 378.75 / 341.49 | 378.24 / 341.34 | 7634944 / 7323648 | 124.46 / 125.29 | 8446.92 / 6321.67 | 127.58 / 120.62 | 250.21 / 238.33 |
| ruby | 1 | 20.93 / 19.5 | 20.9 / 19.5 | 33849344 / 33718272 | 34.54 / 33.5 | 636.54 / 341.62 | 8.33 / 10.5 | 17.29 / 16.08 |
| ruby | 10 | 116.09 / 110.36 | 115.98 / 109.9 | 34979840 / 34963456 | 705.38 / 213.38 | 2138.92 / 2176.71 | 110.88 / 78.62 | 143.08 / 138.0 |
| ruby | 100 | 1134.11 / 1081.49 | 1130.72 / 1079.79 | 38764544 / 38764544 | 1676.33 / 1533.42 | 21061.88 / 19894.58 | 598.21 / 619.33 | 1025.54 / 1038.33 |
| npm | 1 | 17.66 / 16.71 | 25.19 / 24.23 | 71499776 / 71417856 | 85.46 / 82.13 | 371.29 / 342.79 | 21.96 / 22.04 | 28.71 / 27.79 |
| npm | 10 | 82.98 / 75.34 | 124.81 / 113.89 | 85803008 / 86294528 | 147.96 / 127.83 | 1628.63 / 1436.96 | 40.42 / 42.54 | 104.04 / 97.42 |
| npm | 100 | 605.96 / 551.43 | 845.77 / 786.61 | 111083520 / 110051328 | 581.96 / 491.5 | 12627.63 / 9957.83 | 262.0 / 239.04 | 763.38 / 776.21 |

Checks on the candidate passed locally.

- `CI=1 make test-rs` completed after an earlier `make test-rs` was interrupted during network waits for upgrade checks. The dedicated notice test overrides CI mode. `cargo fmt --all -- --check` and `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings` passed.
- `make test-rb`, `make -C rubygems/pray-cli mutate` (9/9) and `bundle exec rspec spec/pray/{literal,parser}_spec.rb` in the gem (47 examples) passed. Disposable comparisons matched for 96,000 separator cases and 24,576 Node path combinations.
- `make test-ts` and `npm --prefix npmjs/pray-core run lint` passed. In `npmjs`, `npm -w pray-core run test:bun`, `npm -w pray-cli run test:bun` and the corresponding `test:deno` commands passed.
- `make -j2 -k formal-check model-check` passed with six expected negative controls. `make test-release` passed 30 checks. `make loc-check rfc-ids` and all five `make size-check` limits passed.
- `cargo build --release --locked -p pray-cli` and `ruby usr/scripts/verification/installed.rb OUTPUT` passed. The latter needed a second run with access to the npm cache. The installed CLIs agreed on version and analysis. The unsigned macOS ARM64 bundle passed `shasum -a 256 -c SHA256SUMS` for all ten entries. Local distribution checks covered `search`, `install --strict`, `install --offline --frozen`, `license` and `verify --strict`. The installed skill matched the source byte for byte.

## Next

Keep the 50-iteration workload fixed. Repeat the checks on any changed release inputs. During an authorized release, confirm each prerequisite is visible in the public index before publishing its dependent. The remaining [release checks](20261225110320_pray-2-release-work-plan.md#next) still apply.

## Source

[Release plan](20261225110320_pray-2-release-work-plan.md) · [Historical meter](20261106152100_pressure-optimize-iterations.md) · [Cargo source replacement](https://doc.rust-lang.org/cargo/reference/source-replacement.html)
