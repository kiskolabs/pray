# Local package directory verification before 1.31.0

## Participants

Andrei Makarov

## Decisions

Keep the [existing release criteria](20261221111335_macos-startup-and-recovery.md#next). Investigate directory discovery and validated reads before changing the parser. Measure the effect of one extra directory check independently. Keep the platform certificate verifier and the pressure limits unchanged.

## Effects

### Replacing a directory between reads

`ruby scripts/pressure-bench.rb --self-test` passed. `ruby tmp/round6/probe.rb` compiled the checkout's lookup and read functions, the benchmark fixture and a disposable macOS alternative. Each of ten batches rotated the four variants. Every variant checked the specification and export bytes for ten packages over 55 iterations. The fixture comprised 2,573 input bytes. Unix call counts use the [calibrated task counter](20261221104138_release-controls-and-archive-recovery.md#resolution-and-startup-a1a4-a10).

| Local trial | Unix calls for 550 packages | Calls per package |
| --- | ---: | ---: |
| Original path-based lookup and validated reads | 8,250 | 15 |
| Open files relative to the same directory descriptor and use read_to_end | 9,900 | 18 |
| Same descriptor with the existing buffered read through EOF | 7,700 | 14 |
| Read only the initially reported file length | 6,600 | 12 |

These rows exclude project path validation and parsing. The last variant can overlook growth after metadata collection and is unsuitable. The descriptor approach retained the original directory on replacement. The buffered variant still took at least 23.921 ms for this subset against 13 ms allowed for the whole ten-package workload. The host was heavily loaded. No speed claim follows. `rustc --edition=2021 tmp/round6/fd.rs -o tmp/round6/fd` confirmed that neither ReadDir nor DirEntry provided AsFd here. The trial's raw directory stream and its restricted handling of directory entry types were kept out of production.

The original path-based reader returned a specification from the first tree and an export from its replacement after a deterministic rename between reads. Separate verification paths also accepted an unexpected redirect when bytes matched. `cargo test --locked -p pray-core --test source_symlink` exposed both failures. The new tests move the directory, introduce a link to the original at either the leaf or parent, and separately substitute a real directory with identical file contents. A fresh resolution accepts the real replacement. Restoring the original allows the old checks to succeed.

The resolver now retains the declared path depth and directory identity from the existing component checks, then samples the directory again after collecting package bytes. Before packaging or verifying an update it rechecks the declared components for redirection and compares the directory identity. The identity uses device and inode on Unix. Other targets use creation time when the filesystem provides it. That fallback cannot distinguish every replacement. The additional identity check applies to declared directories. Other source types still check the package root for redirection on verification.

A trailing slash reproduced another bypass in `cargo test --locked -p pray-core --test source_symlink resolved_package_rechecks`. The metadata lookup now uses the path's components without the trailing separator. Both spellings pass. `ruby tmp/round6/validate.rb` injected replacements between reads using the new check. Both the directory swap and the link swap returned integrity errors. Disabling the check in the probe reproduced both acceptances. The extra check raised the count for a two-component declaration from 17 to 18 calls per package in ten batches of 550 visits, including the two original path checks.

These checks observe the path at specific points. A temporary substitution reversed before the next observation can still escape detection. They do not provide a filesystem snapshot or pin every open to the same directory. The descriptor trial remains relevant for this limitation.

### Windows coverage

The Windows workflow now includes `--test source_symlink`. The redirect regression creates a real directory junction with `cmd.exe /d /c mklink /J` on Windows and uses symbolic links on Unix. `ruby -ryaml -e 'YAML.parse_file(".github/workflows/ci.yml")'` passed. `rustup target list --installed` showed only the local Apple Silicon target. No Windows run, remote CI request, tag or publication occurred.

### Scaling test variance

`cargo test --locked -p pray-bench -- --ignored --test-threads=1 --nocapture` failed the update check. One two-pass observation took 33.072 ms against 9.936 ms for one pass, giving 3.33 against the permitted 1.4–2.8. The original implementation warmed only the smaller fixture and took each timing once in a fixed order. `ruby tmp/round6/scale.rb tmp/round6/scale-before` ran that test in 30 new processes. Six failed and the observed ratio ranged from 1.12 to 3.24.

The update test now warms both fixtures, rotates the three operations evenly through each position, prints all observations and uses the median of nine measurements per operation. The two-pass workload still performs both resolutions inside the timed interval. The ratio limits and the independent full pressure harness are unchanged. `cargo test --locked -p pray-bench --test update_scaling -- --ignored --test-threads=1 --nocapture` passed both tests. Clippy flagged the initial array indexing. The final implementation iterates over the rows directly.

`ruby tmp/round6/scale.rb tmp/round6/scale-before tmp/round6/scale-final` alternated 30 processes per test executable on the same product code. Four single-observation tests failed with ratios spanning 1.09–3.27. The revised tests passed all 30 with ratios spanning 1.55–2.52. `ruby tmp/round6/negative.rb` compiled two disposable variants. One pass in place of two failed three times at 0.87–1.00. Four passes failed three times at 3.32–4.30. This measures guard stability and sensitivity, without implying a product speedup.

A separate run of the ignored suite failed `verify_project_scales_near_linearly_with_managed_spans` at 2.61 against 2.5. `ruby tmp/round6/verify.rb tmp/round6/verify-before` ran this unchanged test in 30 fresh processes. All passed at 0.26–1.00. The single failure is unresolved. The final `cargo test --locked -p pray-bench --no-fail-fast -- --ignored --test-threads=1 --nocapture` passed all ten tests. Verification measured 0.61 and two passes divided by one measured 1.72.

### Interrupted output replacement

`python3 tmp/round6/move-parent.py` injected a parent rename and created a distinct tree at the former parent name. The code used a disposable copy with wrappers immediately before and after each of the two directory renames. All four cases reported that the destination changed. The other writer's file stayed intact. The original and prepared bytes were both recoverable under the displaced parent.

| Parent moved | Original under displaced parent | New bytes under displaced parent |
| --- | --- | --- |
| Before the first rename | Original destination | Staging area |
| After the first or before the second | Backup | Staging area |
| After the second | Backup | Installed destination |

The [five prior failure cases](20261221111335_macos-startup-and-recovery.md#package-replacement-b5-and-b6) also passed. Locate the displaced parent and stop concurrent writers before following the [recovery procedure](20261221104138_release-controls-and-archive-recovery.md#replacement-and-recovery-b5-and-b6). The new tree at the old name may belong to a different writer.

### Validation

The local scripts under `tmp/` are diagnostic aids. The following project commands ran against the updated working copy.

- `cargo test --workspace --locked --no-fail-fast` passed 781 top-level tests excluding child summaries, with 12 normally ignored. `cargo test --locked -p pray-core --test source_symlink` passed all six tests again after the Windows selection change. `CARGO_BUILD_JOBS=3 cargo test --locked --release -p pray-core --lib --test git_source_fetch_bytes -- --ignored --test-threads=1` passed the two ignored core tests. The ten scaling checks are recorded above.
- `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings`, `make loc-check` and `git diff --check` passed after the test changes. The line check reported 233 warnings and no failures.
- `cargo build --locked --offline --release -p pray-cli -p pray-bench --bins --example compat_bench` passed with the previous linker warning for older macOS versions. Both `make size-check` runs passed. Rust measured 9,141,136 / 9,500,000 bytes, up 16 bytes. The gem remained at 147,456 / 147,456 bytes. npm core remained at 155,047 / 163,840 compressed bytes, 471,565 / 700,000 unpacked bytes and 400 / 400 entries.
- `cargo build --locked -p pray-cli` and `PRAY_NO_VERSION_CHECK=1 target/release/pray drift` passed. `target/release/pray analyze --prayspec fixtures/render/inputs/packages/base/base.prayspec --config testdata/shared/analysis/cases.json --format counts` matched both [previously installed packages](20261221111335_macos-startup-and-recovery.md#final-validation-after-the-pax-reader-change). No gem or npm product files changed in this pass.
- `ruby usr/scripts/lock-matrix.rb registry-distribution tarball-package git-distribution inputs provisioned compose-fragment recovery preview` passed all 24 cases. `PRAY_PRESSURE_SAMPLES=5 ruby usr/scripts/compat-trust-profile.rb target/release/pray` observed five issuer refusals. Median peak RSS was 16,187,392 bytes and median elapsed time was 53.178 ms. This separate network observation covers a first rejected loopback connection only.
- `CARGO_BUILD_JOBS=4 ruby usr/scripts/compat-resolution-profile.rb tmp/round4/lower/candidate1.json` passed the checks for 90 resolution and 90 startup observations. The uninstrumented Rust pre-fixture median was 2,277,376 bytes. Each client performed 550 specification reads and 550 parses in 55 ten-package resolutions. The following medians in ms include instrumentation overhead and competing host activity. The Rust file interval includes the new post-read check.

| Client | Package root | Discovery | Specification reads | Parsing | Declared files |
| --- | ---: | ---: | ---: | ---: | ---: |
| Rust | 4.649 | 15.503 | 11.624 | 1.834 | 16.639 |
| Ruby | 8.986 | 25.059 | 19.511 | 30.891 | 24.477 |
| Node | 9.087 | 19.166 | 15.831 | 15.398 | 23.407 |

### Final pressure comparison

`bash tmp/round6/ready.sh` used the [same Mac and control export](20261221104138_release-controls-and-archive-recovery.md#full-workload-on-the-available-mac). The working tree includes earlier uncommitted changes on `4cd45dc`. `ruby tmp/round3/fingerprint.rb` recorded 1,341 paths with fingerprint `18ea7fbc3abd63bae95921a8fd1bf91dc1f432b23d33bfd664d96b6c56f66425`. There was no idle interval in the 60 seconds before measurement. CPU idle samples were 8–37%. The five startup pairs gave medians of 6,111,232 bytes for the control and 2,260,992 for the candidate before fixture creation.

The initial diagnostic used `cargo build --locked --offline --release -p pray-cli -p pray-bench --bins --example compat_bench`. `ruby tmp/round6/prove.rb tmp/round6/before target/release/examples/compat_bench` alternated ten fresh process pairs per load. At one package this build produced median RSS of 4,399,104 bytes, 27,852 over budget. The project pressure command builds the benchmark separately with `cargo build --locked --release -q -p pray-bench --example compat_bench`. The two invocations produced different binaries from the same sources. The startup and phase profile above used the combined build for the uninstrumented binary.

The self-test passed. The two alternating pairs used `PRAY_PRESSURE_SAMPLES=5 ruby scripts/pressure-bench.rb --gate --json` on the historical control and `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` on the candidate. Both used all three clients, five warmups and 50 measured iterations with the existing ceilings at one and ten packages. The 100-package case and isolated lock phase remain diagnostic.

`ruby tmp/round6/summary.rb` compared both pairs with the preceding four results. All per-sample package counts, input and output lengths, SHA-256 digests and iteration parameters agreed. The control failed 17 checks twice. The candidate failed 13 and 14. Both candidate runs exceeded elapsed and CPU time at both gated loads for all clients and the Rust ten-package resolution p95. The second also exceeded the one-package Rust p95. Both candidates met every gated process RSS limit. The smallest margin was 45,876 bytes for Rust at one package.

`ruby tmp/round6/gate-cpu.rb` used one-second samples from `/usr/sbin/iostat -C -w 1 -c 360` through the end of the measurements. The four approximate mean idle percentages including benchmark work were 16.5%, 16.1%, 13.0% and 15.8%. These comparisons do not represent an idle runner. `ruby tmp/round6/gate-table.rb final` gives median elapsed ms / CPU ms / peak RSS bytes / resolution p95 µs.

| Client | Packages | Control 1 | Candidate 1 | Control 2 | Candidate 2 | Limit |
| --- | ---: | --- | --- | --- | --- | --- |
| rust | 1 | 7.3 / 6.39 / 7897088 / 156.71 | 5.4 / 5.37 / 4325376 / 106.92 | 5.67 / 5.66 / 7897088 / 108.46 | 5.95 / 5.76 / 4308992 / 125.21 | 3 / 3 / 4371252 / 114 |
| rust | 10 | 42.37 / 41.8 / 8306688 / 996.54 | 43.6 / 42.72 / 4718592 / 974.92 | 42.57 / 41.45 / 8273920 / 954.83 | 42.68 / 42.28 / 4784128 / 1145.75 | 13 / 13 / 5143757 / 807 |
| rust | 100 | 405.36 / 399.08 / 10895360 / 8727.62 | 444.15 / 411.9 / 8044544 / 9517.5 | 450.66 / 412.79 / 11190272 / 8624.67 | 424.16 / 413.33 / 7995392 / 9402.38 | none |
| ruby | 1 | 35.76 / 35.7 / 37322752 / 676.17 | 28.23 / 27.68 / 33669120 / 1163.0 | 36.25 / 36.09 / 37519360 / 629.58 | 24.27 / 24.09 / 33652736 / 519.58 | 16 / 16 / 37513626 / 2038 |
| ruby | 10 | 254.83 / 252.63 / 38649856 / 3186.04 | 138.17 / 137.26 / 35340288 / 2544.33 | 263.15 / 256.31 / 38502400 / 3825.25 | 142.49 / 141.17 / 35061760 / 2843.04 | 84 / 84 / 38097716 / 4672 |
| ruby | 100 | 2419.78 / 2367.24 / 41336832 / 28850.21 | 1379.96 / 1337.2 / 39845888 / 25534.5 | 2537.3 / 2416.17 / 41566208 / 35748.67 | 1335.87 / 1320.0 / 40206336 / 25995.21 | none |
| npm | 1 | 29.98 / 50.69 / 71237632 / 757.71 | 19.57 / 30.77 / 70844416 / 511.79 | 32.26 / 51.48 / 71221248 / 918.71 | 20.36 / 32.33 / 70860800 / 432.17 | 17 / 30 / 81791386 / 1320 |
| npm | 10 | 122.78 / 190.44 / 75137024 / 2377.04 | 94.14 / 150.82 / 80920576 / 1999.17 | 114.41 / 181.67 / 75202560 / 2219.67 | 92.66 / 148.92 / 81559552 / 1927.75 | 42 / 71 / 87801856 / 3039 |
| npm | 100 | 902.95 / 1122.42 / 110477312 / 19246.29 | 741.68 / 1001.94 / 111132672 / 16355.08 | 886.34 / 1147.43 / 110870528 / 16975.83 | 690.21 / 954.57 / 111083520 / 16007.0 | none |

### Build selection and memory margin

`ruby tmp/round6/prove.rb tmp/round6/before tmp/round6/standalone tmp/round6/combined` rotated all three binaries through ten processes per load with matching counts, digests and iterations. The earlier binary is the immediately preceding working copy, distinct from the historical gate control. Each cell gives median elapsed ms / CPU ms / process RSS bytes / resolution p95 µs.

| Packages | Previous standalone | Current standalone | Current combined |
| ---: | --- | --- | --- |
| 1 | 5.435 / 5.420 / 4,300,800 / 107.67 | 5.410 / 5.410 / 4,349,952 / 102.77 | 5.765 / 5.755 / 4,423,680 / 126.92 |
| 10 | 40.920 / 40.720 / 4,759,552 / 853.04 | 44.235 / 43.970 / 4,784,128 / 1,130.75 | 42.820 / 42.585 / 4,898,816 / 983.34 |
| 100 | 429.830 / 423.275 / 8,011,776 / 9,516.38 | 432.035 / 428.450 / 7,880,704 / 8,567.00 | 432.915 / 426.350 / 7,880,704 / 8,619.46 |

The standalone candidate had only 21,300 bytes of median headroom at one package in this diagnostic. The combined build exceeded the same limit by 52,428 bytes. At ten packages the current standalone median elapsed time rose by 3.315 ms and CPU by 3.250 ms. This merits profiling the additional directory check in isolation on a less busy host before attributing the entire difference to it. Keep the validation even where the cost is visible.

`size target/release/examples/compat_bench tmp/round6/before tmp/round6/combined` showed 4,898,816 bytes of text in each standalone executable and 4,915,200 in the combined one. `cargo tree --locked --offline -p pray-bench --prefix none --format '{p}|{f}'` and the same command with `-p pray-cli` added showed extra features in the combined graph, including JSON in reqwest, macros and the multithreaded runtime in Tokio, and additional syntax support in syn. The initial local comparison script did not handle Cargo's section headings. Comparing package rows alone succeeded. This does not isolate a causal feature. No package features or versions were changed.

### Installed packages on the final fingerprint

`bash tmp/round6/packs.sh` packaged the gem and both npm packages. The first offline install could not create an npm cache directory in the sandbox. With access to the existing cache, `bash tmp/round6/install.sh`, `bash tmp/round6/gem-install.sh` and `bash tmp/round6/frozen.sh` passed. The [same isolated installation checks](20261221111335_macos-startup-and-recovery.md#final-validation-after-the-pax-reader-change) confirmed matching installed CLI reports, frozen Deno checks, both Bun checks and byte-identical candidate lockfiles. The fingerprint matched before and after the full comparisons and after the installations.

## Next

1. A1 and A10 still block release. Schedule the two alternating comparisons when the available Mac can remain idle for the complete workload. Preserve all budgets, the platform verifier and the five-process, 50-iteration workload. Do not infer a timing regression from the loaded control alone.
2. A2 passes for the two standard gate builds here. Keep the combined-build overrun visible. Build the benchmark separately when comparing with the standard gate. To explain the difference, compare each extra feature group with the same compiler, archive size, RSS, startup sample and workload. Keep monitoring network use separately.
3. A3 and A4. Measure root validation, directory enumeration, specification reads and export reads independently. Test one descriptor per package with full error handling and source changes, including replacement reversed before the last check. Preserve duplicate detection and read through EOF. Retain the Ruby parser and Node allocation work from the [prior queue](20261221111335_macos-startup-and-recovery.md#next).
4. A5–A8 passed locally at the recorded fingerprint. Retest the five sizes, installed packages and frozen locks on any revision change. A9 remains blocked on the matching native Windows job and the three [failed scenarios](https://github.com/kiskolabs/pray/actions/runs/50610092856). Include the junction test, creation-time collisions, open handles and restoration. Repeat the unchanged verification scaling check under idle and loaded conditions before revising that measurement.
5. B4–B6. Keep the remaining archive and recovery cases from the prior queue. The four parent replacement cases above are covered locally. Next exercise real unsupported hard links, space exhaustion and edits after the last metadata observation. Preserve strict position findings under B9 and serial npm builds under E6. Retain the other [review priorities](../reviews/20261221081037_backlog-review-before-1-31-0.md#next).

## Source

- [Release checklist](20261220212326_prepare-1-31-0-release.md) and [previous measurements](20261221111335_macos-startup-and-recovery.md)
- [Directory checks](../../crates/pray-core/src/source_path.rs), [resolution](../../crates/pray-core/src/resolve_one.rs) and [regressions](../../crates/pray-core/tests/source_symlink.rs)
- [Update scaling guard](../../crates/pray-bench/tests/update_scaling.rs), [Windows selection](../../.github/workflows/ci.yml) and [unchanged limits](../../scripts/pressure-ceilings.json)
