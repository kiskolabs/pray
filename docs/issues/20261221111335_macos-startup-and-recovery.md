# macOS release startup, TLS costs and interrupted package writes

## Participants

Andrei Makarov

## Decisions

Use deferred framework initialization in supported macOS release builds. The operator accepted the higher observed memory peak on HTTPS requests and requested separate tracking for network use. Keep the system certificate verifier and all existing ceilings. Measure the complete three-client workload on the available Mac. The isolated lock timing is diagnostic. Keep release, tag and publication decisions separate.

## Effects

### Startup and trust (A1, A2, A10)

`ruby scripts/pressure-bench.rb --self-test` passed before the trials. The [previous run](20261221104138_release-controls-and-archive-recovery.md#repeat-with-the-mac-mostly-idle) missed 13 limits twice. At 1 and 10 packages Rust exceeded the 4,371,252 and 5,143,757 byte process limits before it even loaded a fixture.

The targeted dependency fitness review retained reqwest 0.13.5 and its transitive rustls-platform-verifier 0.7.1 on the network path. The earlier framework probes identified startup work that occurred even when no network call was needed. No dependency, certificate store, transport, runtime pin or cryptographic implementation changed. Replacing the verifier would require independent evidence of equivalent platform trust behavior. The linker experiment provided a narrower option.

- `nm -um target/release/examples/compat_bench` showed imports of both functions and CoreFoundation constants. A local C probe used the platform TLS policy and created a string. The default SDK selection initially failed with a linker and SDK mismatch. Using `xcrun --sdk macosx --show-sdk-path` selected the matching SDK. With normal or weak linkage the probe started around 5.7 MB. With delayed initialization it started around 1.9 MB but reached around 10.4 MB on first use. The 11.0 deployment target stayed unchanged. The linker warns that older systems can ignore the delay.
- `bash tmp/round4/trial.sh` built the benchmark and CLI with `cargo rustc --offline --locked --release` and the two delay flags. `ruby tmp/round4/prove.rb` alternated ten processes per load and variant. Both input lengths and the rendered digest matched the control fixture. Median peak RSS at 1 / 10 / 100 packages was 8,142,848 / 8,601,600 / 11,419,648 bytes before and 4,317,184 / 4,743,168 / 7,561,216 in the trial. This experiment targeted RSS alone.
- `ruby tmp/round4/cli.rb` used five rotated pairs of fresh processes. Median bytes for `pray version` fell from 6,668,288 to 2,752,512 and for a local compose-fragment install from 8,273,920 to 4,325,376. Rejection of an untrusted HTTPS index instead rose from 12,304,384 to 16,056,320 bytes. Both CLI builds returned exit 7. These are whole-process peaks. They do not measure throughput or account for server memory.
- `bash tmp/round4/trust-build.sh` and `ruby tmp/round4/trust.rb` exercised the linked client with a temporary local issuer. Both variants accepted the valid chain, rejected the untrusted issuer, expired certificate and wrong name, and used no persistent trust changes. The permanent regression also repeats the valid connection after the refusals. The first sandboxed loopback attempts failed to bind. With loopback access, `cargo test --locked -p pray-cli --test platform_trust` and `cargo test --locked --release -p pray-cli --test platform_trust` passed. The native macOS build workflow now runs this regression before assembling the universal binary.
- The CLI and unpublished benchmark use the same build script. `python3 tmp/round4/build-check.py` exercised the compiled build script. Only the supported native macOS release case selected the flags. Debug, non-macOS, explicit custom linker and missing tool cases retained ordinary linkage. `cargo package --offline --allow-dirty --list --locked -p pray-cli` included the build script and both trust test files. The check lists package contents only.
- The former linkage check accepted differently initialized binaries with identical library names. `ruby tmp/round4/check-delay.rb` reproduced the mismatch. `ruby tmp/round4/check-delay-new.rb` distinguished the old binary from the one with delayed Security and CoreFoundation. The profiler now checks initialization as well as library names. It builds the single-framework controls separately in the disposable copy.

### Directory discovery (A3)

`ruby tmp/round4/discovery.rb` varied the unrelated file count from 0 to 4,096. Five batches of 100 discoveries used the Rust lookup code with the macOS task syscall counter. Adding a second specification caused refusal in each fixture, then removing it restored discovery. The following are medians. Elapsed time is per lookup.

| Unrelated files | Unix calls per lookup | µs |
| ---: | ---: | ---: |
| 0 | 4 | 15.73 |
| 64 | 4 | 35.20 |
| 256 | 5 | 102.96 |
| 1,024 | 9 | 368.44 |
| 4,096 | 24 | 1,455.06 |

The cost rises even within one directory batch. Early return on the first specification would lose duplicate detection. No persistent discovery cache was introduced.

### Archive scratch failures (B4)

`python3 tmp/round4/pressure-storage.py` constrained only the child processes to 32,768 bytes per file. A valid padded input at the limit succeeded. At one byte over, 65,536 bytes and 1 MiB, Ruby raised a raw write error and Node blamed the compressed input. `bash tmp/round4/archive.sh storage-red` exposed one failure in each suite. After repair, `bash tmp/round4/archive.sh storage-green` passed 19 Ruby and 9 Node tests. The suites ran `bundle exec rspec spec/pray/archive_spec.rb` in the gem and `../node_modules/.bin/tsc -p tsconfig.test.json && node --test dist-test/archive/praypkg.test.js` in npm core. Each failed write produced an I/O error with empty output and scratch directories. A per-file limit simulates a failed write without filling the volume.

`python3 tmp/round4/metadata.py` measured three processes per case with `/usr/bin/time -l`. A 4 KiB PAX comment and a three-byte file used median peaks of 31,571,968 bytes in Ruby and 53,133,312 in Node. With a 32 MiB comment these rose to 98,500,608 and 86,933,504 bytes. The local input was 1,233 bytes compressed and 33,557,504 bytes expanded. Output remained correct and the scratch root was empty afterwards. Metadata still has a separate memory cost from copying regular files.

The large comment motivated a second change. `bash tmp/round4/archive.sh pax-red` passed 20 Ruby examples. Node passed nine tests and exposed a raw TypeError on a malformed UTF-8 path. The new readers scan the length and key in bounded pieces, check the last newline and skip values they do not use. Node now reports an archive integrity error on invalid PAX path encoding. The readers still decode path values in memory. Full decompression on the Node fallback still retains the expanded archive.

`bash tmp/round4/archive.sh pax-green`, `bash tmp/round4/archive.sh pax-length` and `bash tmp/round4/archive.sh pax-last` passed 20 Ruby and ten Node tests each. The long-field test crosses a one MiB comment and a length with 8,192 leading zeroes. `python3 tmp/round5/parity.py` checked 17 inputs per client, including lengths and keys spanning read boundaries, a later sparse key, malformed fields, 50,000 short records and a one MiB run of leading zeros. Invalid cases left output and scratch empty. An initial Ruby loop over individual digits took 1.782 s on the padded length. The chunked version took 0.242 s on one repeat, including process startup. This check is diagnostic.

`python3 tmp/round4/metadata.py` on the final reader measured median process peaks of 31,260,672 bytes in Ruby and 52,953,088 in Node on the same 32 MiB comment, down from 98,500,608 and 86,933,504. All 24 unpack operations across four sizes returned the three expected bytes with empty scratch directories. The sandbox prevented the initial OS counter read. These results use the local process statistics outside that restriction. The expanded file size is unchanged. No transfer or decompressor memory is included.

### Package replacement (B5 and B6)

`python3 tmp/round4/interrupt.py` compiled a disposable copy of the output code with filesystem fault points. It exited the process immediately after each real directory rename. After the first exit the original survived in the backup and the candidate remained staged. After the second exit both the installed candidate and original survived. Retries refused until the backup was checked and moved aside. The [manual recovery procedure](20261221104138_release-controls-and-archive-recovery.md#replacement-and-recovery-b5-and-b6) succeeded. Injected unsupported hard links left no partial output. Injected publication and restoration failures retained the original.

An open writer exposed a separate loss. Appending to the displaced file after the first rename previously reported success and deleted the edit. The regression in `cargo test --locked -p pray-core --lib package_output::` first showed that moving an otherwise intact tree changed its comparison key. Rust now compares relative names and ignores the moved root directory's own Unix change time. Before cleanup it checks the displaced tree again. A mismatch or failed comparison leaves the installed replacement and backup in place and reports both. All eight focused tests passed. Repeating the five fault cases preserved the appended bytes and returned an error.

This adds a metadata walk when replacing an existing directory. A writer can still race the final check. Neither the injection nor the local Unix test establishes power-loss safety, real hard-link support on other filesystems or Windows behavior.

### Separate network measurement

From the repository root, run `cargo build --release --locked -p pray-cli` and then `PRAY_PRESSURE_SAMPLES=5 ruby usr/scripts/compat-trust-profile.rb`. The latter accepts multiple executable paths and rotates them for comparison. It requires macOS process statistics and a loopback socket. It starts an ephemeral TLS server and measures an actual CLI search against an untrusted issuer. It requires server-side refusal and exit 7. It does not import an issuer into the operating system. Server setup and private key generation precede sampling.

`PRAY_PRESSURE_SAMPLES=5 ruby usr/scripts/compat-trust-profile.rb tmp/round4/pray-baseline target/release/pray` returned five samples per binary. Median peak RSS rose from 12,468,224 to 16,187,392 bytes. Median elapsed time including process launch was 52.95 → 56.20 ms. One candidate sample took 337.85 ms. Other validation jobs were running. No latency improvement is inferred. This is a separate diagnostic for the first refused connection, without a new ceiling. Successful remote transfer, authentication and repeated HTTP operations are outside it.

### Node allocations (A4)

`python3 tmp/round4/allocations.py` alternated five fresh Node processes per revision with two 55-resolution batches at ten packages. The first reporting pass failed on a JavaScript property name that collided with an inherited method. A dictionary without a prototype fixed aggregation. Sampling used the in-process inspector with a 16 KiB interval and included collected allocations. The control was the historical export from the previous review. Sampled allocations are estimates. The inspector affects both CPU and memory.

| Revision | Batch | Median sampled allocation bytes | Array buffers after GC | Heap after GC | RSS after GC |
| --- | ---: | ---: | ---: | ---: | ---: |
| Control | 1 | 43,737,080 | 139,662 | 9,203,736 | 76,611,584 |
| Candidate | 1 | 30,289,144 | 139,662 | 9,744,112 | 76,382,208 |
| Control | 2 | 37,452,168 | 139,662 | 9,724,656 | 89,522,176 |
| Candidate | 2 | 27,797,432 | 139,662 | 10,197,720 | 89,489,408 |

The two largest candidate groups were parser and path handling, each near 4 MiB per batch. These runs do not reproduce the earlier RSS difference after forced collection. They do show a larger candidate heap after collection. There is no evidence here of steadily accumulating array buffers.

### Validation before the PAX reader change

- `make size-check` passed again. Rust 9,141,120 / 9,500,000 bytes, gem 147,456 / 147,456 bytes, npm core 154,951 / 163,840 compressed bytes, 471,432 / 700,000 unpacked bytes and 400 / 400 entries.
- `bash tmp/round4/frozen.sh` repeated the [clean installation and frozen Deno and Bun checks](20261221104138_release-controls-and-archive-recovery.md#package-and-compatibility-checks-a5a9-b9-e6) in an isolated copy. Both lockfiles compared equal. `bash tmp/round4/packs.sh && bash tmp/round4/install.sh && bash tmp/round4/gem-install.sh` passed with the built npm archives and gem. The later Rust recovery change required repeating the comparison against the final Rust binary.
- `npm --prefix npmjs/pray-core test` passed 314 tests and `npm --prefix npmjs/pray-cli test` passed 101. `npm --prefix npmjs/pray-core run lint`, `npm --prefix npmjs/pray-cli run lint`, `npm --prefix npmjs/pray-core run test:workers-parse` and `npm --prefix npmjs/pray-cli run test:workers-parse` passed serially. In the gem, `bundle exec rspec` passed 564 examples and `bundle exec rubocop --cache false` passed for 273 files.
- `PRAY_NO_VERSION_CHECK=1 target/release/pray drift` exited 0. `ruby -ryaml -e 'YAML.parse_file(".github/workflows/build-cli-release.yml")'` passed. No remote workflow was started.
- `cargo test --workspace --locked --no-fail-fast` passed 779 top-level tests, excluding nested child summaries. Twelve normally ignored tests were outside this command. `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings`, `cargo fmt --all -- --check`, `git diff --check` and `make loc-check` passed. The line check reported 233 warnings and no failures.
- `target/release/pray analyze --prayspec fixtures/render/inputs/packages/base/base.prayspec --config testdata/shared/analysis/cases.json --format counts` again matched the parsed reports from both installed packages after the recovery change.
- `cargo build --locked -p pray-cli && ruby usr/scripts/lock-matrix.rb registry-distribution tarball-package git-distribution inputs provisioned compose-fragment recovery preview` passed all 24 cases before the PAX change.

### Profile calibration and remaining time costs

`cargo build --offline --locked --release -p pray-bench --example compat_bench` passed. `ruby usr/scripts/compat-resolution-profile.rb tmp/round3/quiet/candidate1.json` used the previous fixture as reference. All 90 resolution and 90 startup observations passed the profiler's checks. Only the two shipping frameworks in the startup probe, instrumented harness and actual harness had delayed initialization. The three isolated controls had none. Over 15 observations the new harness started at a median 2,277,376 bytes, down from 6,176,768. The plain, CoreFoundation and Security controls remained at 1,916,928, 5,357,568 and 5,799,936 bytes respectively.

`ruby tmp/round4/analyze.rb` summarized phase intervals. Each client performed 550 specification reads and 550 parses in 55 ten-package resolutions. Median accumulated milliseconds for these 550 calls are below. Other validation jobs were running during profiling. Use the complete separate gates for performance decisions.

| Client | Discovery | Spec reads | Parsing | Declared files |
| --- | ---: | ---: | ---: | ---: |
| Rust | 14.411 | 10.442 | 1.544 | 12.743 |
| Ruby | 24.086 | 19.374 | 27.930 | 23.547 |
| Node | 19.377 | 15.076 | 13.656 | 20.585 |

`ruby tmp/round4/prove.rb tmp/round4/baseline target/release/examples/compat_bench` checked ten alternating processes per variant per load with matching output. The new one-package median was 4,308,992 bytes. Its maximum reached 4,390,912 under competing load. The ten-package median was 4,751,360. There is little headroom at one package. These ten pairs and the earlier experiment are repeated measurements of one change, without a ceiling rewrite.

### Full release comparisons

`bash tmp/round4/readiness.sh` used the [same available Mac, toolchains and historical control](20261221104138_release-controls-and-archive-recovery.md#full-workload-on-the-available-mac). Before the PAX reader change, `ruby tmp/round3/fingerprint.rb` reported 1,341 paths with fingerprint `13808756dabe953292d4bdfc2c10c7920caed6370f8cb5ce9b8c3d21a28d650d` over the working copy based on `4cd45dc`. Five alternating pre-fixture probes produced medians of 6,111,232 bytes for the control and 2,260,992 for the candidate.

`ruby scripts/pressure-bench.rb --self-test` passed. For each pair the exported control ran `PRAY_PRESSURE_SAMPLES=5 ruby scripts/pressure-bench.rb --gate --json` and the candidate ran `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"`. The two pairs exceeded 17 / 14 and 16 / 11 limits respectively. The control exited 1 and make exited 2. `ruby tmp/round4/summary.rb` checked these four results and the [earlier four](20261221104138_release-controls-and-archive-recovery.md#repeat-with-the-mac-mostly-idle). All package counts, input and output lengths, output digests, five warmups and 50 measured iterations matched across all loads and clients.

The initial ten-second CPU idle average reached 80%. During the four workloads `/usr/sbin/iostat -C -w 1 -c 135` and `ruby tmp/round4/gate-cpu.rb` found approximately 52%, 46%, 52% and 59% mean idle time including the benchmark. Competing work precludes attributing small timing differences to the changes. Both candidates met every process memory limit. Both exceeded elapsed time at both gated loads for all clients. Both missed CPU time there except for Node at one package in the second run. Rust resolution p95 failed at both loads in the first run only.

`ruby tmp/round4/gate-table.rb final` gives median elapsed ms / CPU ms / peak RSS bytes / resolution p95 µs. The 100-package load is observational.

| Client | Packages | Control 1 | Candidate 1 | Control 2 | Candidate 2 | Limit |
| --- | ---: | --- | --- | --- | --- | --- |
| rust | 1 | 5.41 / 5.37 / 7913472 / 128.38 | 5.22 / 5.22 / 4243456 / 114.38 | 4.93 / 4.91 / 7897088 / 91.04 | 4.9 / 4.88 / 4243456 / 92.12 | 3 / 3 / 4371252 / 114 |
| rust | 10 | 39.53 / 39.41 / 8306688 / 846.71 | 39.96 / 39.66 / 4685824 / 926.38 | 37.09 / 37.02 / 8323072 / 812.75 | 37.8 / 37.65 / 4702208 / 804.79 | 13 / 13 / 5143757 / 807 |
| rust | 100 | 393.96 / 387.4 / 10878976 / 7419.12 | 397.13 / 395.3 / 7602176 / 7551.17 | 392.18 / 389.61 / 10878976 / 9218.42 | 395.35 / 376.37 / 7798784 / 8385.96 | none |
| ruby | 1 | 34.51 / 34.43 / 37421056 / 733.04 | 23.72 / 23.68 / 33619968 / 671.92 | 34.08 / 34.01 / 37322752 / 479.79 | 21.78 / 21.6 / 33505280 / 474.42 | 16 / 16 / 37513626 / 2038 |
| ruby | 10 | 240.92 / 238.77 / 38174720 / 2704.29 | 139.08 / 138.28 / 35061760 / 2647.04 | 235.59 / 234.68 / 38354944 / 2684.75 | 134.17 / 133.94 / 34881536 / 2362.58 | 84 / 84 / 38097716 / 4672 |
| ruby | 100 | 2291.75 / 2254.58 / 41320448 / 24506.38 | 1349.27 / 1290.16 / 40714240 / 25927.0 | 2257.81 / 2234.6 / 41402368 / 24220.54 | 1240.43 / 1235.78 / 40206336 / 21797.5 | none |
| npm | 1 | 28.69 / 47.12 / 71270400 / 748.83 | 19.98 / 31.25 / 70877184 / 439.5 | 27.23 / 45.48 / 71106560 / 676.71 | 18.93 / 29.54 / 70811648 / 386.33 | 17 / 30 / 81791386 / 1320 |
| npm | 10 | 106.95 / 174.34 / 75120640 / 2079.17 | 85.2 / 137.42 / 80445440 / 1727.5 | 110.76 / 175.01 / 75071488 / 2133.54 | 82.7 / 133.42 / 80543744 / 1590.88 | 42 / 71 / 87801856 / 3039 |
| npm | 100 | 805.64 / 1061.44 / 110477312 / 15000.63 | 660.3 / 924.78 / 111869952 / 17691.08 | 803.53 / 1041.73 / 111542272 / 13724.75 | 604.24 / 870.51 / 111722496 / 10642.5 | none |

### Final validation after the PAX reader change

`ruby tmp/round3/fingerprint.rb` reported 1,341 paths with fingerprint `44cfed02c833910c1e7e717d45f1345e0da01b333c58ee990facfa1ce7486c40`. The Rust sources and executables were unchanged from the previous series. Local scripts under `tmp/` are disposable measurement and orchestration aids. The project commands below are the repeatable checks.

- `make size-check` passed twice after the PAX changes. The gem stayed at 147,456 bytes and npm core at 400 entries. Compressed npm core measured 155,057 bytes on the first change and 155,047 on the final one. Its final unpacked size was 471,565 bytes. The Rust executable remained 9,141,120 bytes. `make loc-check` gave 233 warnings and no failures.
- `bash tmp/round5/ruby.sh` ran `bundle exec rubocop --cache false` and `bundle exec rspec` in the gem. All 273 files and 565 examples passed.
- `bash tmp/round5/packages.sh` ran `npm --prefix npmjs/pray-core run lint`, `npm --prefix npmjs/pray-core run test`, `npm --prefix npmjs/pray-core run test:workers-parse` then the same commands with `npmjs/pray-cli`. Two formatting findings in the initial check were corrected with `../node_modules/.bin/biome format --write src/archive/tar.ts src/archive/praypkg.test.ts` from npm core. Both linters, 315 core tests, 101 CLI tests and both worker checks passed.
- `bash tmp/round5/packs.sh`, `bash tmp/round5/install.sh` and `bash tmp/round5/gem-install.sh` passed again. The installed gem, npm CLI and Rust executable returned matching analysis reports. `bash tmp/round5/frozen.sh` used an isolated `npm ci --ignore-scripts --no-audit --no-fund --offline`, then `npm -w pray-core run test:deno`, `npm -w pray-cli run test:deno`, `npm -w pray-core run test:bun` and `npm -w pray-cli run test:bun`. Both lockfiles still matched by byte comparison.
- `python3 tmp/round5/fallback.py` built four compressed inputs with one MiB comments. In the clean core workspace, `node runtime.mjs`, `bun runtime.mjs` and `deno run --frozen --cached-only --node-modules-dir=auto --allow-all runtime.mjs` extracted the valid file and refused a later sparse key, invalid length or invalid UTF-8 before writing. Deno warned about the nested overrides field. No runtime configuration changed.
- `ruby usr/scripts/lock-matrix.rb registry-distribution tarball-package git-distribution inputs provisioned compose-fragment recovery preview` passed all 24 cases again. `cmp npmjs/deno.lock tmp/round5/clean/npmjs/deno.lock` and `cmp npmjs/package-lock.json tmp/round5/clean/npmjs/package-lock.json` confirmed equality to the candidate after the extra runtime checks. The Deno lock already differs from the base revision.
- `cargo test --locked -p pray-core --lib --test git_source_fetch_bytes -- --ignored --test-threads=1` passed both normally ignored core tests. `cargo test --locked -p pray-bench -- --ignored --test-threads=1 --nocapture` passed all ten scaling tests with a two-pass to one-pass update ratio of 2.04. `cargo test --locked -p pray-cli --no-default-features --bin pray` passed 32 tests.

### Cost of the Rust filesystem work

`ruby tmp/round4/io-cost.rb` compiled the current discovery and read functions with `rustc -O` and the [calibrated macOS task counter](20261221104138_release-controls-and-archive-recovery.md#resolution-and-startup-a1a4-a10). It constructed the same temporary fixture with `write_fixture`, asserted 278 or 2,573 input bytes and verified each declared export. Each of ten batches rotated the order of directory lookup, specification read, nested export read and the combined operation. Each operation visited all packages 55 times. The probe used precomputed roots and did not parse, hash, render or build a lock. The initial ten-package combined minimum was 32.612 ms during the exhaustive test. After all tests stopped, `bash tmp/round4/lower.sh` repeated the compiled probe. Other host activity persisted.

| Packages | Operation | Unix calls per batch | Minimum ms | Median ms |
| ---: | --- | ---: | ---: | ---: |
| 1 | Discovery | 220 | 0.926 | 1.053 |
| 1 | Specification read | 275 | 0.770 | 0.848 |
| 1 | Declared export | 330 | 0.846 | 0.952 |
| 1 | Combined | 825 | 2.707 | 3.063 |
| 10 | Discovery | 2,200 | 9.187 | 11.001 |
| 10 | Specification read | 2,750 | 7.461 | 9.248 |
| 10 | Declared export | 3,300 | 9.637 | 10.889 |
| 10 | Combined | 8,250 | 31.112 | 33.072 |

Every combined ten-package batch took longer than the 13 ms allowed for the entire benchmark. Even at the observed minimum this part alone would require a 58% reduction to fit, leaving nothing for the other phases. This describes the current path on this host. It cannot establish an absolute minimum for a different implementation or an idle host.

### Full comparisons after all changes

`bash tmp/round4/lower.sh` started after the tests and package builds finished. The 60 one-second samples preceding the run ranged from 2% to 60% idle. No ten-second window averaged 80% idle. Five startup pairs again produced 6,111,232 and 2,260,992 median bytes before fixture setup. The repeat used the same self-test and two alternating full comparisons as above. Treat this as a loaded-host observation.

`ruby tmp/round4/all.rb` verified identical workload parameters, input and output lengths and output digests across the twelve runs, including the two earlier series. `/usr/sbin/iostat -C -w 1 -c 132` and `ruby tmp/round4/gate-cpu.rb lower-cpu lower` estimated 20%, 30%, 36% and 39% mean idle time. The control failed 18 and 15 checks. Both candidate runs failed the same 14 checks. Each client exceeded both elapsed and CPU time at both gated loads. Rust also exceeded both resolution p95 limits. Neither run supports release.

A2 passes locally on this build. The narrowest median margin on Rust RSS was 127,796 bytes at one package and 425,165 at ten. The control failed both memory limits twice. At ten packages Node used 5,341,184 and 5,226,496 more bytes than its control. Both values remained within the existing ceiling. This difference is visible even though the forced collection experiment did not reproduce it.

`ruby tmp/round4/gate-table.rb lower` gives median elapsed ms / CPU ms / peak RSS bytes / resolution p95 µs.

| Client | Packages | Control 1 | Candidate 1 | Control 2 | Candidate 2 | Limit |
| --- | ---: | --- | --- | --- | --- | --- |
| rust | 1 | 6.42 / 6.41 / 7880704 / 139.33 | 5.53 / 5.53 / 4243456 / 121.92 | 5.06 / 5.03 / 7864320 / 94.88 | 5.32 / 5.3 / 4210688 / 116.92 | 3 / 3 / 4371252 / 114 |
| rust | 10 | 45.52 / 45.33 / 8273920 / 991.12 | 40.78 / 40.12 / 4718592 / 916.12 | 42.06 / 41.57 / 8273920 / 929.54 | 39.15 / 38.98 / 4702208 / 946.42 | 13 / 13 / 5143757 / 807 |
| rust | 100 | 454.05 / 447.86 / 10928128 / 10199.21 | 428.52 / 415.63 / 7864320 / 9400.33 | 450.08 / 406.53 / 11042816 / 11040.38 | 404.87 / 403.05 / 7651328 / 7552.62 | none |
| ruby | 1 | 37.21 / 37.04 / 37552128 / 686.79 | 22.44 / 22.34 / 33734656 / 474.54 | 35.26 / 35.19 / 37076992 / 540.71 | 24.78 / 24.63 / 33570816 / 838.5 | 16 / 16 / 37513626 / 2038 |
| ruby | 10 | 251.5 / 246.4 / 38928384 / 2875.29 | 138.71 / 137.16 / 35438592 / 2534.29 | 244.14 / 240.63 / 37601280 / 2855.79 | 148.29 / 146.31 / 35192832 / 2948.08 | 84 / 84 / 38097716 / 4672 |
| ruby | 100 | 2521.27 / 2427.89 / 41451520 / 33236.92 | 1427.18 / 1354.95 / 40353792 / 33640.08 | 2316.45 / 2286.36 / 41418752 / 25545.83 | 1300.34 / 1295.39 / 40583168 / 23579.08 | none |
| npm | 1 | 28.51 / 47.42 / 71073792 / 733.0 | 21.53 / 32.99 / 70828032 / 577.42 | 28.27 / 47.09 / 71270400 / 800.29 | 19.54 / 31.41 / 70844416 / 447.46 | 17 / 30 / 81791386 / 1320 |
| npm | 10 | 119.73 / 187.58 / 74973184 / 2355.5 | 91.18 / 146.5 / 80314368 / 1882.75 | 120.55 / 194.21 / 75137024 / 2117.46 | 86.42 / 141.37 / 80363520 / 1683.58 | 42 / 71 / 87801856 / 3039 |
| npm | 100 | 1043.88 / 1245.88 / 110624768 / 20106.63 | 681.12 / 951.03 / 111558656 / 13239.21 | 856.63 / 1100.38 / 111263744 / 16379.38 | 636.34 / 896.42 / 111788032 / 11409.67 | none |

`bash tmp/round5/idle.sh` watched another 60 seconds after the last comparison. Idle samples ranged from 15% to 73%. There was no ten-second window averaging 80%, so it did not start a further series. An idle-runner result remains unavailable. No limit was changed.

## Next

1. A1 and A10 still block release. On the available Mac, repeat the full comparisons during a sustained idle interval. Keep the 50 measured iterations and the existing budgets. Compare all three implementations with their controls. Require two complete passing candidate runs. The isolated lock phase cannot decide release.
2. A2. Track both full Rust RSS limits on every repeat, especially the small margin at one package. Verify the delay flags in both architectures of the macOS universal release on a matching build. Keep `PRAY_PRESSURE_SAMPLES=5 ruby usr/scripts/compat-trust-profile.rb` separate and compare first successful HTTPS use and repeated requests with the refusal case before making any claim about transfer costs.
3. A3 and A4. Measure a single directory-based open and read strategy against the 15 Unix calls per package. Test duplicates, source redirects, replacement during the read and edits between resolutions before considering reuse. Check Rust wall time and CPU time across the complete load. For Ruby compare loaded ordinary, long and invalid inputs with unchanged installs. For Node separate parser and path allocations at ten packages, then compare the retained heap and full process peak. Reject changes that alter output or diagnostics.
4. A5–A8 pass locally. Repeat all sizes, packed installs and frozen checks after each change. The gem and npm file count have zero margin. A9 remains blocked pending a native Windows run, including open handles and directory junctions, and the three [failed scenarios](https://github.com/kiskolabs/pray/actions/runs/50610092856) on matching source. No remote workflow was started. Keep tagging and publishing separate.
5. B4. Measure large PAX path values and GNU long names, real volume and inode exhaustion, simultaneous extractions and peak use on runtimes that retain the expanded archive. Preserve exact-limit acceptance, sparse rejection and cleanup. Account for transfer and child processes separately.
6. B5 and B6. Test replacement of the parent during the rename itself, writes after the final metadata check and recovery on a filesystem without hard links. Preserve both copies on uncertainty. Keep strict position findings under B9 and shared npm builds serial under E6. Retain the remaining priorities and conditional work in the [review](../reviews/20261221081037_backlog-review-before-1-31-0.md#next).

## Source

- [Earlier controls and recovery procedure](20261221104138_release-controls-and-archive-recovery.md)
- [Release checklist](20261220212326_prepare-1-31-0-release.md) and [limits](../../scripts/pressure-ceilings.json)
- [macOS build selection](../../crates/pray-cli/build.rs), [trust regression](../../crates/pray-cli/tests/platform_trust.rs) and [separate network measurement](../../usr/scripts/compat-trust-profile.rb)
- [Ruby reader](../../rubygems/pray-cli/lib/pray/tar_validation.rb), [Node reader](../../npmjs/pray-core/src/archive/tar.ts) and [Rust replacement](../../crates/pray-core/src/package_output.rs)
