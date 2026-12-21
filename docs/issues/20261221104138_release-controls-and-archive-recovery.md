# Release controls, bounded extraction and package recovery

## Participants

Andrei Makarov

## Decisions

Hold 1.31.0. Preserve certificate validation, process lifetime RSS limits and the full 50-iteration workload. Keep phase timers, short runs and isolated lock results diagnostic. Keep builds sharing an npm output directory serial. Publication is a separate decision.

## Effects

### Archive extraction (B4)

The [shared specimens](../../testdata/shared/archives/sparse.json) include old GNU, PAX 0.1 and PAX 1.0 encodings. Python tarfile reconstructed the same 1,024 bytes from each, with `abc` followed by 1,021 zeros. Before repair all three clients accepted sparse PAX input. Ruby also raised an internal exception for a PAX record shorter than its length field. Node accepted a global sparse declaration. The readers reject sparse entries and the two ports validate local and global PAX record boundaries. Git global paths do not override member names.

- `cargo test --locked -p pray-core --lib package_archive::` went from a failure to 9 passes.
- In the gem, `bundle exec rspec spec/pray/archive_spec.rb` went from one sparse failure to 17 passes, then from one PAX failure to 18 passes.
- In npm core, `../node_modules/.bin/tsc -p tsconfig.test.json && node --test dist-test/archive/praypkg.test.js` went from one sparse failure to 7 passes, then from one PAX failure to 8 passes in an isolated copy.

Ruby copies the decompressed stream to a private temporary file. Node uses a private file when the Unix shell and byte limiter are available. Both stop at 64 MiB plus one byte and require a successful decompressor exit before extraction. Node on Windows, Bun, Deno and hosts without those utilities keep the bounded memory path. Large PAX metadata and the compressed input can still consume memory. A valid compressed stream with invalid later tar members can leave earlier files in the caller's staging area.

Local `python3 tmp/round3/memory.py` ran three fresh processes per client and case in rotating order with `/usr/bin/time -l`. Median process RSS and maximum observed scratch file length are bytes. Polling at approximately 1 ms can miss a short-lived maximum. Scratch excludes output and transfer. RSS excludes concurrent child memory. The initial and final builds used identical local input bytes. Transfer was outside this test.

| Case | Ruby before → after | Node before → after | Output | Scratch up to |
| --- | ---: | ---: | ---: | ---: |
| Small | 31,260,672 → 31,162,368 | 53,329,920 → 53,100,544 | 3 | 2,048 |
| 32 + 24 MiB members | 187,219,968 → 31,408,128 | 185,679,872 → 53,444,608 | 58,720,256 | 58,722,304 |
| Exact limit with padding | 145,620,992 → 31,244,288 | 205,275,136 → 53,002,240 | 3 | 67,108,864 |
| One byte over | 140,312,576 → 31,031,296 | 204,832,768 → 53,559,296 | 0 | 67,108,865 |
| Corrupt suffix | 145,408,000 → 31,145,984 | 205,373,440 → 53,215,232 | 0 | 67,108,864 |
| Two full frames | 152,289,280 → 31,064,064 | 204,570,624 → 53,313,536 | 0 | 67,108,865 |

All successful outputs matched byte for byte. All runs left the private temporary root empty. `python3 tmp/round3/buffers.py` tried six chunk sizes from 8 to 1,024 KiB with allocation or reuse, five fresh processes each. Reuse at 256 KiB gave the lowest median peak of those twelve trials. The 1,024 KiB variant completed faster in isolation. Chose 256 KiB for the measured memory benefit. The final implementation shares one buffer across regular members of a file-backed archive. `node tmp/round3/runtime.mjs`, `bun tmp/round3/runtime.mjs` and `deno run --frozen --cached-only --node-modules-dir=auto --allow-all runtime.mjs` in the clean core workspace for Deno accepted a regular file and rejected all three sparse specimens and a corrupt suffix. The first Deno attempt outside the workspace could not resolve semver.

