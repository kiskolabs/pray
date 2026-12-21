# Specification aliases and full release comparisons before 1.31.0

## Participants

Andrei Makarov

## Decisions

Keep the existing time, process memory and package limits, the full workload and platform certificate validation. Measure network use separately. Require two complete passing candidate runs. A phase profile cannot clear a release failure.

## Effects

### Repeated comparison on the available Mac

`bash tmp/round8/initial/ready.sh` used the [previous candidate](20261221122038_anchored-package-reads.md) unchanged and the same [historical control](20261221094108_package-integrity-and-pressure-controls.md#compatibility-measurement-design). The initial ten samples averaged 80.2% CPU idle. During the four complete runs, CPU idle averaged 76.3%, 72.2%, 77.2% and 71.2% in order. The Mac was substantially quieter than in the previous comparisons. The results are still specific to this host.

The control exceeded 15 limits twice and the previous candidate exceeded 11 twice. All four failed elapsed and CPU time at one and ten packages for Rust and Ruby. All four also failed elapsed time at both loads and ten-package CPU time for Node. All candidate memory and resolution p95 measurements passed. The previous candidate's ten-package Rust elapsed times were 34.90 and 33.84 ms against 13 ms. The control took 33.92 and 34.52 ms. The timing failure persisted even when the host was quieter.

### Correctness before further optimization

`cargo test --locked -p pray-core --lib edits_through_a_second_name` failed when an edited specification contributed different bytes through a hard link named `copy.md`. The [previous name comparison](20261221122038_anchored-package-reads.md#replacing-a-directory-and-restoring-it-before-verification) could also miss an alternate spelling or trailing dot component. On macOS and Linux the reader compares device and inode from metadata already collected on the open files. The ordinary spelling still catches replacement with a new inode. When a different top-level specification spelling has a different identity and different bytes, the reader checks the current original name relative to the same directory descriptor. Distinct files on a case-sensitive filesystem can have different contents.

`cargo test --locked -p pray-core --lib discovery_and_nested_reads` separately reproduced a macOS error when a regular file stood in for an intermediate directory. This now reports the declared file as missing, consistent with the earlier traversal. Links, directory leaves and escaping paths still fail validation. Normal paths no longer require a new path buffer for each open.

`cargo test --locked -p pray-core --lib package_reader_tests` passed four tests. The local volume accepted `BASE.PRAYSPEC` as a second spelling of `base.prayspec`. The tests exercised both in-place edits and replacement. The distinct-name branch needs a case-sensitive host. The identity check is limited to the anchored reader. Other platforms retain the name comparison and upstream planning uses a separate path. No new dependency or public format was introduced.

### Validation on the edited working tree

`ruby tmp/round3/fingerprint.rb` measured 1,345 paths at `7b99beb0f14215bf106a14ac1de6cd32f7d1cd2a9d01fbd1cfbad8142ae05cac` on top of `4cd45dc`. The scripts under `tmp/` are disposable local probes. The project commands and test inputs are below.

- `cargo build --locked --offline --release -p pray-bench --example compat_bench` passed as a standalone build. The linker warns that older macOS versions ignore delayed initialization.
- `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings`, `make loc-check` and `git diff --check` passed. The line check reported 233 warnings and no failures.
- `make size-check` passed all five limits. The native CLI measured 9,141,152 / 9,500,000 bytes, the gem 147,456 / 147,456 bytes and npm core 155,047 / 163,840 compressed bytes, 471,565 / 700,000 unpacked bytes and 400 / 400 entries.
- `bash tmp/round8/packs.sh`, `bash tmp/round8/install.sh`, `bash tmp/round8/gem-install.sh` and `bash tmp/round8/frozen.sh` passed the [installation and lock checks](20261221111335_macos-startup-and-recovery.md#final-validation-after-the-pax-reader-change). Both Deno and both Bun smoke tests passed. The lockfiles were byte-identical.
- `cargo test --locked -p pray-core --test source_symlink` passed six cases. `cargo build --locked -p pray-cli` and `PRAY_NO_VERSION_CHECK=1 target/release/pray drift` succeeded. `target/release/pray analyze --prayspec fixtures/render/inputs/packages/base/base.prayspec --config testdata/shared/analysis/cases.json --format counts` matched both installed reports.
- `ruby usr/scripts/lock-matrix.rb registry-distribution tarball-package git-distribution inputs provisioned compose-fragment recovery preview` passed all 24 cases.
- `cargo test --workspace --locked --no-fail-fast` passed 785 top-level tests, excluding nested reports. `CARGO_BUILD_JOBS=3 cargo test --locked --release -p pray-core --lib --test git_source_fetch_bytes -- --ignored --test-threads=1` passed the two ignored core tests.
- `CARGO_BUILD_JOBS=4 ruby usr/scripts/compat-resolution-profile.rb tmp/round4/lower/candidate1.json` validated 90 resolution and 90 startup observations. At ten packages each instrumented process read the specification 550 times and parsed it 550 times. The five warmups and 50 measured resolutions each visited every package once. Reading and parsing took median totals of 9.772 and 1.702 ms in Rust, 21.788 and 32.141 in Ruby and 15.368 and 12.804 in Node. Other compilation and tests were active during this diagnostic.

### First use of TLS on macOS

The first unsigned universal build had delayed initialization of Security and CoreFoundation in both architectures. `PRAY_PRESSURE_SAMPLES=3 ruby usr/scripts/compat-trust-profile.rb tmp/round8/before-intel` confirmed three refusals of an untrusted issuer. The existing `cargo +stable test --release --offline --locked --target x86_64-apple-darwin -p pray-cli --test platform_trust` passed under Rosetta, even after temporarily constructing the client with an added test root first. The ordinary CLI refusal and that test alone missed an initialization failure.

A standalone program using the release libraries failed with SIGBUS when the first client merged a test root under delayed initialization on x86_64. `ruby tmp/round8/probe-status.rb tmp/round8/x86_64-apple-darwin-{normal,delayed}` repeated the comparison three times. All three delayed processes with the additional root aborted before the server completed a connection. All three ordinary processes with the root completed ten connections each. Both modes refused the untrusted issuer in all three sets of ten. No system trust settings changed.

The [new executable](../../crates/pray-cli/examples/trust_connect.rs) starts outside the Rust test harness. It trusts one temporary test root in addition to the platform roots and requires two successful local HTTPS responses. The server closes each connection. `ruby crates/pray-cli/tests/support/platform_trust.rb tmp/round8/failing-trust` reproduced SIGBUS with the saved pre-fix Cargo release example. This establishes a failure in the cold process under translation. Native Intel hardware was unavailable. The test does not establish a crash in an ordinary registry request.

The [build script](../../crates/pray-cli/build.rs) now selects delayed initialization only for supported ARM64 macOS release targets. The compiler probe explicitly targets arm64. Intel uses ordinary initialization. The [release workflow](../../.github/workflows/build-cli-release.yml) runs the new test on executable architectures and emits a warning if a non-native architecture cannot run. Keep platform validation of dates, issuer and name in the existing test.

### Network measurements

`ruby tmp/round8/connections.rb tmp/round8/aarch64-apple-darwin-{normal,delayed} tmp/round8/x86_64-apple-darwin-normal` rotated five fresh processes per cell. Each client opened ten connections to the local server. Median peak RSS values in bytes below are cumulative within the process. A successful response contained two bytes. Verification remained enabled in every case. The probe isolates client initialization and TLS. It does not measure archive transfer or CLI peak memory.

| Architecture and initialization | Local chain | Entry | Client ready | After first | After tenth |
| --- | --- | ---: | ---: | ---: | ---: |
| ARM64 ordinary | Trusted test root | 6,029,312 | 6,684,672 | 10,584,064 | 11,599,872 |
| ARM64 delayed | Trusted test root | 2,146,304 | 10,616,832 | 14,401,536 | 15,433,728 |
| ARM64 ordinary | Refused | 6,029,312 | 6,602,752 | 11,370,496 | 12,156,928 |
| ARM64 delayed | Refused | 2,146,304 | 2,736,128 | 15,335,424 | 16,089,088 |
| Intel under Rosetta, ordinary | Trusted test root | 4,075,520 | 4,530,176 | 7,999,488 | 8,339,456 |
| Intel under Rosetta, ordinary | Refused | 4,087,808 | 4,521,984 | 7,716,864 | 7,897,088 |

### Node first-batch memory

`python3 tmp/round8/spaces.py` alternated ten historical and ten unpacked candidate processes at ten packages using the full workload. It sampled V8 spaces at setup, phase boundaries and every fifth measured resolution without forced collection. All processes matched the expected input, output and digest. At resolution 25, median physical space for new objects was 8,388,608 bytes in the control and 8,912,896 in the candidate. At resolution 50 it was 8,388,608 and 14,442,496. At the end it was 8,388,608 and 16,777,216. The V8 peak malloc counter reached 3,149,824 and 3,686,400 bytes respectively. This counter covers only the allocations V8 reports.

`python3 tmp/round8/last-space.py` repeated the comparison while loading the V8 reporting module only after recording the workload's process peak. The median peak was 75,309,056 / 85,164,032 bytes in control / candidate order. Median used heap at the end was 13,461,500 / 13,490,868 bytes, array buffers 442,997 / 348,283 bytes and physical new space 8,388,608 / 16,777,216 bytes. Nine of ten candidate processes reached 16 MiB in that space and all controls ended at 8 MiB. This supports investigating allocation pressure during resolution before changing buffer retention. It does not establish a leak or identify an allocation site.

`python3 tmp/round8/gc-events.py` used `node --trace-gc-nvp` for ten alternating pairs. Between the parse and resolution reports, median young-generation collection counts were 11 and 5, with peak pre-collection heap of 14,924,040 and 19,867,632 bytes. Fewer collections occurred alongside a larger young generation. Bytes reported at collections omit work since the last collection and cannot establish total allocation.

### Final macOS candidate

The target restriction, new regression and workflow changed the measured input set to 1,346 paths at `29ae9a01eca800d5121da8d1b548cbf000d6033d24d2a19ef834b1a39ae42024`. `bash tmp/round8/recheck.sh` used Rust 1.99.1 from the installed stable toolchain with both macOS targets and an isolated Cargo target directory. The local execution extracted the new workflow step with Ruby YAML and adjusted the target directory. It passed for both architectures.

- For each of `aarch64-apple-darwin` and `x86_64-apple-darwin`, `cargo build --release --locked -p pray-cli --target "$target" --example trust_connect` and `ruby crates/pray-cli/tests/support/platform_trust.rb "target/$target/release/examples/trust_connect"` passed. The Intel build ran under Rosetta. The Intel release test for platform trust passed again.
- `cargo +stable build --release --locked --offline -p pray-cli --target "$target"` passed for both targets. `lipo -create` produced a local unsigned 20,462,480-byte universal executable. `lipo -archs tmp/round8/pray` reported x86_64 and arm64. `otool -arch "$architecture" -l tmp/round8/pray` showed delayed initialization on both frameworks only in the arm64 slice. The Intel slice changed from 11,315,248 to 11,311,320 bytes. The explicitly targeted ARM64 slice stayed at 9,141,136. The size gate measures the standalone native CLI, separately from the universal file.
- `PRAY_NO_VERSION_CHECK=1 /usr/bin/arch -"$architecture" tmp/round8/pray version` printed 1.31.0 for each architecture. The same analysis command used above through each slice produced identical output. `PRAY_PRESSURE_SAMPLES=5 ruby usr/scripts/compat-trust-profile.rb tmp/round8/targets/{aarch64,x86_64}-apple-darwin/release/pray` rejected all ten untrusted connections. Median CLI process peaks were 16,138,240 bytes on ARM64 and 8,269,824 under Rosetta. Translation changes memory accounting, so this is not a native Intel comparison.
- `bash tmp/round8b/release.sh` repeated the standalone benchmark build, size checks, formatting, Clippy and line checks successfully with the same five size measurements and 233 warnings. `bash tmp/round8b/package-check.sh` repeated all four installation and lock checks successfully and verified the input fingerprint. `make test-release` passed 27 examples.
- `cargo test --workspace --locked --no-fail-fast` passed 785 tests again, with 12 ignored. `cargo test --locked -p pray-bench --no-fail-fast -- --ignored --test-threads=1 --nocapture` passed all ten scaling cases, with verification at 0.51 and two resolutions divided by one at 1.98. The two ignored core tests ran before the macOS link change. The change applies to the CLI and benchmark build scripts.
- `cargo test --release --offline --locked -p pray-cli --test platform_trust` and `bash tmp/round8b/matrix.sh` passed. All 24 cases matched again. The standalone native CLI refused the test issuer five times, with median peak RSS of 16,220,160 bytes.

### Filesystem behavior

`bash tmp/round8/volumes.sh` created a case-sensitive APFS disk image. The test checked that a differently capitalized filename did not exist before running `TMPDIR="$point" cargo test --locked --offline -p pray-core --lib package_reader_tests`. All four cases passed. Creation of the second, ExFAT image failed. The unsupported-link and capacity checks therefore used a separate 64 MiB FAT16 image.

`bash tmp/round8/fat.sh` called the production `write_package_output` through a local executable linked against the built core library. Creating a new archive returned OS error 45 because hard links were unavailable. The empty destination directory stayed empty. Replacement of an existing file succeeded. An initial assertion expecting one directory entry failed because macOS also created `._package` on this filesystem.

`bash tmp/round8/retest-volume.sh` confirmed that the metadata file was present immediately after writing the original, before replacement. The test checked the complete listing and bytes. A write larger than the mounted image failed with OS error 28. The old content survived, the listing matched and no staging directory remained. Both images were detached. This covers archive output replacement, separately from archive extraction and directory backup recovery.

### Cost of opening a package

`ruby tmp/round8/counts.rb` measured the previous reader's combined open interval at 8.431 ms for 550 visits. `ruby tmp/round8/open.rb` split the new reader's interval using a disposable instrumented copy. `ruby tmp/round8/phases.rb tmp/round8/open-final.log` summarized ten batches of 55 passes over ten packages. Time and aggregate Unix call counts were measured in separate alternating batches, using the same fixture as the [previous reader comparison](20261221122038_anchored-package-reads.md#directory-and-file-costs).

| Operation | Median ms for 550 visits | Unix calls per visit |
| --- | ---: | ---: |
| Check package path | 2.879 | 2 |
| Open directory | 5.907 | 1 |
| Verify opened directory identity | 0.197 | 1 |
| Construct directory stream | 2.596 | 4 |
| Iterate entries and select specification | 0.275 | 0 |
| Read specification | 7.001 | 5 |
| Read and check nested export | 6.718 | 5 |
| Recheck package path | 1.581 | 1 |
| Close directory | 0.197 | 1 |

All batches used 20 calls per visit. The empty interval measured 0.013 ms. On this Mac most discovery work happens before the entry loop. Removing the identity check could recover at most a small fraction of the time spent opening the directory. Reading both files alone took over 13 ms in this diagnostic. The full compatibility measurement remains decisive.

### Final full workload

`bash tmp/round8/ready.sh` ran `ruby scripts/pressure-bench.rb --self-test` successfully. The ten-second interval before startup averaged 80.4% CPU idle. Five startup pairs with `bash tmp/round3/repeat-start.sh` measured pre-fixture RSS of 6,111,232 bytes for the historical control and 2,244,608 for the candidate.

`ruby tmp/round8/prove.rb tmp/round8/before target/release/examples/compat_bench` separately alternated the previous candidate and the final candidate for ten pairs per load. All 60 processes matched the expected fixture. Values below are medians, in previous / final order.

| Packages | Elapsed ms | CPU ms | Peak RSS bytes | Resolution p95 µs |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 4.565 / 4.530 | 4.555 / 4.510 | 4,145,152 / 4,243,456 | 83.48 / 85.52 |
| 10 | 34.215 / 33.715 | 34.140 / 33.645 | 4,587,520 / 4,694,016 | 768.63 / 708.69 |
| 100 | 332.685 / 331.465 | 330.935 / 330.425 | 7,348,224 / 7,593,984 | 6,433.52 / 6,591.11 |

The measured memory increase matters at one package, where the candidate had 127,796 bytes of median headroom in this comparison. The ten-package elapsed difference is small relative to the remaining budget shortfall. No timing improvement is assumed outside this sample.

`bash tmp/round8/gates.sh final` alternated `PRAY_PRESSURE_SAMPLES=5 ruby scripts/pressure-bench.rb --gate --json` on the historical control and `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` on the final candidate. All loads used five warmups and 50 measured iterations. Values below give median elapsed ms / CPU ms / peak RSS bytes / resolution p95 µs. The 100-package load is observational.

| Client | Packages | Control 1 | Candidate 1 | Control 2 | Candidate 2 | Limit |
| --- | ---: | --- | --- | --- | --- | --- |
| rust | 1 | 4.75 / 4.74 / 7897088 / 90.21 | 4.63 / 4.6 / 4227072 / 79.42 | 4.74 / 4.73 / 7864320 / 83.79 | 4.51 / 4.51 / 4227072 / 83.96 | 3 / 3 / 4371252 / 114 |
| rust | 10 | 35.44 / 35.0 / 8290304 / 749.17 | 35.19 / 34.86 / 4653056 / 812.67 | 35.88 / 35.13 / 8323072 / 724.75 | 34.65 / 34.4 / 4702208 / 675.58 | 13 / 13 / 5143757 / 807 |
| rust | 100 | 345.77 / 344.43 / 10682368 / 6275.79 | 339.36 / 337.57 / 7536640 / 6300.29 | 358.88 / 358.4 / 10829824 / 7087.42 | 352.32 / 348.78 / 7536640 / 7061.5 | none |
| ruby | 1 | 33.05 / 32.95 / 37257216 / 594.54 | 21.33 / 21.29 / 33488896 / 572.08 | 33.49 / 33.43 / 37437440 / 557.46 | 21.25 / 21.2 / 33734656 / 510.5 | 16 / 16 / 37513626 / 2038 |
| ruby | 10 | 225.31 / 224.6 / 39157760 / 2597.83 | 130.8 / 130.35 / 34930688 / 2334.96 | 232.8 / 232.24 / 38780928 / 2724.0 | 129.05 / 128.68 / 35471360 / 2269.54 | 84 / 84 / 38097716 / 4672 |
| ruby | 100 | 2213.96 / 2204.34 / 40960000 / 23011.08 | 1154.59 / 1150.33 / 40484864 / 20164.38 | 2228.63 / 2219.0 / 41271296 / 23342.83 | 1242.83 / 1237.38 / 40157184 / 22359.79 | none |
| npm | 1 | 26.4 / 44.41 / 71041024 / 665.33 | 18.39 / 28.77 / 70631424 / 346.21 | 26.17 / 44.09 / 71122944 / 692.17 | 17.84 / 28.51 / 70647808 / 388.58 | 17 / 30 / 81791386 / 1320 |
| npm | 10 | 100.53 / 163.1 / 75022336 / 1894.92 | 80.62 / 131.35 / 84197376 / 1614.92 | 102.27 / 166.14 / 74973184 / 1956.5 | 81.32 / 132.86 / 81182720 / 1515.88 | 42 / 71 / 87801856 / 3039 |
| npm | 100 | 763.18 / 1002.34 / 111067136 / 13122.71 | 587.78 / 847.52 / 111345664 / 10385.29 | 764.39 / 998.5 / 111099904 / 13386.0 | 600.04 / 857.9 / 111771648 / 11185.63 | none |

The control failed 15 checks twice. The final candidate failed 12 then 11. CPU idle averaged 77.3%, 73.1%, 70.8% and 70.9% in table order. The same 11 time limits failed in all four comparisons. The first candidate also exceeded the ten-package Rust resolution p95 by 5.67 µs. Every candidate memory limit passed. `ruby tmp/round8/summary.rb` compared 12 full runs including both prior pairs and the initial measurements above. The workload, byte counts and output digests agreed. The final fingerprint matched before and after the full runs and the installed package checks.

## Next

1. A1 and A10 block release. Preserve the 50 measured iterations, all budgets and the two passing runs requirement. The [historical 15-iteration sample](20261221094108_package-integrity-and-pressure-controls.md#compatibility-measurement-design) did not establish a passing 50-iteration baseline. Both the historical and current clients still miss 11 limits even with substantial idle capacity. Investigate ways to reduce filesystem operations per resolution while preserving detection of edits and redirects. A change to the workload or limits requires a separate decision.
2. A9 remains blocked. Run the expanded native Windows selection and the [three failed tag scenarios](https://github.com/kiskolabs/pray/actions/runs/50610092856) on matching source. No remote workflow was started. Test the Linux descriptor walk on Linux. The Mac tests covered both case behaviors and Intel translation, without native Intel hardware.
3. A2 passes for the standalone ARM64 workload. Keep checking both macOS slices, the separate network profile and the [combined build](20261221113235_package-directory-verification.md#next). A3 and A4. On Node, compare collection cadence for parser and path operations separately, then repeat uninstrumented full runs. Avoid retaining package contents between resolutions based only on these measurements.
4. A5–A8 passed locally on the final fingerprint. Retest on any change. Keep the gem and npm entry count at or below their current sizes. Keep publication separate.
5. B4–B6. Test exhaustion during extraction separately from the completed output test, including inode exhaustion. Continue with writes after the final metadata observation, recovery across interrupted directory renames and simultaneous extractions. Preserve B9 position checks, serial npm builds under E6 and the remaining [review priorities](../reviews/20261221081037_backlog-review-before-1-31-0.md#next).

## Source

- [Current release checklist](20261220212326_prepare-1-31-0-release.md), [prior reader investigation](20261221122038_anchored-package-reads.md) and [unchanged limits](../../scripts/pressure-ceilings.json)
- [Reader](../../crates/pray-core/src/package_reader.rs), [anchored operations](../../crates/pray-core/src/package_reader_anchored.rs), [opened file validation](../../crates/pray-core/src/source_open.rs) and [tests](../../crates/pray-core/src/package_reader_tests.rs)
- [macOS release build](../../.github/workflows/build-cli-release.yml), [trust fixture](../../crates/pray-cli/tests/support/platform_trust.rb) and [product notes](../../CHANGELOG.md)
