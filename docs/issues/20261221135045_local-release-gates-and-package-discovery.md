# Local release gates and package discovery for 1.31.0

## Participants

Andrei Makarov

## Decisions

Apply the [local release decision](20261220212326_prepare-1-31-0-release.md#decisions). Keep the existing timing, process memory, package and certificate checks. Require two complete local passes. Publication remains separate.

## Effects

The [previous measurements](20261221134253_linux-reader-and-extraction-storage.md) identified 11 reproducible timing failures. The primary measurement for the local trials was elapsed time for ten packages. The Mac used ARM64 macOS and the client versions recorded in the [earlier controls](20261221104138_release-controls-and-archive-recovery.md). All timings are local. Only the certificate and integration fixtures used loopback servers.

### Resolution boundaries

`ruby scripts/pressure-bench.rb --self-test` passed. `PRAY_BENCH_ITERATIONS=50 PRAY_BENCH_WARMUP=5 PRAY_BENCH_PACKAGES=10 target/release/examples/compat_bench` reported distinct parse, resolution, render and lock p95 times of 15.62, 695.62, 11.96 and 30.00 µs. Total elapsed and CPU times were 40.04 and 34.29 ms. Only the complete workload counts toward release.

`ruby tmp/round10/parents.rb` and `ruby tmp/round9/phases.rb tmp/round10/parents.log` split the existing Rust reader's directory checks on the ten-package fixture. Each of ten timed batches had 550 visits. Ten separate kernel count batches confirmed one call at each of the three checkpoints. Median totals were 1.378 ms for the shared parent, 1.400 ms for the package directory and 1.515 ms for the final leaf check. The initial parent checks alone cannot account for the 21.27 ms minimum elapsed overrun in the previous comparisons.

`cargo test --locked --offline -p pray-core --lib finishing_resolution` failed when an intermediate directory was renamed and replaced by a link back to the same tree. The final leaf still had its original identity. The reader now rechecks the declared ancestors at the end of resolution, using the same check as packing and plan verification. `cargo test --locked --offline -p pray-core --lib package_reader_tests` passed five cases. No cross-resolution cache was introduced. A check at the end cannot rule out every transient filesystem change.

### Packing after a local edit

The Ruby and Node packers copied paths again without comparing their contents with the resolved tree. In each client, six regressions covered edits to a file or the specification, replacement by a symbolic link at the file, containing directory or package root, and an additional dangling specification link. In the first Ruby run the sandbox also refused a local test socket.

- `bash tmp/round10/ruby.sh` ran `bundle exec rspec spec/pray/source_symlink_spec.rb spec/pray/archive_spec.rb spec/pray/registry_spec.rb` under `rubygems/pray-cli`. With local sockets the initial result was 47 examples with six failures. All 47 passed after the repair.
- `bash tmp/round10/node.sh` ran `../node_modules/.bin/tsc -p tsconfig.test.json` and `node --test dist-test/archive/praypkg*.test.js` under `npmjs/pray-core`. Six of 19 tests initially failed. All 19 passed after the repair. A further round trip with a payload named `archive.tar` brought the passing count to 20.
- Both clients now stage the same validated file bytes used to recompute the tree hash. A listed specification can supply its own bytes. The resolver saves the original specification for a separate byte comparison even when it is absent from the tree hash. Manually constructed library objects without that optional snapshot still lack the comparison for an unlisted specification. The file readers reject linked paths under the package root. The root check is path based. It does not provide an atomic directory snapshot or cover every rename of an ancestor above the package.

### Compression during local publishing

The first full Node CLI suite stalled in `catalogAfterUpstreamBump` during the local publish for the exact-constraint test. One-second local samples of the child and parent found the compressor waiting in a read and Node waiting in its synchronous process loop. Stopping only the stalled compressor produced `zstd failed` and a failing CLI assertion. The evidence identifies the wait. It does not establish a defect in either runtime.

Node now creates the intermediate tar in a private temporary directory beside the staged tree, checks its complete size and passes the finished file to the compressor. This removes the parent input pipe from packing. The extra file uses temporary storage. The existing limit also applies to the headers and padding. No change was made to the decompressor or the transfer protocol in this step.

`python3 tmp/round10/upstream.py` repeated `node --test --test-name-pattern="moves an exact constraint" dist-test/package-upstream.integration.test.js` in the CLI package ten times with a 40-second per-process bound. Each run passed the selected test. The complete CLI suite also passed. The original stall was intermittent, so these runs cannot establish that all process waits are gone.

`python3 tmp/round10/packing.py` alternated three old and three new processes per language, resolving and packing the same local project with eight 4 MiB assets and a small export. All 12 tree hashes matched. These are medians of process lifetime RSS reported by `/usr/bin/time -l`, in bytes. No network transfer was involved.

| Client | Previous installed code | Current code |
| --- | ---: | ---: |
| Ruby | 133,808,128 | 134,430,720 |
| Node | 169,852,928 | 93,913,088 |

`python3 tmp/round10/volume.py` observed 67,130,264 temporary bytes while Node packed the 32 MiB fixture. The tar occupied 33,575,424 bytes and the compressed result occupied 3,344 bytes. With file contents just under 64 MiB the tar reached 67,112,960 bytes including framing. Node rejected it before compression, preserved the existing three-byte archive and left no temporary files. The observed temporary peak was 134,210,960 bytes. The archive limit governs accepted output. Scratch storage for staging and a tar can approach twice that amount or more with framing.

### Allocation diagnosis

`python3 tmp/round10/alloc.py` ran ten alternating pairs for paths and ten for parsing on the earlier fingerprint. Both variants used the same Node startup sequence, one initial resolution and render, and then 550 package visits per process. Sampling included objects already collected. These approximate totals describe allocation sites, not retained objects or peak RSS.

- The candidate path probe attributed medians of about 1.69 MB to path joining, 1.45 MB to normalization and 1.17 MB to construction of file status objects. Four of ten processes grew their young generation from 8 to 16 MiB.
- The parser probe attributed about 1.77 MB to array pushes, 1.49 MB to iterator advancement and 0.96 MB to whitespace scanning. Five of ten processes grew from 8 to 16 MiB. All 20 control processes stayed at 8 MiB. The two trials do not identify a unique cause of the capacity change.

### Verification on the Mac

The original baseline on `96e1a21` had 1,346 measured paths and digest `67425aa57920455886b06e991b140350df20105d28e6f4d92c82f7e3a625139e`. `ruby tmp/round3/fingerprint.rb` measures file names and SHA-256 contents across the clients, test data, scripts and workflows. Local scripts under `tmp/` are disposable. None of the following ran a remote workflow.

- `cargo test --workspace --locked --no-fail-fast` passed 786 tests with 12 ignored, counting the last summary for each test executable. `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings` and `make loc-check` passed. The line check reported 234 warnings. The release linker warned that older macOS versions ignore delayed initialization.
- `make test-rb` passed RuboCop across 273 files, RBS validation, all five RSpec workers, 550 property checks and eight invariant checks. The test runner regenerated its tracked list of 86 test files, adding the analysis, prayer inputs, trust feed and release metrics suites. This changed the measured fingerprint during the first round of package checks. The comparison detected the change and stopped. The new list is retained.
- `npm -w pray-core test` and `npm -w pray-cli test` from `npmjs` passed 322 and 101 tests respectively in serial builds. `npm run lint` in the core package reported 35 informational findings and no import cycles.
- `make size-check` passed after both packing changes. The gem used all 147,456 bytes and npm used all 400 entries both times. The intermediate npm package was 155,224 bytes compressed and 472,157 unpacked. The final package was 155,258 of 163,840 compressed bytes and 472,254 of 700,000 unpacked bytes. The final Rust binary was 9,141,152 of 9,500,000 bytes.
- `bash tmp/round10b/package-check.sh` repeated offline package installation and comparison of the installed analysis reports against Rust. The isolated npm copy passed `npm ci --ignore-scripts --no-audit --no-fund --offline`, then both packages' `test:deno` and `test:bun` scripts. The npm and Deno lockfiles remained byte-identical.
- `python3 tmp/round10/interop.py` built packages with the installed Ruby and Node libraries. Both producers used the same UTF-8 specification, CRLF export and binary payload named `archive.tar`, with and without the specification listed in the tree. Rust, Ruby and Node read all four archives, with 12 matching results for payload bytes and tree hashes.
- `CARGO_BUILD_JOBS=3 cargo test --locked --release -p pray-core --lib --test git_source_fetch_bytes -- --ignored --test-threads=1` passed the two ignored core cases. `cargo test --locked -p pray-bench --no-fail-fast -- --ignored --test-threads=1 --nocapture` passed all ten scaling cases. Normalized package resolution and managed verification ratios were 0.72 and 0.50 respectively.
- `bash tmp/round10b/matrix.sh` ran `cargo test --locked -p pray-core --test source_symlink`, `cargo build --locked -p pray-cli` and `PRAY_NO_VERSION_CHECK=1 target/release/pray drift`. The six tests, build and drift check passed. `ruby usr/scripts/lock-matrix.rb registry-distribution tarball-package git-distribution inputs provisioned compose-fragment recovery preview` passed 24 cases. `make test-release` passed all 27 examples.
- `PRAY_PRESSURE_SAMPLES=5 ruby usr/scripts/compat-trust-profile.rb target/release/pray` observed five rejections of an untrusted local issuer. Median network peak RSS was 16,154,624 bytes. Certificate verification is unchanged.
- `bash tmp/round10b/exact.sh` matched all 1,346 measured paths at `948a7f87d81ce5684132b5a936a0b329b4226a125dec96335c782829efc819b0` before rebuilding, after the installed package checks and after the matrix and release tests.

### Full local comparisons

`bash tmp/round10/attempt.sh` used disposable copies of the built Node core for `python3 tmp/round10/whitespace.py`. The only change in the second copy was a shared whitespace expression instead of a fresh regular expression in the scanner. All ten alternating pairs at each of one, ten and 100 packages agreed on workload and output digest. At ten packages the current and experimental median elapsed times were 106.65 and 109.145 ms. The candidate expression won six pairs and lost four. Trial minus current ranged from −13.87 to +14.67 ms. The measurement did not justify changing the parser.

`bash tmp/round10/ready.sh` ran the meter self-test again. The local host did not reach 80% idle over ten seconds in the minute before sampling. The highest such average was 65.3%, and the last was 64.6%. These results measure the available machine under load. They do not establish idle-host timing.

`bash tmp/round3/repeat-start.sh` measured median startup RSS of 6,111,232 bytes for the historical control and 2,244,608 for the candidate over five pairs. `ruby tmp/round10/prove.rb tmp/round10/before target/release/examples/compat_bench` separately alternated the previous and current standalone Rust binaries ten times at each load. All sizes and output digests matched. Each process used five warmups and 50 measured iterations.

| Packages | Previous / current elapsed ms | Previous / current CPU ms | Previous / current RSS bytes | Previous / current resolution p95 µs |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 4.54 / 4.67 | 4.525 / 4.645 | 4,227,072 / 4,128,768 | 80.875 / 88.35 |
| 10 | 34.615 / 35.68 | 34.575 / 35.62 | 4,694,016 / 4,554,752 | 746.00 / 741.895 |
| 100 | 331.33 / 331.405 | 329.47 / 331.02 | 7,577,600 / 7,454,720 | 6,291.58 / 6,145.855 |

Keep the correction for redirected parents. The ten-package elapsed median increased by 1.065 ms. The new validation is a correctness change. No time ceiling was raised.

`bash tmp/round10/gates.sh final` alternated `PRAY_PRESSURE_SAMPLES=5 ruby scripts/pressure-bench.rb --gate --json` on the historical control and `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` on the candidate. `ruby tmp/round10/gate-table.rb final` reports medians of elapsed ms, CPU ms, process peak RSS bytes and resolution p95 µs, in order.

| Client | Packages | Control 1 | Candidate 1 | Control 2 | Candidate 2 | Limit |
| --- | ---: | --- | --- | --- | --- | --- |
| rust | 1 | 4.71 / 4.7 / 7897088 / 82.29 | 4.95 / 4.94 / 4128768 / 95.79 | 4.72 / 4.72 / 7897088 / 89.96 | 4.87 / 4.85 / 4145152 / 89.54 | 3 / 3 / 4371252 / 114 |
| rust | 10 | 34.16 / 34.1 / 8323072 / 688.5 | 35.01 / 34.98 / 4554752 / 692.79 | 34.57 / 34.53 / 8290304 / 636.25 | 34.2 / 34.17 / 4571136 / 640.42 | 13 / 13 / 5143757 / 807 |
| rust | 100 | 351.7 / 350.14 / 10813440 / 6792.04 | 359.71 / 357.7 / 7634944 / 6754.12 | 352.35 / 350.35 / 10993664 / 6695.79 | 336.7 / 335.52 / 7290880 / 6016.71 | none |
| ruby | 1 | 32.94 / 32.86 / 37109760 / 442.08 | 22.19 / 22.17 / 33570816 / 640.88 | 32.01 / 31.94 / 37289984 / 560.75 | 20.09 / 20.04 / 33767424 / 393.5 | 16 / 16 / 37513626 / 2038 |
| ruby | 10 | 226.92 / 225.74 / 37650432 / 2471.21 | 122.32 / 122.11 / 35454976 / 2091.75 | 225.91 / 225.28 / 37912576 / 2472.62 | 121.46 / 121.25 / 35356672 / 2017.83 | 84 / 84 / 38097716 / 4672 |
| ruby | 100 | 2225.61 / 2191.34 / 41271296 / 23348.29 | 1175.97 / 1171.88 / 37928960 / 20474.54 | 2128.36 / 2116.65 / 41353216 / 21829.5 | 1153.99 / 1152.04 / 37601280 / 19160.92 | none |
| npm | 1 | 25.37 / 45.32 / 71286784 / 620.0 | 18.21 / 29.31 / 70680576 / 411.29 | 26.39 / 45.75 / 71090176 / 677.67 | 18.06 / 29.04 / 70926336 / 392.75 | 17 / 30 / 81791386 / 1320 |
| npm | 10 | 100.43 / 164.27 / 75005952 / 1744.21 | 80.91 / 132.22 / 80822272 / 1641.0 | 97.35 / 161.31 / 75186176 / 1632.17 | 79.96 / 133.38 / 84393984 / 1572.58 | 42 / 71 / 87801856 / 3039 |
| npm | 100 | 754.91 / 986.9 / 110936064 / 13051.83 | 586.12 / 844.31 / 110919680 / 9821.63 | 768.28 / 1000.0 / 110723072 / 16481.67 | 553.23 / 821.76 / 111509504 / 9531.88 | none |

`ruby tmp/round10/failures.rb` confirmed 14, 11, 14 and 11 failures. All four runs exceeded the same eleven timing limits. Both candidate runs passed every applicable RSS and resolution p95 limit. The control also exceeded both Rust RSS ceilings and the single-package Node CPU ceiling. `ruby tmp/round10/gate-cpu.rb` measured mean idle capacity of 44.9%, 38.3%, 36.9% and 35.4% respectively. `ruby tmp/round10/summary.rb` verified the workload and digests against the preceding comparisons. The candidate fingerprint matched the installation and release checks before and after the full runs. No budgets, certificate validation settings or workloads changed.

## Next

- A1 and A10 remain local release blockers. Require two complete passes on the selected source. Repeat on the same Mac when it is quieter. The [previous quieter comparison](20261221134253_linux-reader-and-extraction-storage.md#full-comparisons) also failed the same eleven time limits. Neither the pressure runs nor the file probes establish a passing 50-iteration baseline for the [historical ceilings](20261221094108_package-integrity-and-pressure-controls.md#compatibility-measurement-design).
- A2 passes for the standalone ARM64 workload. Keep network use separate. A3 and A4 should next measure repeated package visits in a shared dependency graph, distinguishing repeated resolution of the same version from independent visits required by the fixture. Verify membership changes, link replacements and edits on every new resolution. Avoid a cache across resolutions. Reusing the Node whitespace pattern did not establish a useful improvement.
- A5–A8 passed locally. Rerun installed packages, frozen locks and all five sizes on the final source. Keep npm builds serial and generate the Ruby test list before taking the initial fingerprint.
- B4. Check temporary storage exhaustion during Node tar creation and interrupted packaging with a previous output in place. Measure the effect of many headers near the size limit. Check true inode exhaustion separately. B5 and B6. Continue with writes after the final check and interruption between directory renames. Keep the remaining [review priorities](../reviews/20261221081037_backlog-review-before-1-31-0.md#next).

- A9. Retain the native Linux and Windows results on matching source when available. Keep the [Windows selection](../../.github/workflows/ci.yml) and the [artifact workflow](../../.github/workflows/build-cli-release.yml) intact. The preceding Linux guest tests covered ARM64 only.

## Source

- [Reader verification](../../crates/pray-core/src/source_path.rs) and [reader tests](../../crates/pray-core/src/package_reader_tests.rs)
- [Ruby packing](../../rubygems/pray-cli/lib/pray/archive.rb) and [source safety regressions](../../rubygems/pray-cli/spec/pray/source_symlink_spec.rb)
- [Node packing](../../npmjs/pray-core/src/archive/praypkg.ts) and [packing regressions](../../npmjs/pray-core/src/archive/praypkg-pack.test.ts)
- [Review priorities](../reviews/20261221081037_backlog-review-before-1-31-0.md#next)
