# Package reads during resolution before 1.31.0

## Participants

Andrei Makarov

## Decisions

Use the available Mac, unchanged [limits](../../scripts/pressure-ceilings.json) and full compatibility workload. Keep TLS certificate verification enabled and measure the first network connection separately. The isolated lock and resolution profiles are diagnostics. Publication is a separate decision.

## Effects

### Replacing a directory and restoring it before verification

The [earlier directory check](20261221113235_package-directory-verification.md) detects a replacement left in place. A second rename can restore the original directory before that check. In `cargo test --locked -p pray-core --lib restored_directory_cannot_mix`, discovery and the specification read succeeded in the first directory, the export came from a replacement and the final identity check passed. The assertion expected the original export and failed.

On macOS and Linux the ordinary resolution path now opens a directory once and compares its identity with the original check when available. It enumerates that directory and reads the specification and declared files relative to the same descriptor. macOS uses `O_NOFOLLOW_ANY`. Linux traverses directory components using `O_PATH | O_DIRECTORY | O_NOFOLLOW` and opens the last component without following links. Both still check the opened file and read through EOF. The original final check remains. The other platforms retain path-based reads.

This pins the selected directory for those reads. It cannot freeze the contents of that directory, prevent concurrent edits within it or cover separate upstream planning and later materialization calls. In particular, a declared file can itself be the specification. `cargo test --locked -p pray-core --lib changed_self_listed_spec` showed that the second read could then differ from the text used to parse it. Keep the second validated read and reject a mismatch for the same relative name before calculating the tree hash. This comparison does not identify every filesystem alias.

`cargo test --locked -p pray-core --lib package_reader_tests` passed three tests including both regressions, duplicate discovery, a directory with a specification suffix, missing paths, nested links, absolute paths and parent traversal. `cargo test --locked -p pray-core --test source_symlink` passed six. A local compile and exercise of the component walk with a read-only directory descriptor in place of Linux's path descriptor (`ruby tmp/round7/walk.rb`) passed. The Mac cannot validate Linux-specific flags or Windows junction handling.

### Dependency scope

The standard directory iterator did not implement `AsFd` in the installed Rust 1.99.1 toolchain (`rustc tmp/round7/testfd.rs -o tmp/round7/testfd` returned E0599). `cargo tree --offline --locked -p pray-core -i rustix --edges normal` already showed rustix 1.1.6 through tar and xattr. Use its safe directory and relative-open APIs directly on the two targets. This makes it a direct runtime dependency on the resolution path. Comparing `cargo tree --offline -p pray-core -e normal -f '{p} {f}' --prefix none` before and after showed the same packages, versions and features on the Mac. The lockfile adds only the edge from pray-core. No version transition or new registry artifact was required.

The initial offline audit had no local database. `cargo audit --db tmp/round7/advisory-db` loaded 1,667 advisories, checked 316 locked dependencies and exited successfully. This was an advisory check on the Rust lockfile.

### Local validation

The working tree based on `4cd45dc` changed from `18ea7fbc3abd63bae95921a8fd1bf91dc1f432b23d33bfd664d96b6c56f66425` to `94f5ac1cf65f08407d394ac2e668a54f25d896c77ddb587773e6da2fba6da75d` over the [same input set](20261221113235_package-directory-verification.md). Local scripts under `tmp/` are disposable measurement and installation aids.

