# Linux package reads and storage failures during extraction

## Participants

Andrei Makarov

## Decisions

Keep the existing release limits, 50 measured iterations after five warmups, certificate checks and two required passing full comparisons on the available Mac. Startup, network and phase measurements have separate purposes. None clears a failed full run. Use a disposable local Linux guest for the descriptor walk because macOS cannot exercise Linux directory descriptors opened with `O_PATH`.

## Effects

### Linux verification

The starting tree on `96e1a21` matched the [previously tested fingerprint](20261221125500_specification-aliases-and-release-comparisons.md). The Rust files stayed unchanged. `bash tmp/round9/stdlib.sh` verified the Rust 1.99.1 Linux standard library against the installed toolchain manifest. `bash tmp/round9/build-linux.sh` and `bash tmp/round9/vm.sh` first ran the four reader tests in isolation.

`bash tmp/round9/cross.sh` built the actual library and integration tests with `cargo test --locked --offline -j 4 --target aarch64-unknown-linux-musl -p pray-core --lib --test source_symlink --no-run`. The temporary C compiler wrapper translated Cargo's target spelling for Zig 0.15.2. The initial link required a sanitizer runtime absent from the Rust sysroot. The successful test build used `CFLAGS_aarch64_unknown_linux_musl=-fno-sanitize=undefined` for the C dependencies. No release flags or dependencies changed.

`bash tmp/round9/vmcore.sh` ran the test executables on a local ARM64 Linux guest with its own filesystem and no shared project mount. The six integration tests passed with `--test-threads=1`. The library passed 199 tests with `--test-threads=2`, including all four reader tests. The exhaustive four-parent catalog test is ignored in the default build. This covers case-sensitive names, intermediate links, missing ancestors, hard links and a directory replaced then restored during resolution. It does not cover the Windows implementation or a full Linux release build. The guest was shut down and removed.

### Archive extraction

`bash tmp/round9/focused.sh` ran `../node_modules/.bin/tsc -p tsconfig.test.json` and `node --test dist-test/archive/praypkg.test.js` in `npmjs/pray-core`. With a missing temporary directory and then a file size limit, the library returned an unclassified system error followed by an I/O error. Nine tests passed and the new case failed. The Unix disk-backed Node reader now maps thrown system call errors to the public I/O category. Existing archive errors propagate unchanged. The same command passed all ten tests after the fix.

The disposable storage probes used local compressed input, no transfer, a pre-existing destination file and a different scratch volume. Each checked that the original file survived, that a refusal added no destination bytes and that scratch contents returned to their initial state.

- `bash tmp/round9/disk.sh` used a 160 MiB case-sensitive APFS image. Ruby and Node both accepted a valid archive padded to exactly 67,108,864 decompressed bytes and wrote three bytes each. Peak process RSS was 30,818,304 and 53,493,760 bytes respectively. Scratch sampling at 1 ms intervals observed at most 67,108,864 bytes across both processes. Launching both together did not prove simultaneous peak use.
- With 16,322,560 bytes free, both readers returned I/O errors for the exact-limit archive and for 56 MiB of payload, individually and in paired launches. Across eight failures the largest observed scratch total was 12,496,896 bytes. Maximum observed process RSS was 31,211,520 bytes for Ruby and 53,411,840 for Node. Both extracted the small three-byte input after space was restored.
- `bash tmp/round9/table.sh` used a 64 MiB FAT16 image. The first two probe attempts stopped on errors in the local test driver. The corrected probe filled the root directory until creation returned `ENOSPC` while 66,263,040 bytes were free. Both clients succeeded before exhaustion, returned I/O errors during exhaustion and succeeded after freeing 24 test names. This exercises an exhausted directory table. An exhausted Unix inode pool remains a distinct case. All test images were detached and removed.

A synchronized repeat with `bash tmp/round9/paired.sh` held each real decompressor open after it finished writing. Both files reached 67,108,864 bytes at once, totaling 134,217,728 bytes before either client extracted a file. With reduced free space, Node reached the limit and Ruby stopped at 29,261,824 bytes. Node extracted three bytes and Ruby reported an I/O error with zero new output. Neither damaged the existing destination file or left scratch data. After space was restored, both full-size scratch files coexisted again and both extractions succeeded. Which client finishes first depends on scheduling.

### Resolution measurements

