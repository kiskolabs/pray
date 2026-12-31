# Protect project text when every fragment boundary disappears

## Participants

Andrei Makarov

## Decisions

Refuse a nonempty composition when none of the marker pairs from the
previous lock for that path survive. A successful preview does not authorize
a later replacement. Use the same check on the bytes opened for writing.
See [RFC 0030](../../rfcs/0030-render-markers-ownership.md) for exceptions
and the [recovery procedure](../../README.md#recover-a-previously-managed-file)
for the operator's choices.

## Effects

### Original reproduction

High risk of losing local edits. In disposable projects all three
clients replaced an existing file after its four marker lines were
removed. The original managed bodies remained on disk alongside a
local heading and footer before install. After install the file
matched the fresh composition exactly. Both local lines disappeared.
Strict verification and drift identified missing markers. A successful
plan alone did not establish that the local text would survive.

Reproduce from a checkout with the Rust, Ruby and npm clients built.

```sh
ruby usr/scripts/lock-matrix.rb fragment-recovery
```

The probe installed two identical local bodies in a headerless
`AGENTS.md`, added a heading and footer, installed again and verified.
Each trial started in a fresh directory with only the recipe, lock,
sources and modified destination. It checked the destination and lock
after each inspection. The final installation operated only on the
temporary copy. The original probe recorded the loss. It now fails on a destructive write.

All three clients gave the following exit codes for the 18 trials.
Columns are `verify --strict`, `drift`, `plan` and `install --offline`.

```text
intact                    0 0 0 0   unchanged
local punctuation edit    0 0 0 0   unchanged
unfinished pair           6 6 5 5   unchanged
duplicate pairs           6 6 5 5   unchanged
one pair left             6 6 0 0   changed, local notes present
all marker lines removed  6 6 0 0   fresh output, both notes lost
```

### Regression and audit

At a355fee the conflict checks skipped every missing span. With no
managed segment to anchor the patch, the patcher returned the fresh
composition. The previous lock could establish a path but could not
establish which unmarked bytes belonged to the project.

The three clients now reject the ambiguous layout before patching.
The same probe covers eleven states per client. In all three no-pair
cases the four exit codes are now 6, 6, 5, 5. Both local lines and the
lock survive byte for byte. Ignore directives, orphan pairs alone and
whitespace also stop replacement. A single surviving locked pair still
anchors local notes. Missing and zero-byte targets can be regenerated.

The next pass found a separate Ruby render check that recommended
reinstalling after the loss. It now uses the write check. The probe also
covers frozen and locked installs, render, render --check, apply, update
and update --dry-run. Diagnostics identify the destination and omit the
local text. A separate Rust test removes boundaries between successful
layout and the write. No extra state or history is required.

Validation commands from the workspace root

    cargo test -p pray-cli --test install_recovery --test install_validation
    cargo test --no-fail-fast
    cargo clippy
    cargo fmt --check
    make loc-check
    ruby usr/scripts/lock-matrix.rb fragment-recovery unchanged adoption markers damaged reconcile provisioned
    ruby usr/scripts/lock-matrix.rb fragment-recovery unchanged markers

The focused Rust run passed 15 tests, including the late write case added
after the full run. The full run passed 813 tests with 12 ignored.
The matrix and quality checks passed. The line check reported 241 warnings.
From rubygems/pray-cli, bundle exec rspec passed 595 examples. From
npmjs/pray-core and npmjs/pray-cli, node --test 'dist-test/**/*.test.js'
passed 325 and 110 tests after compilation. Local listener tests required
permission to bind loopback sockets.

### Pressure measurements

Darwin arm64, 2026-12-31 UTC, a355fee plus the working changes.
Local fixtures only. RSS covers the process lifetime. The stage parser
self-test separated 9.5, 100584.04, 20 and 4714.04 microseconds. The
direct Ruby probe measured 28.92, 333, 7.67 and 17.08 microseconds
against 158.91 ms wall and 158.46 ms CPU.

    ruby scripts/pressure-bench.rb --self-test
    PRAY_BENCH_PACKAGES=1 ruby rubygems/pray-cli/benchmarks/compat_bench.rb
    PRAY_PRESSURE_SAMPLES=3 ruby scripts/pressure-bench.rb --json --gate
    PRAY_PRESSURE_SAMPLES=5 ruby scripts/pressure-bench.rb --json --gate

The compatibility ladder ran 1, 10 and 100 packages with 5 warmups and
50 iterations. All three clients agreed on output digests. The Rust
resolve p95 exceeded 807 us at 10 packages in both three-sample runs
(825.08 before, 1037.67 after). In the separate five-sample run it
measured 798.96 us there and exceeded 114 us at one package (120.5).
Resolution runs before the destination checks. The gate remains open.
No ceiling changes. At load 100 there is no checked-in limit. Medians
for the five-sample run, 25523 input bytes and 4899 output bytes

    client  parse_us resolve_us render_us lock_us  wall_ms  cpu_ms   peak_bytes
    Rust      124.58    8053.79     64.88  246.92   409.24  407.72     7831552
    Ruby     1758.29   20905.92    596.50 1039.25  1107.64 1105.82    38748160
    npm       643.00   10761.75    272.25  799.96   594.14  840.81   110510080

The compatibility probe renders fresh targets. To measure refusal directly,
the separate Ruby probe called RenderReconcile.check_spans! on a headerless
composition of 1, 10 and 100 local inputs (79, 673 and 6793 combined
fresh and edited bytes). It removed every marker and added a heading
and footer. Each variant checked refusal and an intact control first.
Five processes each ran 20 warmups and 200 measured calls. The sole
primary series was refusal_p95_us. The first safe implementation
scanned both versions. Its median p95 was 7, 111 and 471 us. At 100
inputs the initial experimental limit was 563 us, tightened to 112
after deferring the fresh scan (maximum times 1.15, rounded up).
Cycles 2 through 9 compare alternatives against cycle 1. Cycle 10
combines the literal prefix check with a short-circuit target lookup.
All passed the experimental limit. Only the combined approach was
retained. The final extracted helper measured 5, 5, 5, 4 and 5 us.
These measurements exclude CLI startup, resolution and file IO.

    cycle  change                    p95 samples (us)        wall_ms cpu_ms peak_bytes
        0  baseline                  486 489 471 426 424      60.30   60.16   23298048
        1  defer fresh scan          91 97 92 93 89           10.38   10.36   23232512
        2  short circuit empty map   87 86 89 86 85            9.60    9.60   23248896
        3  stream lines              87 88 87 87 92            9.85    9.81   23199744
        4  skip splitting plain text 11 12 11 11 10            1.68    1.68   14483456
        5  skip non-comment lines    11 11 11 12 12            1.74    1.74   14483456
        6  regex prefix prefilter    11 10 13 14 11            1.70    1.70   14614528
        7  use lazy target filter    100 93 95 87 92          12.28   12.25   23265280
        8  avoid selected array      86 91 85 85 85            9.98    9.97   23232512
        9  empty map target lookup   93 81 83 78 84            8.94    8.91   23248896
       10  prefix and first target   4 4 4 4 4                 0.36    0.36   14172160

### 2.1.1 release candidate, 2026-12-31

The [patch release](../../CHANGELOG.md#211-2026-12-31) covers the three
clients. The manifest, lock and marker formats are unchanged. Upgrade
every writer sharing a destination. An older client can still overwrite
a file that lost its boundaries.

The coordinated changelog test failed before adding the four release
entries. The following candidate checks passed.

    make test-release
    ./scripts/release/github.sh --notes-only
    make release-dry-run
    ruby usr/scripts/verification/crates.rb tmp/release-2.1.1/crates
    cargo test --workspace --locked
    cargo clippy --workspace --locked
    cargo fmt --check
    make loc-check
    make -C rubygems/pray-cli properties
    make size-check
    ruby usr/scripts/lock-matrix.rb fragment-recovery unchanged markers
    ruby usr/scripts/review-checks.rb
    PRAY_NO_VERSION_CHECK=1 PRAY_OFFLINE=1 target/release/pray verify --strict

The release tests passed 30 examples. An initial Rust test run disabled
version checks and suppressed the expected upgrade notice. The focused
test and full run passed with normal version checks enabled (814 passed,
12 ignored). The rehearsal passed 325 npm library tests, 110 npm CLI
tests and 595 Ruby examples. The disposable distribution installed and
verified. Cargo fell back to locked checks for the two crates that need
pray-core 2.1.1 on crates.io. The isolated registry built all three
archives in dependency order and installed pray 2.1.1.

The release executable, unpacked gem and npm tarballs each passed a
fresh install, refusal after marker loss and recovery with a separate
backup. From rubygems/pray-cli, `bundle exec rake record_release_metrics`
recorded the [measured gem](../../rubygems/pray-cli/benchmarks/releases/pray-cli/2.1.1.json).
It reached the workspace limit of 147456 bytes. The Rust executable used
9323152 of 9500000 bytes. The npm library used 162171 of 163840 packed
bytes and 399 of 400 entries. No limits changed.

The separate candidate run of
`PRAY_PRESSURE_SAMPLES=5 ruby scripts/pressure-bench.rb --json --gate`
failed two Rust limits. Median process peak RSS at one package was
4374528 bytes against 4371252. Median resolve p95 at ten packages was
816.5 us against 807. Output digests agreed. Ruby and npm passed their
configured limits. Keep these findings open for release review.

### Rust variance follow-up

Reproduced with the release fixture, 5 warmups and 50 measured iterations
per process. The output digests at 1, 10 and 100 packages matched the
candidate. The self-test passed. No workload, harness or ceiling changes.

```sh
ruby scripts/pressure-bench.rb --self-test
PRAY_PRESSURE_IMPLS=rust PRAY_PRESSURE_SAMPLES=9 ruby scripts/pressure-bench.rb --json --gate
cargo build --release --locked -p pray-bench --example resolve_probe
export PRAY_BENCH_ITERATIONS=50 PRAY_BENCH_WARMUP=5
PRAY_BENCH_PACKAGES=10 target/release/examples/compat_bench --profile-stage=resolve
PRAY_BENCH_PACKAGES=10 target/release/examples/resolve_probe
PRAY_BENCH_PACKAGES=1 target/release/examples/compat_bench --profile-stage=setup
```

The Rust gate failed at ten packages. All nine resolve p95 values exceeded
807 us (866.71–2787.71, median 1109.92). The slowest process took 67.01 ms
wall and 56.75 ms CPU across the harness, compared with medians of 42.60
and 41.48 ms. Both extra CPU and time off CPU contributed to that run.
At one package, four of nine peaks exceeded 4371252 bytes. The median
4358144 passed.

A separate nine-round sequence rotated the following processes, one at
a time. Each stage used `--profile-stage=STAGE`, full runs omitted the
flag. Measurements are min / median / max. Each stage process includes
fixture creation, one resolution and one render before timing.

    packages stage        process peak RSS (bytes)   resolve p95 (us)
       1     setup        3342336 3358720 3391488
       1     parse        3637248 3653632 3686400
       1     resolve      3997696 4046848 4112384    86.96 102.00 159.29
       1     render       3571712 3620864 3637248
       1     lock         3866624 3866624 3883008
       1     full         4325376 4374528 4390912    82.71 122.00 170.58
      10     resolve      4440064 4472832 4505600   808.12 836.29 924.21
      10     full         4751360 4800512 4866048   774.83 857.88 925.17
      10     resolve_probe                          732.79 880.29 1072.17

At one package, only full runs crossed the RSS ceiling (5/9). The host
page size from `getconf PAGESIZE` was 16384 bytes. 266 pages fit and
267 exceed the limit by 3276 bytes. A one-page change can flip the gate.
The peaks cover the process lifetime. They cannot identify a retained
allocation or be summed across stages.

At ten packages, isolated resolution crossed 807 us in 9/9 processes
(median p50 633.06 us), full runs in 8/9. Resolution reads the manifest,
discovers path packages and reads specs and exports. It never checks a
destination. The independent probe recorded these p95 ranges in us.

    discover        163.17 190.92 341.79
    read            297.62 386.12 593.54
    parse_memory     34.12  37.25  41.62
    hash_memory       1.67   1.67   2.04

Discovery and reads showed the largest absolute swings. The probes run
sequentially and use simpler file operations than PackageReader. They
are neither additive nor proof that a particular read caused a slow
iteration. The slowest probe resolution and slowest read occurred in
different processes.

#### Within resolution

Two diagnostic series each alternated nine processes per load at 1 and
10 packages in a disposable release build. The fixture, warmup, sample
count per process and output digests matched. Timing probes around
`resolve_package` operations accumulated wall time by phase across the
packages in one resolution. For each process, compare the mean of the
slowest three resolutions (ranks 48–50, including p95) with the mean of
ranks 25–26. At ten packages the mean extra time in us was

    series  total   PackageReader::open  discover  read_spec  load files
         1  725.92               256.06      2.63     145.62      118.75
         2  684.24               176.87      4.87     129.29      115.06

Opening the checked directory had the largest increase in 11 of the 18
processes. This includes opening the directory, checking identity when
requested and constructing the directory reader. Iterating its entries
cost much less than the standalone discovery probe suggested. The three
phases open, read spec and load files together accounted for 72% and
62% of the mean increase. The balance includes parsing, verification,
other resolution work and probe overhead.

At one package, median process peaks before timing and after parse,
resolve, render and lock were 3194880, 3489792, 3915776, 3997696 and
4194304 bytes in series one. Series two measured 3194880, 3489792,
3899392, 3964928 and 4177920. Both peaked higher again by the final
resource reading. The largest step followed resolution and later stages
added pages. Instrumentation changes binary layout and timing. These
diagnostics do not replace the gate or isolate an OS-level cause.

The five-sample three-client gate after rebuilding used the same command
as the candidate run. Output digests matched. Rust exceeded three limits
(117.96 vs 114 us at one package, 1413.04 vs 807 us and 44.52 vs 44 ms
wall at ten). Median one-package RSS was 4358144 bytes. Ruby and npm
passed. No limits changed.

### Review intact pairs

The [Rust layout report](../text-analysis.md#compare-project-text)
compares project regions against an explicitly supplied directory.
It checks current pairs first, reports guidance relative to the installed
lock and never consults a comparison during planning or writing. No
checkout history, capture job or mutable baseline is needed.

Before the extension, three new CLI cases failed (missing history state
and unsupported base selection). The focused suite now passes seven
cases. The release executable also passed ten edit cycles at each of
1, 10 and 100 pairs, followed by one missing-pair refusal per load.
The tests checked the body-free output, gap ranges and unchanged inputs.

    cargo test --locked -p pray-cli --test marker_layout
    cargo test --workspace --locked
    cargo fmt --check
    cargo clippy --workspace --locked
    make loc-check
    make test-release
    make size-check
    ruby usr/scripts/review-checks.rb
    PRAY_NO_VERSION_CHECK=1 PRAY_OFFLINE=1 target/release/pray verify --strict
    ruby usr/scripts/verification/crates.rb tmp/layout-review/crates

The workspace passed 818 tests with 12 ignored. The rebuilt executable
used 9339664 bytes. The isolated registry installed the refreshed crates.
The six local preview archives passed checksum verification.

### Release size and runtime pressure

Compared the local 2.1.1 candidate above with the revised build on
macOS arm64. The stage separation self-test passed. One direct run of
`PRAY_BENCH_PACKAGES=10 PRAY_BENCH_ITERATIONS=50 PRAY_BENCH_WARMUP=5 target/release/examples/compat_bench`
measured 15.08, 1299.83, 15.79 and 63.38 us for the four p95 timings,
55.44 ms wall and 54.25 ms CPU. The CPU measure is a cost proxy.
RSS covers each process lifetime. These local runs exclude network I/O.

The initial size check missed the CLI tarball. Its new packed limit failed
at 40459 bytes before bundling. A second defect left `--include-ship`
empty even after a successful size check. The new self-test reproduced
the newline mismatch. Reading complete lines without their terminators
restored all eight measures.

    artifact                         before    after    ceiling
    Rust workspace executable       9339664  9290368    9400000
    Ruby gem                         147456   147456     147456
    npm core packed                  162171   162134     163840
    npm core unpacked                492635   492552     512000
    npm core entries                    399      399        400
    npm CLI packed                    40459    32938      35840
    npm CLI unpacked                 153436    96096     106496
    npm CLI entries                      64       10         12

The workspace profile targets pray-transport only. The CLI bundle keeps
the parse entry separate and leaves package imports external. The four
entry files include both declaration files. The gem stays at its limit.
Loading net/http on demand affects resident memory, not archive size.

#### Optimization trials

Primary values are bytes unless indicated. Trial CLI tarballs used the
prior release notes and compiled JS. The final package uses TypeScript
entry points and updated notes. Kept public names and existing subpaths.

    target        change                         result  decision
    Rust binary   CLI opt-level s              10191728  reject
    Rust binary   CLI opt-level z              10143664  reject
    Rust binary   core opt-level s              9076608  reject on CPU
    Rust binary   core opt-level 2              9339808  reject
    Rust binary   transport opt-level s         9290368  keep
    core packed   drop name preservation         151174  reject renamed functions
    core packed   keep identifiers unminified    167203  reject
    core packed   UTF-8 output                   162174  reject
    core packed   target esnext                  162140  reject runtime target change
    core packed   shared chunks                  160113  reject 401 entries
    CLI packed    bundle, whitespace only         34453  compare
    CLI packed    minify                          31723  reject renamed functions
    CLI packed    minify, keep names              32734  keep

At 100 packages, seven interleaved compatibility samples measured Rust
CPU medians of 443.94 ms for the original, 457.14 for core s and 452.62
for core 2. Five samples of the first comparison also showed higher CPU
with core s (439.18 vs 424.85). The transport change only affects the
workspace release profile. The local benchmark does not exercise remote
transfers.

Five rotating processes per variant at 100 packages, five warmups and
50 measured iterations each. CPU is in ms, RSS in bytes. Ruby parser
alternatives each start from deferred HTTP loading. The npm trials are
cumulative. All checked the same output digests.

    variant                              CPU      RSS    primary
    Ruby base                          1273.89 38633472  reference
    defer HTTP                         1294.60 35995648  RSS
    count simple quotes                1285.95 38944768  CPU
    match complete simple strings      1252.09 36372480  CPU
    match block keyword                1298.96 37322752  CPU
    manual codepoint counter           1289.95 36519936  CPU
    npm base                            887.23 111673344 reference
    shared quoted delimiter scan        871.46 111951872 packed bytes
    skip absent token                   931.99 112427008 CPU
    skip absent comment                 893.92 111886336 CPU
    skip absent call                    869.51 110166016 CPU

Retained deferred HTTP and the npm fast paths together. The standalone
absent-token trial was slower. These timings cannot establish a gain for
each individual check. The Ruby parser alternatives did not justify
extra parsing rules. Tests exposed an existing bug in all three clients
where the first quoted closing parenthesis ended the call. All three now
preserve the path in `compose("a)b.md") do`.

#### Separate process and compatibility measurements

Ten alternating pairs of fresh processes ran `pray plan` offline on
one and 100 local packages. Each process read the same fixture and left
the destination and lock absent. Measured elapsed wall time and wait4
CPU and peak RSS. The npm comparison used the same updated core for
both CLI layouts. Values are medians, before then after.

    packages  client   wall ms         CPU ms          peak RSS bytes
        1     Rust     35.53  35.05      4.47   4.54    4423680  4292608
        1     Ruby    164.56 159.39    161.41 155.45   33693696 31227904
        1     npm     136.10 122.35    141.53 128.83   72286208 70156288
      100     Rust     24.46  25.31     10.91  10.98    6553600  6340608
      100     Ruby    188.44 182.85    184.80 179.93   34660352 32284672
      100     npm     146.40 140.00    178.83 166.31   79831040 77594624

```sh
ruby scripts/pressure-bench.rb --self-test
PRAY_PRESSURE_SAMPLES=5 ruby scripts/pressure-bench.rb --gate --include-ship --json
PRAY_PRESSURE_IMPLS=rust PRAY_PRESSURE_SAMPLES=9 ruby scripts/pressure-bench.rb --json --gate
```

The five-sample run passed with matching digests. At ten packages Rust
resolve p95 was 719.88 us (903.38 in the previous run). The nine-sample
repeat failed wall, CPU and resolve at both gated loads. At ten packages
these were 69.40 ms, 63.31 ms and 1493 us. RSS passed this repetition.
The subsequent nine alternating pairs at ten packages measured 54.51 vs
60.17 ms CPU and 1427.46 vs 1402 us resolve p95. Both builds exceeded
the limits. The new build used more CPU in this comparison. No sustained
Rust runtime improvement established. No changes to pressure ceilings.

The refreshed archives passed offline installation and recovery checks.
Installed CLI and parse entry points passed Node, Bun and Deno smoke
tests and the parse entry bundled for browsers. Strict TypeScript
consumption needed the workspace's @types/semver for the existing
pray-core constraint declarations. The staged registry installed all
three Rust crates. All six preview archives passed checksum verification.

`cargo test --workspace --locked` passed 819 tests with 12 ignored.
`cargo clippy --workspace --locked`, `cargo fmt --check`, `make loc-check`,
`make -k test-rb test-ts test-release` and offline `pray verify --strict`
passed. The npm suites passed 327 and 110 tests. Release tests passed
30 examples. No release was published.

## Next

Keep the release pressure gate open. Separate directory open, identity
check and reader setup in a follow-up profile before optimizing. Preserve
the anchored file reads and identity checks. Check RSS on the unmodified
full harness after any change.

## Source

- [Comparison and recovery experiments](../reviews/20261226163659_fragment-shadow-snapshots.md)
- [Cross-client probe](../../usr/scripts/render-transitions.rb) and [runner](../../usr/scripts/lock-matrix.rb)
- [Conflict check](../../crates/pray-core/src/render_conflict.rs), [patcher](../../crates/pray-core/src/render_patch.rs) and [render tests](../../crates/pray-core/src/render.rs)
- [Ownership contract](../../rfcs/0030-render-markers-ownership.md) and [local state](../../rfcs/0071-project-local-pray-directory.md)