### Replacement and recovery (B5 and B6)

`cargo test --locked -p pray-core --lib package_output::` initially exposed two collisions in the test helper. After including the test thread in the temporary name, three tests failed and three passed. A change inside the old directory could disappear, a different parent could receive the output and have its files removed, and a retry could overlook a displaced directory. All seven now pass including a separate failed restoration case.

Rust checks the parent and staging identities before and after preparation and before cleanup. It compares metadata for nested entries, refusing links and unexpected types. The staging name reserves one destination at a time. When the destination has been displaced, a failed publication attempts to restore it only if the destination is still absent. A conflicting object and the backup both survive the tested refusal.

For a busy or interrupted output, stop other writers and inspect the reported staging directory and the destination together. Keep an independent copy of both before changing anything. When the destination is absent and `previous` is the verified original, move it back to the exact destination. If both exist, reconcile local edits first. Move the remaining stage aside only after checking the restored output. Retry from the same pin. Never assume that `next` was completely written. Preexisting randomly named stages require manual inspection separately.

The interruption test reconstructs the gap after the first rename and unwinds. The link refusal uses a directory as the source on Unix. Neither simulates a power failure or proves behavior on every filesystem. Checks by pathname still have a race after the final check. Metadata comparisons can miss edits, particularly where identity uses creation time. No claim of atomic directory exchange, process-kill recovery, or full protection against open handles.

### Resolution and startup (A1–A4, A10)