`ruby tmp/round9/phased.rb original` and `ruby tmp/round9/phased.rb leaf` used disposable Rust reader copies. `ruby tmp/round9/phases.rb tmp/round9/original.log` and the same command with `leaf.log` summarized ten alternating time and kernel count batches. Each covered 55 passes over ten packages. Counts are aggregate Unix calls per visit. Times are median milliseconds for 550 visits.

| File | Open | Metadata | Read through EOF | Close | Calls |
| --- | ---: | ---: | ---: | ---: | ---: |
| Specification | 5.528 | 0.237 | 0.560 | 0.188 | 5 |
| Export | 5.396 | 0.202 | 0.522 | 0.177 | 5 |

Opening and initializing the directory took 8.134 ms with six calls per package. The complete reader used 20 calls per package. The alternate probe used `O_NOFOLLOW` for a single leaf and retained `O_NOFOLLOW_ANY` for nested files. Specification opens took 5.690 ms and the call count stayed unchanged. No flag change was justified. The [separate read and parse measurements](20261221125500_specification-aliases-and-release-comparisons.md#validation-on-the-edited-working-tree) count one of each per package per resolution. The new intervals exclude parsing.

`python3 tmp/round9/phases.py` alternated ten paired Node processes for each of two operations on the same ten-package fixture. Each process first resolved and rendered once. The path probe then validated directories, discovered the specification and checked the bytes of both files on 550 visits. The parser probe parsed the same 550 in-memory specifications and checked package and file identities. Both used the same exported operations on the historical and installed current libraries.

| Probe | Median minor collections, control / candidate | Median young generation capacity, bytes | Median final RSS, bytes |
| --- | ---: | ---: | ---: |
| Paths and files | 3 / 3 | 8,388,608 / 8,388,608 | 73,564,160 / 74,571,776 |
| Specification parsing | 3 / 3 | 8,388,608 / 16,777,216 | 74,940,416 / 76,251,136 |

Young generation capacity reached 16 MiB in six of ten candidate parser runs and three of ten candidate path runs. All 20 control runs ended at 8 MiB. Neither probe had positive median growth in live array buffer bytes. These observations do not establish which allocation triggered the growth or how much memory survived a full collection.

`ruby tmp/round9/outside.rb` repeated both Rust probes outside the sandbox in ten alternating pairs, each with ten batches per variant. Both variants still took 20 kernel calls per visit. Median total reader times were 24.226 and 24.125 ms respectively. The original directory initialization and the two file opens together accounted for 18.83–20.85 ms across pair medians. That exceeds the 13 ms budget for the entire ten-package run even before parsing, rendering and lock serialization. Instrumentation and scheduling affect these diagnostics. Only complete uninstrumented comparisons decide release readiness.

`bash tmp/round9/fs.sh` rotated three temporary directories of equal path length over ten rounds. Each round ran all three compatibility programs with ten packages and checked input size, output size and output digest against the first full candidate run. The same instrumented Rust reader ran separately in each directory. It made 20 calls per package on each filesystem. Times are medians in milliseconds.

| Temporary storage | Full Rust | Full Ruby | Full Node | Rust reader alone | Directory initialization | Specification open | Export open |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Local project volume | 35.585 | 130.135 | 83.210 | 25.361 | 8.511 | 6.250 | 6.171 |
| APFS image | 31.525 | 125.530 | 80.220 | 23.218 | 7.671 | 5.640 | 5.576 |
| HFS+ image | 32.580 | 124.910 | 79.010 | 22.651 | 7.189 | 5.564 | 5.535 |

Both 160 MiB images used the same underlying disk. The measurements include the effects of the mounted images and do not isolate filesystem format. No storage choice brought any of the three median elapsed times within budget. Both images were detached and removed.

`ruby tmp/round9/base.rb` built a disposable variant that opened the project once per resolution and used descriptor-relative directory opens for all ten packages. The first attempt combined two incompatible no-follow flags and returned `EINVAL`. The corrected probe used `O_NOFOLLOW_ANY` alone for those relative opens. All package identity checks and fresh reads remained in place.

`ruby tmp/round9/parent.rb` compared ten alternating pairs of ten batches in the sandbox. Median package directory initialization fell from 8.567 to 8.103 ms per 550 visits, but opening and closing the project added two calls per resolution. Total reader time was 26.935 ms for the existing logic and 26.958 ms for the variant. Each was faster in five pairs. This does not justify a production change.

### Candidate checks

`ruby tmp/round3/fingerprint.rb` identified 1,346 paths at `67425aa57920455886b06e991b140350df20105d28e6f4d92c82f7e3a625139e` before the build and after installation. The local scripts under `tmp/round9` are disposable measurement tools.

- `npm run lint` in `npmjs/pray-core` completed with 35 informational findings and no import cycles. The initial sandbox run denied loopback sockets in three tests. `bash tmp/round9/local.sh` ran `npm -w pray-core test` and `npm -w pray-cli test` serially from `npmjs` with local test sockets. All 315 core and 101 CLI tests passed.
- `cargo build --locked --offline --release -p pray-bench --example compat_bench`, `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings` and `make loc-check` succeeded. The line check reported 233 warnings.
- `make size-check` passed. Rust used 9,141,152 of 9,500,000 bytes. The gem used all 147,456 bytes. npm used 155,077 of 163,840 packed bytes, 471,661 of 700,000 unpacked bytes and all 400 entries. The npm changes added 30 packed bytes and 96 unpacked bytes.
- `bash tmp/round9/package-check.sh` packed both npm clients and the gem, installed them offline and compared their analysis output with Rust. All agreed. In a separate copy, `npm ci --ignore-scripts --no-audit --no-fund --offline` and both workspaces' `test:deno` and `test:bun` scripts passed. Deno reported a workspace override warning. The npm and Deno lockfiles remained byte-identical.
- `bash tmp/round9/matrix.sh` ran `cargo test --locked -p pray-core --test source_symlink` with six passes, `cargo build --locked -p pray-cli` and `PRAY_NO_VERSION_CHECK=1 target/release/pray drift`. The latter two succeeded. `ruby usr/scripts/lock-matrix.rb registry-distribution tarball-package git-distribution inputs provisioned compose-fragment recovery preview` passed all 24 comparisons. `make test-release` passed 27 examples.
- `PRAY_PRESSURE_SAMPLES=5 ruby usr/scripts/compat-trust-profile.rb target/release/pray` observed five rejections of the untrusted local issuer. Median peak RSS was 16,056,320 bytes. This remains a separate network workload.

### Full comparisons

`bash tmp/round9/ready.sh` passed `ruby scripts/pressure-bench.rb --self-test`. CPU idle averaged 85% during the ten seconds before startup sampling. `bash tmp/round3/repeat-start.sh` measured 6,111,232 bytes for the control and 2,244,608 for the candidate at entry in five pairs. `ruby tmp/round9/prove.rb tmp/round9/before target/release/examples/compat_bench` checked output digests and sizes across ten alternating pairs at each load. Rust source did not change between these two builds.

`bash tmp/round9/gates.sh final` alternated `PRAY_PRESSURE_SAMPLES=5 ruby scripts/pressure-bench.rb --gate --json` on the historical control with `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` on the candidate. `ruby tmp/round9/gate-table.rb final` reports median elapsed ms, CPU ms, peak RSS bytes and resolution p95 µs, in order.

| Client | Packages | Control 1 | Candidate 1 | Control 2 | Candidate 2 | Limit |
| --- | ---: | --- | --- | --- | --- | --- |
| rust | 1 | 4.59 / 4.58 / 7897088 / 77.5 | 4.76 / 4.75 / 4227072 / 88.38 | 4.56 / 4.56 / 7880704 / 76.25 | 4.57 / 4.57 / 4210688 / 78.67 | 3 / 3 / 4371252 / 114 |
| rust | 10 | 33.81 / 33.79 / 8323072 / 657.5 | 34.27 / 34.26 / 4669440 / 757.42 | 34.46 / 34.35 / 8323072 / 694.0 | 35.18 / 34.7 / 4685824 / 697.62 | 13 / 13 / 5143757 / 807 |
| rust | 100 | 325.37 / 324.52 / 10780672 / 6045.25 | 346.3 / 344.08 / 7716864 / 6839.21 | 340.85 / 340.48 / 10747904 / 6698.46 | 357.79 / 355.57 / 7618560 / 7334.0 | none |
| ruby | 1 | 30.6 / 30.56 / 37240832 / 520.71 | 20.49 / 20.45 / 33488896 / 399.0 | 32.02 / 31.95 / 37502976 / 599.46 | 22.14 / 22.12 / 33374208 / 585.25 | 16 / 16 / 37513626 / 2038 |
| ruby | 10 | 220.62 / 220.33 / 38649856 / 2505.75 | 122.58 / 122.42 / 35192832 / 2101.71 | 226.74 / 225.45 / 38338560 / 2442.0 | 121.9 / 121.68 / 35225600 / 1993.25 | 84 / 84 / 38097716 / 4672 |
| ruby | 100 | 2097.27 / 2092.74 / 41353216 / 20830.92 | 1155.48 / 1153.33 / 40697856 / 20310.88 | 2126.73 / 2123.23 / 40992768 / 20897.54 | 1197.01 / 1193.52 / 40271872 / 20707.62 | none |
| npm | 1 | 24.86 / 42.48 / 71188480 / 672.25 | 18.32 / 28.86 / 70729728 / 343.38 | 24.61 / 41.83 / 71024640 / 650.17 | 17.96 / 28.38 / 70762496 / 336.83 | 17 / 30 / 81791386 / 1320 |
| npm | 10 | 97.11 / 158.71 / 74989568 / 1665.38 | 78.29 / 128.17 / 80461824 / 1496.54 | 99.62 / 163.81 / 75104256 / 1856.17 | 78.99 / 129.63 / 77152256 / 1489.13 | 42 / 71 / 87801856 / 3039 |
| npm | 100 | 705.65 / 939.07 / 110903296 / 11759.83 | 549.74 / 806.49 / 111624192 / 9620.83 | 743.47 / 969.79 / 110657536 / 12752.46 | 580.27 / 826.12 / 111558656 / 10337.71 | none |

`ruby tmp/round9/failures.rb` confirmed 15, 11, 15 and 11 failures. The same 11 time limits failed in every run. Each candidate passed all memory and resolution p95 limits. `ruby tmp/round9/gate-cpu.rb` measured mean CPU idle of 67.7%, 60.9%, 61.9% and 62.6% in order. `ruby tmp/round9/summary.rb` verified the workload and digests against the previous pairs. The candidate fingerprint matched before and after the full runs. No new remote workflow or publication was started.

## Next

1. A1 and A10 block release. On ten packages the smaller of the two measured elapsed time overruns was 21.27 ms for Rust, 37.90 ms for Ruby and 36.29 ms for Node. Keep both full gates and existing limits. Separate the cost of checking shared parent components from the final package identity check. Measure reuse of a validated parent within one resolution only if redirects and same-name replacements still fail closed. Require a fresh directory listing and fresh file contents for each new resolution. Test ordinary edits, alias changes, redirected ancestors and changed package membership on each proposed optimization. Any proposal to change the [historical workload or budgets](20261221094108_package-integrity-and-pressure-controls.md#compatibility-measurement-design) needs a separate decision.
2. A9 moved to [nonblocking platform follow-up](20261220212326_prepare-1-31-0-release.md#decisions) after this run. Check native Windows and the [three failed tag scenarios](https://github.com/kiskolabs/pray/actions/runs/50610092856) on matching source. The local Linux reader check is complete. Repeat it after reader changes.
3. A2 passes for the standalone Apple silicon binary. Continue recording network RSS separately and checking both architectures. For A3 and A4, sample the Node allocation sites during parsing and path validation in separate runs. Use the same startup sequence and record young generation capacity before and after the measured phase. Validate any change without instrumentation. Do not retain bytes between resolutions on the strength of the measurements above.
4. A5–A8 passed locally. Rerun packed installations, both frozen locks and all five size checks on each new candidate. Keep builds that share npm output serial. Keep publication separate.
5. B4 still needs true Unix inode exhaustion and an interrupted extraction with a partially written destination. B5 and B6 still need writes after the final metadata check and recovery across interrupted directory renames. Preserve strict physical position findings under B9 and the remaining [review priorities](../reviews/20261221081037_backlog-review-before-1-31-0.md#next).

## Source

- [Release checklist](20261220212326_prepare-1-31-0-release.md), [prior local comparisons](20261221125500_specification-aliases-and-release-comparisons.md) and [limits](../../scripts/pressure-ceilings.json)
- [Node extraction](../../npmjs/pray-core/src/archive/praypkg.ts), [regressions](../../npmjs/pray-core/src/archive/praypkg.test.ts) and [Ruby extraction](../../rubygems/pray-cli/lib/pray/archive_unpack.rb)
- [Directory operations](../../crates/pray-core/src/package_reader_anchored.rs) and [Linux reader tests](../../crates/pray-core/src/package_reader_tests.rs)