- `cargo build --locked --offline --release -p pray-bench --example compat_bench` passed with the existing linker warning for older macOS versions. Build the benchmark separately from the CLI to keep the standard feature selection.
- `make size-check` passed. The CLI grew by 16 bytes to 9,141,152 / 9,500,000. The gem stayed at 147,456 / 147,456. npm core stayed at 155,047 / 163,840 compressed bytes, 471,565 / 700,000 unpacked bytes and 400 / 400 entries.
- `bash tmp/round7/packs.sh`, `bash tmp/round7/install.sh`, `bash tmp/round7/gem-install.sh` and `bash tmp/round7/frozen.sh` passed the [installed package checks](20261221111335_macos-startup-and-recovery.md#final-validation-after-the-pax-reader-change). All three installed analysis results matched. Both Deno and both Bun smoke tests passed. The npm and Deno lockfiles remained byte-identical.
- `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings`, `make loc-check` and `git diff --check` passed. The line check reported 233 warnings and no failures.
- `cargo build --locked -p pray-cli` and `PRAY_NO_VERSION_CHECK=1 target/release/pray drift` succeeded. `target/release/pray analyze --prayspec fixtures/render/inputs/packages/base/base.prayspec --config testdata/shared/analysis/cases.json --format counts` matched both installed reports.
- `ruby usr/scripts/lock-matrix.rb registry-distribution tarball-package git-distribution inputs provisioned compose-fragment recovery preview` passed all 24 cases.
- `PRAY_PRESSURE_SAMPLES=5 ruby usr/scripts/compat-trust-profile.rb target/release/pray` rejected the untrusted issuer in all five loopback runs. Median peak RSS was 16,236,544 bytes, range 16,138,240–16,302,080. This measurement covers the first rejected connection only.

`cargo test --workspace --locked --no-fail-fast` passed 784 top-level tests, excluding nested reports, with 12 ignored. `CARGO_BUILD_JOBS=3 cargo test --locked --release -p pray-core --lib --test git_source_fetch_bytes -- --ignored --test-threads=1` passed two. `cargo test --locked -p pray-bench --no-fail-fast -- --ignored --test-threads=1 --nocapture` passed ten. The verification scaling ratio was 0.53 and two resolutions divided by one measured 2.12. This pass alone cannot explain the earlier verification outlier.

### Directory and file costs

`ruby tmp/round7/try.rb` first reproduced a temporary replacement with the original reader and kept both reads together with a directory descriptor. `ruby tmp/round7/counts.rb` then compiled the production functions with the [local aggregate Unix call counter](20261221113235_package-directory-verification.md). In each of ten alternating batches per case, 55 passes read ten packages with the given number of nested files. The file-count variants exercise the reader directly. They skip parsing, hashing, rendering, locking and network transfer. Calls were stable across batches. Timings are median milliseconds for all 550 visits, including the measurement overhead.

| Nested files per visit | Previous calls per visit | Current calls per visit | Previous ms | Current ms |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 18 | 20 | 33.086 | 30.629 |
| 4 | 36 | 35 | 60.524 | 51.841 |
| 16 | 108 | 95 | 175.676 | 139.804 |

Both approaches used two calls for the path to the package and five for its specification. Opening, checking and enumerating the directory rose from four to six. Final verification and closing rose from one to two. Each nested file fell from six to five. These are aggregate counts on this Mac. The common one-file case adds two calls. Thirteen milliseconds for the whole ten-package workload would allow less than 23.64 microseconds per visit even before other work. The current reader alone took about 55.69 microseconds per visit in this instrumented run.

### Reading and parsing separately

`CARGO_BUILD_JOBS=4 ruby usr/scripts/compat-resolution-profile.rb tmp/round4/lower/candidate1.json` verified 90 resolution samples and 90 startup observations against the fixture. The Rust discovery interval now includes opening and validating the descriptor. At ten packages each instrumented process recorded 550 specification reads and 550 parses, one each per package per resolution including warmups. The following medians are totals in milliseconds for each interval over those visits. Compilation and tests were active during parts of this diagnostic.

| Implementation | Resolve root | Discover | Read specification | Parse specification | Load declared files and verify |
| --- | ---: | ---: | ---: | ---: | ---: |
| Rust | 3.457 | 12.231 | 8.012 | 1.410 | 9.988 |
| Ruby | 7.847 | 19.944 | 16.051 | 25.037 | 19.521 |
| Node | 7.868 | 13.171 | 11.621 | 11.441 | 16.116 |

`ruby tmp/round7/compare-loaded.rb` alternated ten fresh processes per version between the historical Ruby control and the unpacked candidate gem. Each process loaded the text before timing, warmed each case 50 times and measured 500 parses. The initial comparison of serialized Ruby objects stopped because the candidate adds optional input and upstream fields. The second comparison checked that those new fields were nil on the fixtures, then compared the shared parsed values or error category and message. All matched. This measures the accumulated changes since the control, including earlier parser work. It does not isolate a single change.

| Loaded input | Bytes | Control CPU ms | Candidate CPU ms | Control allocations | Candidate allocations |
| --- | ---: | ---: | ---: | ---: | ---: |
| Ordinary export | 197 | 23.92 | 17.42 | 242,000 | 124,500 |
| 8 KiB summary | 8,409 | 792.74 | 176.83 | 8,453,000 | 136,000 |
| Same long input with an unclosed map | 8,408 | 789.91 | 173.82 | 8,435,500 | 117,000 |

### Startup and complete Rust workload

`bash tmp/round7/ready.sh` ran `ruby scripts/pressure-bench.rb --self-test` successfully. Neither the preliminary nor final minute of one-second samples found ten consecutive seconds averaging 80% CPU idle. The full runs below describe the available Mac under load.

Five alternating startup pairs (`bash tmp/round3/repeat-start.sh`) measured median pre-fixture RSS of 6,111,232 bytes for the historical control and 2,228,224 bytes for the candidate. A separate profile of 15 launches per executable measured 1,900,544 bytes for the plain executable, 5,373,952 for CoreFoundation alone, 5,816,320 for Security alone and 1,949,696 for the delayed startup control. Startup does not determine the full-process peak.

`ruby tmp/round7/prove.rb tmp/round7/before target/release/examples/compat_bench` alternated ten fresh process pairs at each load, using the previous standalone build, then the current one, reversing order on alternate rounds. All 60 processes matched fixture sizes and digests. Both used the same five warmups and 50 measured iterations. Columns give medians in previous / current order.

| Packages | Peak RSS bytes | Elapsed ms | CPU ms | Resolution p95 µs |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 4,317,184 / 4,177,920 | 5.005 / 4.950 | 4.990 / 4.835 | 92.17 / 92.71 |
| 10 | 4,775,936 / 4,554,752 | 37.815 / 36.550 | 37.735 / 36.475 | 826.77 / 762.00 |
| 100 | 7,806,976 / 7,602,176 | 376.020 / 366.260 | 371.420 / 361.900 | 7,224.17 / 7,127.27 |

### Full release comparisons

The [historical control and host](20261221104138_release-controls-and-archive-recovery.md#full-workload-on-the-available-mac) match the previous investigation. `bash tmp/round7/gates.sh final` alternated `PRAY_PRESSURE_SAMPLES=5 ruby scripts/pressure-bench.rb --gate --json` on that control and `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` on the candidate twice. Entries are median elapsed ms / CPU ms / peak RSS bytes / resolution p95 µs. Loads of 100 packages are observational.

| Client | Packages | Control 1 | Candidate 1 | Control 2 | Candidate 2 | Limit |
| --- | ---: | --- | --- | --- | --- | --- |
| rust | 1 | 4.84 / 4.83 / 7880704 / 93.0 | 5.43 / 5.41 / 4161536 / 140.92 | 6.05 / 6.01 / 7880704 / 116.12 | 5.68 / 5.65 / 4161536 / 113.5 | 3 / 3 / 4371252 / 114 |
| rust | 10 | 37.74 / 37.21 / 8372224 / 1088.0 | 39.45 / 38.32 / 4603904 / 893.33 | 45.99 / 43.73 / 8323072 / 1092.83 | 39.81 / 39.51 / 4538368 / 1001.5 | 13 / 13 / 5143757 / 807 |
| rust | 100 | 370.22 / 368.01 / 10960896 / 7961.25 | 369.74 / 367.5 / 7667712 / 7815.58 | 469.32 / 456.63 / 11010048 / 10266.54 | 428.95 / 411.34 / 7618560 / 9009.67 | none |
| ruby | 1 | 35.55 / 35.42 / 37404672 / 738.54 | 23.83 / 23.76 / 33636352 / 740.38 | 38.71 / 37.96 / 37388288 / 620.29 | 27.08 / 25.87 / 33685504 / 672.92 | 16 / 16 / 37513626 / 2038 |
| ruby | 10 | 234.1 / 233.38 / 37650432 / 2707.17 | 138.53 / 137.56 / 34914304 / 2575.04 | 257.2 / 254.36 / 38387712 / 3000.62 | 147.14 / 145.52 / 35160064 / 2869.62 | 84 / 84 / 38097716 / 4672 |
| ruby | 100 | 2325.97 / 2280.28 / 41304064 / 26136.33 | 1285.15 / 1272.72 / 40255488 / 22775.21 | 2513.24 / 2446.83 / 41451520 / 32332.5 | 1634.18 / 1496.41 / 39763968 / 35098.62 | none |
| npm | 1 | 26.55 / 45.2 / 71204864 / 682.75 | 19.52 / 31.11 / 70746112 / 442.5 | 30.32 / 49.52 / 71499776 / 749.38 | 21.51 / 32.73 / 70778880 / 625.54 | 17 / 30 / 81791386 / 1320 |
| npm | 10 | 107.97 / 173.43 / 75087872 / 1982.83 | 82.14 / 135.69 / 77234176 / 1588.58 | 119.06 / 192.77 / 75186176 / 2310.25 | 95.28 / 152.24 / 80183296 / 2075.38 | 42 / 71 / 87801856 / 3039 |
| npm | 100 | 798.1 / 1041.65 / 110821376 / 14398.71 | 609.71 / 874.25 / 111624192 / 11541.13 | 904.56 / 1147.41 / 110329856 / 18254.38 | 870.02 / 1065.55 / 111656960 / 21938.75 | none |

The control failed 15 then 17 checks and the candidate failed 14 then 13. Average CPU idle during each run was 44.4%, 46.1%, 12.5% and 15.5% in table order. All four failed elapsed and CPU limits for all three clients at both gated loads, plus the ten-package Rust resolution p95. The first candidate also missed the one-package Rust p95. Neither candidate missed a memory ceiling. The smallest Rust RSS margin was 209,716 bytes at one package.

`ruby tmp/round7/summary.rb` compared both pairs and the previous two pairs. Package counts, input and output lengths, output digests, warmups and iterations agreed throughout. `ruby tmp/round3/fingerprint.rb` matched before and after the full comparisons and after the installed package checks. Test load varied, so these results cannot establish idle performance or attribute every difference to the changes.

### Node retained memory at ten packages

The candidate's median process peak exceeded the control by 2,146,304 bytes in the first full pair and 4,997,120 in the second. Both candidate peaks stayed below 87,801,856 bytes. `python3 tmp/round7/retained.py` alternated five fresh processes per build, loading the historical distribution or the unpacked candidate. Each process ran ten batches of 55 resolutions, checked the rendered digest after each batch, released the result and collected twice after yielding to the event loop.

At batches one and ten both builds had median retained array buffers of 139,662 bytes and external memory of 3,646,471 bytes. From batch one to ten, median used heap rose from 9,243,288 to 9,784,320 bytes for the control and 9,828,056 to 10,471,304 for the candidate. Median resident memory reached 93,044,736 and 96,468,992 bytes respectively. Forced collection and repeated batches make this a separate diagnostic.

`python3 tmp/round7/long-run.py` repeated the comparison for 50 batches per process. All 500 post-collection samples had exactly the same array-buffer and external counts as above. Between batches 10 and 50 median used heap increased by 93,816 bytes for the control and 106,520 for the candidate. At batch 50 median RSS reached 114,229,248 and 116,539,392 bytes. This reproduced higher candidate RSS without evidence of accumulating live array buffers. It leaves the source of the resident growth open.

A separate 50-batch pass with `python3 tmp/round7/v8.py` and `python3 tmp/round7/v8-table.py` sampled V8 statistics. Each cell below is the median of five within-process changes from batch 10 to batch 50 in bytes.

| Build | RSS | V8 physical heap | Used heap | Executable heap | V8 malloc counter | Code and metadata |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Control | +19,595,264 | +16,777,216 | +123,136 | 0 | 0 | +54,447 |
| Candidate | +19,120,128 | +16,777,216 | +89,136 | 0 | 0 | +22,255 |

Both runs show a 16 MiB increase in the physical heap alongside much smaller changes in live data. Heap capacity is a stronger lead for the late increase than retained buffers. The process and V8 counters do not have identical accounting boundaries. This does not explain the earlier difference in the single-batch release comparisons.

## Next

1. A1 and A10 block release. On the available Mac, repeat the two full candidate runs alternating with the control during a sustained idle interval. Keep the 50 measured iterations and all existing limits. Even the faster ten-package reader trial exceeds the full budget. Separate open, directory iteration and close time before changing validation. Compare any proposed reduction against the same directory replacement and nested-link tests.
2. A2 passes for both standard local runs. Keep monitoring network use separately, compare successful first and repeated requests with the refusal case, and check both architectures and the [combined build](20261221113235_package-directory-verification.md#next).
3. A3 and A4. Run the new tests on Linux. Check aliases on case-insensitive volumes and temporary replacement during separate upstream reads. The loaded Ruby cases support retaining the current parser. On Node, sample each V8 heap space during the first batch without forced collection. Compare high-water marks and native allocations with the same ten-package inputs. Keep the allocation experiment separate from the release workload.
4. A5–A8 passed locally. Repeat all sizes, installed package and frozen lock checks on every change. The gem and npm entry count have no margin. A9 remains blocked pending native Windows coverage and the three [failed scenarios](https://github.com/kiskolabs/pray/actions/runs/50610092856) on matching source. The directory descriptor fix does not extend to Windows. No remote run, tag or publication occurred.
5. B4–B6. Keep the [archive and recovery work](20261221111335_macos-startup-and-recovery.md#next), especially volume and inode exhaustion, unsupported hard links and edits after the last observation. Retain strict position findings under B9 and serial npm builds under E6. The [backlog review](../reviews/20261221081037_backlog-review-before-1-31-0.md#next) retains the other priorities and conditional work.

## Source

- [Release checklist](20261220212326_prepare-1-31-0-release.md) and [previous local checks](20261221113235_package-directory-verification.md)
- [Reader](../../crates/pray-core/src/package_reader.rs), [resolution](../../crates/pray-core/src/resolve_one.rs), [file loading](../../crates/pray-core/src/resolve_exports.rs) and [regressions](../../crates/pray-core/src/package_reader_tests.rs)
- [Resolution probes](../../usr/scripts/compat-resolution-probes.rb), [compatibility runner](../../scripts/pressure-bench.rb) and [package budgets](../../scripts/check-package-sizes.rb)