Local arm64 macOS 27.2.1, 14 logical CPUs, Rust 1.99.1, Ruby 4.0.7, Node 22.14.0, npm 10.9.2, zstd 1.5.7. The uncommitted candidate is based on `4cd45dc`. The control uses the [historical export](20261221094108_package-integrity-and-pressure-controls.md#compatibility-measurement-design) from `b60ac53` with the current measurement scripts and existing limits. Installed dependencies and compiler outputs were warm. The [original short ladder](20261106152100_pressure-optimize-iterations.md) used 15 iterations and one process per load. Its record leaves runner calibration open.

- `ruby tmp/round3/calls.rb` measured changes to the macOS task Unix syscall counter across 100 warmed operations in three runs of an optimized probe using the Rust path functions. The empty control was zero and 100 metadata queries counted 100 calls. Discovery counted 400 calls in the two-entry directory and 900 with 1,026 entries. Validated specification reads counted 500 in both and nested file reads counted 600 in both. These are aggregate counts, without syscall names or per-call timings.
- `python3 tmp/round3/profile.py` alternated five fresh processes per client and revision. Ruby parsed each already loaded specification 200 times after five warmups. Median CPU microseconds per parse for control → candidate were 64.17 → 44.92 for 197 bytes, 5,859.55 → 1,222.69 for a 32,985-byte specification with a long summary, and 5,761.23 → 1,215.45 for the same specification without the closing line. Unchanged installation of the compose-fragment fixture took 261.67 → 260.55 ms median elapsed including startup. Lock and rendered bytes stayed unchanged. The installation difference is too small to infer an improvement.
- In the same script `node --expose-gc` ran two batches of 55 resolutions at ten packages. After forced collection, both versions reported 131,470 bytes of array buffers initially, then 139,662 after each batch. Final median heap used was 9,305,656 → 9,845,080 bytes. Final RSS was 78,135,296 → 79,134,720. The additional retained array buffers did not grow between batches. These measurements do not establish the reason for the RSS difference.

### Full workload on the available Mac

The operator confirmed no other machine is available. The comparison targets this Mac with ordinary OS trust validation enabled, all three clients, five independent processes per load, five warmups and 50 measured iterations for each phase. No network transfer is part of the gate. The source fingerprint after the additional Windows test was `bb7c4508eb34ba4e437b8b608df2fb30e61b0ccca4e51f302e6d7936ef4560ee`. The local `ruby tmp/round3/fingerprint.rb` hashed each sorted path, NUL and binary SHA-256 of contents across the 1,337 listed paths from `git ls-files --cached --others --exclude-standard -- Cargo.toml Cargo.lock crates rubygems npmjs scripts usr/scripts testdata fixtures .github/workflows`, skipping absent files. This is a working copy observation, without a new commit.

`cargo build --release --locked -p pray-bench --example compat_bench` passed. `bash tmp/round3/start.sh` alternated five early RSS readings before fixture construction. Medians were 6,127,616 bytes for the control and 6,176,768 for the candidate. Even the control exceeded the 1- and 10-package limits of 4,371,252 and 5,143,757 bytes before reading a package.

`bash tmp/round3/gates.sh incoming` and `bash tmp/round3/gates.sh final` each ran `ruby scripts/pressure-bench.rb --self-test` then alternated the historical clients via `PRAY_PRESSURE_SAMPLES=5 ruby scripts/pressure-bench.rb --gate --json` with the candidate via `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` twice. The earlier series exceeded 15, 15, 16 and 15 limits. The second series followed the tests. The standalone lock operation had no role in the decision.

`ruby tmp/round3/summary.rb` compared all eight results using the pressure harness and checked package counts, byte lengths, SHA-256, warmups and iteration counts per sample. All matched. `/usr/sbin/iostat -C -w 1 -c 155` sampled approximately 53%, 56%, 65% and 55% mean CPU idle time in the second series including the benchmark. One-minute load averages ranged from 10.45 to 17.31 at run boundaries. Other work was visible on this Mac, so these results cannot establish idle performance.

The control returned 1 and make returned 2 in each pair. The four runs in the second series failed 16, 15, 15 and 16 checks. All four exceeded wall and CPU time at both gated loads for every client, both Rust RSS limits and the Rust ten-package resolution p95. Rust one-package p95 also exceeded its limit in control 1 and candidate 2. At ten packages Node peak RSS rose relative to control by 2,228,224 and 2,785,280 bytes in the two pairs. Both values remained under the budget. The higher RSS therefore repeated even though the retained buffer counts matched.

Each cell gives median wall ms / CPU ms / peak RSS bytes / resolution p95 µs. The timing columns cover the whole operation loop except for the p95 column.

| Client | Packages | Control 1 | Candidate 1 | Control 2 | Candidate 2 | Limit |
| --- | ---: | --- | --- | --- | --- | --- |
| rust | 1 | 5.64 / 5.62 / 7897088 / 125.67 | 5.89 / 5.88 / 8175616 / 110.75 | 5.06 / 5.05 / 7897088 / 100.96 | 6.35 / 6.22 / 8175616 / 118.12 | 3 / 3 / 4371252 / 114 |
| rust | 10 | 40.97 / 40.72 / 8323072 / 1049.67 | 44.31 / 44.18 / 8601600 / 999.71 | 38.7 / 38.62 / 8306688 / 860.79 | 40.41 / 40.24 / 8601600 / 994.75 | 13 / 13 / 5143757 / 807 |
| rust | 100 | 405.96 / 404.09 / 10928128 / 8033.08 | 431.27 / 428.98 / 11534336 / 8263.75 | 399.27 / 396.22 / 10977280 / 8126.96 | 422.28 / 421.06 / 11796480 / 9582.88 | none |
| ruby | 1 | 34.91 / 34.83 / 37322752 / 549.0 | 22.68 / 22.64 / 33767424 / 752.42 | 33.92 / 33.59 / 37404672 / 511.25 | 25.09 / 24.91 / 33587200 / 1000.83 | 16 / 16 / 37513626 / 2038 |
| ruby | 10 | 237.19 / 236.14 / 37666816 / 2716.38 | 142.25 / 141.57 / 35389440 / 2487.33 | 240.68 / 239.09 / 37814272 / 2814.12 | 138.37 / 137.84 / 35225600 / 2549.58 | 84 / 84 / 38097716 / 4672 |
| ruby | 100 | 2318.87 / 2309.06 / 41287680 / 25381.96 | 1364.02 / 1353.47 / 41304064 / 24056.75 | 2324.61 / 2302.9 / 41402368 / 24840.29 | 1389.25 / 1370.61 / 40370176 / 24427.0 | none |
| npm | 1 | 26.61 / 44.58 / 71122944 / 720.33 | 19.89 / 30.73 / 70811648 / 430.08 | 26.64 / 44.4 / 71155712 / 672.54 | 19.74 / 30.56 / 70664192 / 472.63 | 17 / 30 / 81791386 / 1320 |
| npm | 10 | 107.51 / 170.41 / 75071488 / 2105.29 | 88.93 / 141.13 / 77299712 / 1745.71 | 111.09 / 175.28 / 74989568 / 2063.71 | 88.09 / 142.93 / 77774848 / 1911.5 | 42 / 71 / 87801856 / 3039 |
| npm | 100 | 856.57 / 1106.4 / 110919680 / 17314.79 | 662.52 / 927.77 / 111607808 / 11529.96 | 825.16 / 1060.89 / 110379008 / 14072.83 | 658.81 / 927.2 / 111607808 / 11711.33 | none |

### Repeat with the Mac mostly idle

After the other tests and profiling ended, `ruby tmp/round3/quiet.rb` observed 83–90% idle CPU over ten one-second samples, averaging 86.9%. This was a scheduling observation only. `bash tmp/round3/gates.sh quiet` repeated the two complete pairs with unchanged settings, versions and limits. `/usr/sbin/iostat -C -w 1 -c 105` sampled available capacity during those runs, starting partway through the first control. No competing build or test was started during this series.

Mean idle CPU in the sampled intervals was approximately 77%, 79%, 81% and 76%. `ruby tmp/round3/summary-all.rb` verified matching workloads and digests for all twelve runs. `bash tmp/round3/repeat-start.sh` repeated the five pairs with the same startup binaries after the last gate. Both pre-fixture medians were unchanged.

The four full runs exceeded **16, 13, 15 and 13 limits**. Both candidate runs passed every resolution p95 limit, including Rust at ten packages (715.04 and 704.42 µs against 807). All four runs exceeded the same thirteen limits. All three clients exceeded elapsed time at both loads. Rust and Ruby exceeded CPU time at both loads, Node at ten. Rust exceeded both RSS limits. The control additionally missed Ruby ten-package RSS and Node one-package CPU twice and Rust one-package resolution p95 once. Node ten-package RSS remained higher in the candidate in both pairs, still within budget. The short historical run cannot resolve the failures of the full workload.

Cells use the same wall ms / CPU ms / peak RSS bytes / resolution p95 µs order.

| Client | Packages | Control 1 | Candidate 1 | Control 2 | Candidate 2 | Limit |
| --- | ---: | --- | --- | --- | --- | --- |
| rust | 1 | 5.22 / 5.22 / 7897088 / 117.25 | 4.63 / 4.63 / 8142848 / 84.42 | 4.89 / 4.88 / 7880704 / 86.25 | 4.69 / 4.68 / 8110080 / 82.71 | 3 / 3 / 4371252 / 114 |
| rust | 10 | 37.55 / 37.49 / 8306688 / 793.42 | 36.85 / 36.82 / 8601600 / 715.04 | 36.12 / 36.09 / 8306688 / 664.04 | 35.88 / 35.86 / 8601600 / 704.42 | 13 / 13 / 5143757 / 807 |
| rust | 100 | 385.15 / 380.7 / 10895360 / 7896.62 | 342.66 / 342.01 / 11223040 / 6488.92 | 364.34 / 363.59 / 10747904 / 7128.08 | 378.06 / 377.38 / 11452416 / 7920.71 | none |
| ruby | 1 | 34.22 / 33.88 / 37093376 / 514.58 | 21.05 / 21.04 / 33357824 / 421.38 | 33.2 / 33.18 / 37076992 / 443.12 | 23.26 / 23.19 / 33652736 / 544.62 | 16 / 16 / 37513626 / 2038 |
| ruby | 10 | 240.14 / 238.26 / 38780928 / 2608.08 | 129.96 / 129.81 / 35454976 / 2309.5 | 220.12 / 219.93 / 38666240 / 2401.92 | 129.51 / 129.34 / 35160064 / 2359.08 | 84 / 84 / 38097716 / 4672 |
| ruby | 100 | 2248.11 / 2242.7 / 41238528 / 23256.38 | 1242.09 / 1239.8 / 40878080 / 21948.79 | 2088.77 / 2085.96 / 41238528 / 21355.62 | 1283.39 / 1264.17 / 39944192 / 23219.33 | none |
| npm | 1 | 26.78 / 45.21 / 71057408 / 665.13 | 17.26 / 27.41 / 70615040 / 330.63 | 24.37 / 41.39 / 71008256 / 567.33 | 17.85 / 28.57 / 70631424 / 396.71 | 17 / 30 / 81791386 / 1320 |
| npm | 10 | 106.37 / 169.25 / 74842112 / 1883.75 | 79.76 / 128.83 / 76464128 / 1442.13 | 100.0 / 160.31 / 74956800 / 1764.67 | 81.89 / 131.2 / 80576512 / 1443.04 | 42 / 71 / 87801856 / 3039 |
| npm | 100 | 778.35 / 1007.62 / 110526464 / 13512.08 | 585.12 / 834.86 / 111443968 / 10205.71 | 783.26 / 1017.33 / 111427584 / 13780.25 | 606.32 / 867.64 / 111378432 / 10921.04 | none |

### Repeated reads and parsing

`ruby usr/scripts/compat-resolution-profile.rb tmp/round3/final/candidate1.json` passed the workload, timing boundary and output checks across 90 resolution observations and 90 startup observations. `ruby tmp/round3/analyze.rb` summarized the independent intervals below. Each row is the median accumulated milliseconds per instrumented process over 55 resolutions, including warmups. Each client performed 55, 550 and 5,500 specification reads and as many parses at the respective loads. Timed sections are diagnostic, with probe overhead.

| Client | Packages | Discovery | Spec reads | Spec parsing | Declared files |
| --- | ---: | ---: | ---: | ---: | ---: |
| Rust | 1 | 1.023 | 0.812 | 0.145 | 0.985 |
| Rust | 10 | 9.465 | 7.914 | 1.297 | 9.744 |
| Rust | 100 | 99.021 | 89.655 | 14.554 | 107.552 |
| Ruby | 1 | 1.737 | 1.413 | 3.573 | 1.688 |
| Ruby | 10 | 17.078 | 15.174 | 24.633 | 18.040 |
| Ruby | 100 | 185.527 | 155.350 | 238.342 | 193.368 |
| Node | 1 | 1.433 | 1.444 | 2.922 | 2.069 |
| Node | 10 | 11.772 | 11.199 | 11.322 | 15.025 |
| Node | 100 | 108.389 | 100.579 | 64.690 | 135.334 |

`otool -L target/release/examples/compat_bench`, `cargo tree --locked --offline -p pray-bench -i security-framework` and `cargo tree --locked --offline -p pray-bench -i core-foundation` identified both frameworks through reqwest and rustls-platform-verifier. Median startup bytes over 15 observations each were 1,900,544 for the plain probe, 5,373,952 with CoreFoundation, 5,816,320 with Security, 5,799,936 with both, 6,160,384 for the instrumented harness and 6,176,768 for the original candidate harness. The framework costs overlap. Either single framework alone exceeded both current budgets in this experiment. Removing all parsing cost would still leave the startup overrun.

### Package and compatibility checks (A5–A9, B9, E6)

- `make size-check` passed twice. The release executable was 9,141,296 / 9,500,000 bytes. The gem was 147,456 / 147,456 bytes. npm core was 154,932 / 163,840 compressed bytes, 471,340 / 700,000 unpacked bytes and 400 / 400 entries. Keep checking both zero-margin figures on each change.
- `bash tmp/round3/packs.sh` built the gem and both npm archives. All 378 prior distribution paths remained. Five public imports worked and the three analysis reports matched. A direct offline npm install lacked cached semver metadata. `bash tmp/round3/install.sh` used the workspace lock entries for both runtime dependencies, then `npm ci --offline --ignore-scripts --no-fund --no-audit` and `npm install --offline --ignore-scripts --no-fund --no-audit ../pray-{core,cli}-1.31.0.tgz` succeeded in a clean consumer. The gem installation initially lacked base64. `bash tmp/round3/gem-install.sh` installed the cached locked base64 and perfect_toml gems first, then used `gem install --local --no-document` with an isolated gem home. The installed CLIs reported 1.31.0 and their parsed analysis reports matched Rust.
- `bash tmp/round3/frozen.sh` repeated the isolated workspace install with examples, testdata and fixtures. In that npm workspace, `npm ci --ignore-scripts --no-audit --no-fund --offline`, `npm -w pray-core run test:deno`, `npm -w pray-cli run test:deno`, `npm -w pray-core run test:bun` and `npm -w pray-cli run test:bun` passed in order. Both `cmp npmjs/deno.lock tmp/round3/clean/npmjs/deno.lock` and `cmp npmjs/package-lock.json tmp/round3/clean/npmjs/package-lock.json` passed.
- `cargo test --workspace --locked --no-fail-fast` passed 776 top-level tests with 12 normally ignored before the added Windows home case. Counting only the final summary per test executable also excludes the no-home child process with zero filtered tests. `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings`, `git diff --check`, `ruby -ryaml -e 'YAML.parse_file(".github/workflows/ci.yml")'` and `make loc-check` passed. The line check reported 232 warnings.
- In the gem, `bundle exec rspec` passed 563 examples. After simplifying the rescue clause and separating PAX record parsing, `bundle exec rubocop --cache false` passed for 271 files. `bundle exec polyrun --suite properties property run --seed 1 --shrink` passed 550 cases.
- `npm --prefix npmjs/pray-core test` first ran the new PAX regression against the old reader. After repair and formatting, that command passed 313 tests and `npm --prefix npmjs/pray-cli test` passed 101. `npm --prefix npmjs/pray-core run lint`, `npm --prefix npmjs/pray-cli run lint`, `npm --prefix npmjs/pray-core run test:workers-parse` and `npm --prefix npmjs/pray-cli run test:workers-parse` passed. In core, `../node_modules/.bin/tsc --noEmit --ignoreConfig --strict --module nodenext --target ES2022 --types node $(find dist -name '*.d.ts')` passed.
- `python3 tmp/round3/mixed.py` checked a valid PAX path with a 130-character basename and 1 MiB of seeded binary data. Both ports recovered the exact bytes with an empty scratch root. `ruby tmp/round2/span-matrix.rb` confirmed strict position drift for a physical line change, checksum agreement on CRLF and rejection of edited text or an extra space across all clients.
- `cargo build --locked -p pray-cli && ruby usr/scripts/lock-matrix.rb registry-distribution tarball-package git-distribution inputs provisioned compose-fragment` passed 18 combinations including frozen, locked and strict verification. `PRAY_NO_VERSION_CHECK=1 target/release/pray drift` first failed when sandbox permissions denied a Git cache lock. The rerun exited 0 with cache access. `ruby usr/scripts/review-checks.rb` passed the destination review.
- `gh api 'repos/kiskolabs/pray/actions/runners' --jq '.total_count'` and `gh api 'repos/kiskolabs/pray/actions/runs?head_sha='$(git rev-parse HEAD) --jq '.total_count'` each returned zero. These observations cannot rule out hosted infrastructure. `rustup target list --installed` showed only the local Apple target. No remote run includes this worktree.
- `ruby scripts/check-write-recovery.rb` passed 25 cases including interruption and edits across clients. `ruby usr/scripts/lock-matrix.rb recovery preview nested redirected provision-link damaged invalid unchanged markers` passed 27 further checks.
- The [old CI failures](https://github.com/kiskolabs/pray/actions/runs/50610092856) precede the managed input refresh in `03e2457` and home lookup fix in `1677202`. Added the profile fallback and missing-home suites to the Windows job. A new child-process test checks both Windows home components together and rejects incomplete pairs without consulting the operator's profile. `cargo test --locked -p pray-core --test client_trust --test resolve_without_home --test locked_dest --test provisioned_dest` passed all 20 top-level checks on macOS. Repeated formatting, Clippy, YAML parsing, diff and line checks after this test-only change.
- `cargo test --locked -p pray-cli --no-default-features --bin pray` passed 32 tests. `cargo test --locked -p pray-core --lib --test git_source_fetch_bytes -- --ignored --test-threads=1` passed both tests. `cargo test --locked -p pray-bench -- --ignored --test-threads=1 --nocapture` passed ten scaling tests with a two-pass to one-pass update ratio of 1.99. `cargo test --locked --release -p pray-core --lib shared_dependency_four_parents_match_exhaustive_assignments -- --ignored --nocapture` found all 152,128 feasible assignments across 1,048,576 combinations with at most 112 lookups.

## Next

1. A1, A2 and A10 block release. The operator confirmed this Mac is the only available runner. Retain the current budgets for the entire three-client workload, with 1 and 10 packages gated and 100 reported. Require two complete passing runs. Do not write new limits from a failing control. First test whether the same trust behavior can stay available while avoiding framework startup on local paths, including regressions for valid, untrusted and expired certificates. If that cannot meet the existing process limit, bring measured minimums to the release owner before any change to the supported runner or workload.
2. A3 and A4. Measure directory enumeration sensitivity to the number of unrelated files. Preserve duplicate-specification errors, source confinement and detection of changes. For Node, compare allocation samples for identical ten-package batches with heap, external memory and RSS side by side. Keep the two parse/read counters separate and verify output after every change.
3. A5–A8 are within local limits. Recheck packed installs, both frozen locks and every size after changes. A9 remains blocked on a matching native Windows job and the three [failed scenarios](https://github.com/kiskolabs/pray/actions/runs/50610092856) on the same revision. Exercise actual Windows junctions, open handles and restoration. Recheck all ten scaling cases and both ignored core tests separately. Keep publishing and tagging separate.
4. B4. Measure disk-full refusal and cleanup, large PAX metadata and the bounded memory fallback under pressure. Account separately for compressed transfer, child process memory and simultaneous extractions. Preserve exact-limit acceptance.
5. B5 and B6. Test a real process exit at each rename boundary, an unsupported hard-link filesystem, a held-open writer after the last check, and directory replacement during the operation itself. Compare recovery with the manual procedure above before changing the replacement protocol. Keep strict position findings under B9 and serial npm builds under E6. Retain the remaining priorities and conditional work in the [review](../reviews/20261221081037_backlog-review-before-1-31-0.md#next).

## Source

- [Earlier checks and controls](20261221094108_package-integrity-and-pressure-controls.md)
- [Release checklist](20261220212326_prepare-1-31-0-release.md)
- [Pressure limits](../../scripts/pressure-ceilings.json) and [resolution profiler](../../usr/scripts/compat-resolution-profile.rb)
- [Package output](../../crates/pray-core/src/package_output.rs) and [recovery tests](../../crates/pray-core/src/package_output_tests.rs)
- [Windows test selection](../../.github/workflows/ci.yml)
