# Loaded forms and package resolution costs

## Participants

Andrei Makarov

## Decisions

Keep the [compatibility gate](../../scripts/pressure-bench.rb), [absolute ceilings](../../scripts/pressure-ceilings.json) and [RFC 0128](../../rfcs/0128-text-analysis.md) unchanged. No resolver optimization, new segmentation method, automatic edit or retrieval action. Independent review of naturally authored prayer changes remains open. Published labels in the [earlier evaluation](20261220204920_confidentiality-and-rule-evaluation.md) cover other material.

## Effects

Worktree at `1677202` plus local changes. Same Darwin arm64 host, Rust 1.99.1 release, Ruby 4.0.7 and Node 22.14.0. This review covers the local frequency and request paths and the compatibility harness. There was no deployment, external service, new model invocation or change to installed guidance.

### Which original forms were loaded together?

The [review tool](../../usr/scripts/prayer-corpus/loaded-review.mjs) checked every original against its document, line and Unicode scalar column. It counted groups with at least two occurrences, without a ranking limit, using the existing default normalization. Phrase counts pool widths two through five. A group can have more than one kind of difference.

| Source | Repeated segments | Locations | Multiple literal forms | Different numbers | Different flags | Different operators |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Prayer exports at `55effa6` | 389 | 1,714 | 118 | 13 | 2 | 15 |
| Installed workspace | 366 | 1,592 | 109 | 12 | 2 | 15 |
| Full request | 56 | 139 | 18 | 7 | 0 | 0 |
| Edited request | 45 | 106 | 10 | 2 | 0 | 0 |
| Retrieved request | 30 | 64 | 4 | 0 | 0 | 0 |

Request rows give the counts for **each** of six tasks. Reconstructed the system and user message bodies independently for each arm with [the same request builder](../../usr/scripts/prayer-corpus/request_study.py). The study loaded the entire mandatory text in each arm. The counts above exclude chat formatting. Using the original local Qwen tokenizer with formatting, input token lengths matched all 54 unrestricted and 54 constrained records. This is a length check on a reconstruction. The original prompts were not archived for byte comparison.

A workspace group qualifies as loaded together only when at least two distinct original strings under the same normalized key and width occur within one request. Of 109 installed segment groups with variants, **four** qualified in each full and edited request and **three** in each retrieved request. For phrases, 3,145 of 17,494 installed groups had variants. Of those, 127 qualified in a full request, 117 in an edited one and 114–115 in a retrieved one. No pooling across tasks, arms or seeds. None of these counts measures token savings.

**Medium review risk, high confidence, observed.** A normalized match can combine different instructions or examples. Three concrete checks explain why even a match with identical captured text needs its surroundings.

- The [summary defaults](../text-analysis.md#configure-the-summary) use `top` 20 and `ngram` 2. The [review example](../text-analysis.md#review-a-repeated-instruction) uses 100 and 4. Both appear together in the full arm. The edited arm drops that example. The example changes the settings for one task. It does not redefine the defaults.
- The mandatory pressure instructions describe when to use a gate or proposal, then list command flags. The two-word key `gate propose` merges ordinary prose and a pair of options. A phrase starts at its first word, which can omit leading dashes. The source line preserves both flags. This happened in all three arms.
- No repeated segment in these requests had a differing comparison or logical operator **inside** its captured form. Comparing the complete source lines instead flagged four groups in the full and edited arms and one in the retrieved arm. A period in a path or a punctuation boundary can separate the operator from the match. A different operator elsewhere on a line is only a reason to inspect it.

The checks compare ordered number, option and operator spellings. They can flag markup, URLs and examples, miss meaning outside a line and split `!=` at sentence boundaries. They do not prove a contradiction, safe deletion or permission. Keep the short frequency view. Inspect the complete loaded rule, scope, exceptions and permissions before editing. For large inventories pipe JSONL locally. Raw exports, diagnostics and line context may identify files or expose private text. The study output retains counters and fixed task labels only.

### Compatibility gate remains red

**High operational impact, high confidence, observed.** The full five-sample run at 19:09:45–19:10:07 UTC reproduced the same 13 failures as the [previous confirmation](../issues/20261220193228_compatibility-stage-profile.md). Five warmups and 50 measured calls per operation. The table shows medians against existing ceilings. Only the six rows with checked-in limits appear. In that run all resolve p95 measurements passed. The [last full run](#rust-ten-package-tail) added a fourteenth failure. The wall and CPU totals include four operations.

| Client / packages | Wall ms / limit | CPU ms / limit | Peak bytes / limit | Resolve p95 µs / limit |
| --- | ---: | ---: | ---: | ---: |
| Rust 1 | 4.55 / 3 | 4.55 / 3 | 8,077,312 / 4,371,252 | 84.17 / 114 |
| Rust 10 | 34.56 / 13 | 34.55 / 13 | 8,486,912 / 5,143,757 | 610.42 / 807 |
| Ruby 1 | 27.65 / 16 | 27.60 / 16 | 33,701,888 / 37,513,626 | 739.79 / 2,038 |
| Ruby 10 | 180.20 / 84 | 179.90 / 84 | 34,095,104 / 38,097,716 | 2,246.21 / 4,672 |
| npm 1 | 17.67 / 17 | 27.88 / 30 | 70,778,880 / 81,791,386 | 420.38 / 1,320 |
| npm 10 | 83.16 / 42 | 138.01 / 71 | 83,836,928 / 87,801,856 | 1,563.38 / 3,039 |

### Repeated resolution below the operation boundary

The [driver](../../usr/scripts/compat-resolution-profile.rb) runs unmodified isolated resolution and a separately [instrumented copy](../../usr/scripts/compat-resolution-probes.rb) in fresh processes. Two independent builds and rotations ran at 19:14:29–19:15:05 and 19:17:25–19:18:02 UTC. Each pass had 45 original and 45 timed processes. The first overlapped a local text inventory check. Use the second for detail. The driver requires the original workload and checks the initial rendered digest and byte counts in every process. It clears interval counters after initial setup. These probes cannot satisfy the gate.

Each instrumented process observed **55 manifest reads with parsing, 55 manifest hashes and 55 × package count calls to each package interval**. At ten packages this means 550 separate spec discoveries, reads, parses, export file loads, scans and tree hashes. There was no second package pass within an invocation. The fixture uses explicit local paths, one spec and one export per package. This measures repeated work across independent resolutions. It gives no evidence about repeated remote catalog downloads. Calls here are source-level operations, not individual filesystem calls or physical disk reads.

Medians in ms for 55 resolutions. The file-related share is the median of each process's sum of root lookup, spec discovery, spec read and declared file load divided by its timed wall interval. This includes path validation and runtime overhead. CPU is process time, the resource proxy. There is no energy measurement.

| Client / packages | Original wall | Original CPU | Timed wall | Timed CPU | File-related share, first / second |
| --- | ---: | ---: | ---: | ---: | ---: |
| Rust 1 | 4.30 | 4.30 | 4.17 | 4.17 | 65.5% / 65.4% |
| Rust 10 | 32.88 | 32.86 | 33.25 | 33.20 | 85.8% / 85.7% |
| Rust 100 | 332.32 | 332.11 | 327.76 | 327.56 | 88.6% / 88.8% |
| Ruby 1 | 19.11 | 19.11 | 17.44 | 17.43 | 30.8% / 30.4% |
| Ruby 10 | 111.12 | 111.02 | 117.12 | 116.48 | 45.3% / 45.6% |
| Ruby 100 | 1,112.89 | 1,111.82 | 1,164.21 | 1,162.04 | 48.6% / 49.1% |
| npm 1 | 14.82 | 23.55 | 14.68 | 23.45 | 37.4% / 37.5% |
| npm 10 | 69.44 | 109.05 | 70.08 | 110.15 | 64.6% / 64.6% |
| npm 100 | 573.17 | 759.59 | 578.90 | 770.54 | 75.4% / 75.1% |

Ten-package interval medians in ms, second pass. These are elapsed times. Independent medians need not sum to the wall median. The timed intervals covered 95.9%, 94.3% and 93.0% respectively. Queue, constraints, export selection, teardown, reporting and probe overhead can contribute to the remainder. JIT, scheduling and instrumentation can move the totals in either direction.

| Interval | Rust | Ruby | npm |
| --- | ---: | ---: | ---: |
| Read and parse manifest | 1.529 | 22.428 | 6.260 |
| Manifest hash | 0.344 | 1.123 | 1.204 |
| Package root | 2.988 | 6.825 | 6.292 |
| Discover specification | 8.758 | 15.438 | 10.641 |
| Read specification | 7.546 | 13.913 | 12.906 |
| Parse specification | 1.184 | 31.219 | 10.222 |
| Load declared files | 9.082 | 17.576 | 15.359 |
| Scan inputs | 0.011 | 0.126 | 0.191 |
| Tree hash | 0.258 | 1.383 | 1.638 |
| Assemble export bodies | 0.038 | 0.502 | 0.553 |

The three unmodified 10-package resolution loops alone exceeded their full wall and CPU budgets. Rust and npm spend most measured time in the four file-related intervals. Ruby spends the largest single interval parsing package specifications. These are observations about the legacy workload. A small scan on an export without input placeholders cannot establish a bound for templated content.

### Rust ten-package tail

The final full gate at 19:18:33–19:18:55 UTC exited 2 with **14 failures**. All 13 prior failures repeated. The extra failure was the Rust ten-package resolve p95 median, 842.88 µs against 807 µs. Its five p95 observations were 694.29, 891.38, 938.46, 842.88 and 697.00 µs. The first run recorded 615.92, 609.92, 613.54, 610.42 and 608.92 µs. The two sets of unmodified isolated resolution processes also crossed that threshold intermittently, with medians of 807.62 and 807.46 µs.

A third diagnostic at 19:20:43–19:21:19 UTC recorded cumulative interval counters after each Rust call. It retained 50 differences per process after warmup and printed them after all timing ended. The original isolated p95 median was 742.58 µs and the instrumented one was 756.12 µs. Among the 250 individually timed calls, nine took over 807 µs. This descriptive split uses the same number as a reference. The gate applies it to a median of per-process percentiles.

| Call cohort | Count | Median µs | Root | Discover | Read spec | Load files | Median file-related share |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| At most 807 µs | 241 | 575.88 | 51.33 | 152.67 | 130.96 | 156.87 | 85.86% |
| Above 807 µs | 9 | 1,014.42 | 99.58 | 282.96 | 214.33 | 286.42 | 85.90% |

All four file-related intervals had higher medians among the slow calls. These samples do not isolate a single failing operation or distinguish scheduler effects from filesystem behavior. No instrumented observation replaces a gate result.

### Matched startup controls

**High impact on this host, high confidence, observed.** The original executable sampled process-lifetime peak RSS after argument and environment processing, before temporary directory creation. The diagnostic build also sampled it as the first operation in `main`. Four shorter programs stop before creating the fixture. They share the release profile, Rust toolchain, measurement function, argument processing, working directory, launcher, pipes and workload variables. The plain program uses the resource module directly. Two variants add one framework link each without calling a framework API. The matched short program imports the benchmark library like the full executable. The driver checks direct links with `otool -L`.

Medians in bytes over 15 fresh starts of each program in each pass, rotating control order and package count. The last column is the pre-fixture measurement.

| Program | Entry, first | Entry, second | After arguments, second |
| --- | ---: | ---: | ---: |
| Plain, libSystem and libiconv | 1,949,696 | 1,949,696 | 1,949,696 |
| Plain plus CoreFoundation | 5,406,720 | 5,423,104 | 5,423,104 |
| Plain plus Security | 5,849,088 | 5,849,088 | 5,849,088 |
| Short program with both frameworks | 5,865,472 | 5,849,088 | 5,865,472 |
| Instrumented compatibility executable | 6,078,464 | 6,078,464 | 6,160,384 |
| Unmodified compatibility executable | — | — | 6,160,384 |

Linking either framework was sufficient to reproduce an entry peak above both limits with the small control on this host. The unmodified executable reproduced the earlier pre-fixture figure in all 30 runs. `cargo tree --locked -p pray-bench -i security-framework` shows a path through rustls-platform-verifier, reqwest and pray-core. A local fixture does not preclude platform libraries loading before main. Direct linkage does not isolate a particular allocation, transitive framework, loader action or address-space mapping. Peak values are process high-water marks. Do not subtract them to calculate storage owned by a component or extrapolate to another OS. The observation gives no basis to disable certificate verification.

### Reproduce

Run from the root of a trusted Darwin checkout with the normal build dependencies already installed. Set `SOURCE` to the clean prayers checkout and `PY` to Python 3.12. The diagnostic uses a temporary tree and the local Cargo cache in offline mode. It requires the Node build and original release executable produced by the gate. Save the original status even when a diagnostic succeeds.

```sh
umask 077
work=$(mktemp -d)
ruby scripts/pressure-bench.rb --self-test || exit 1
rc=0
PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json" \
  > "$work/gate.json" || rc=$?
ruby usr/scripts/compat-resolution-profile.rb "$work/gate.json" > "$work/profile.json" || exit 1
PY="$PY" node usr/scripts/prayer-corpus/loaded-review.mjs "$SOURCE" > "$work/review.jsonl" || exit 1
exit "$rc"
```

The first full run produced a failed gate report before a zsh wrapper tried to assign the reserved variable `status`. The final run captured the make exit code directly using `rc`.

The JSONL review emits two inventory records and 18 task records. The diagnostic JSON carries the gate failures, direct linkage, individual peak checkpoints, wall and CPU ms, p95 µs, interval counts and cumulative ns. Only the Rust diagnostic additionally records the measured calls individually. The release executable and gate retain their original timing path.

### Verification

- `ruby scripts/pressure-bench.rb --self-test` passed. The first uninstrumented resolution check failed for missing intervals. The first aggregate probe lacked individual Rust call records. The driver now checks interval counts, individual call bounds, selected stage, fixture sizes, workload, digest and startup controls.
- `node --test usr/scripts/prayer-corpus/benchmark.test.mjs` first failed for the missing review function and then for missing co-occurrence tracking. All seven tests passed after implementation. `ruby usr/scripts/lock-matrix.rb frequency` passed in all three clients.
- `target/release/pray analyze --format jsonl --config "$config"` with sentence and 2–5 word phrase groups, minimum count two and no limit matched the installed TypeScript totals for groups, differing forms and all 1,592 segment and 54,368 phrase locations. The local pipe checked the counts without archiving the raw inventory.
- `cargo fmt --check` and `cargo clippy --locked -p pray-bench --example compat_bench -- -D warnings` passed on the unchanged workspace harness. `npmjs/node_modules/.bin/biome lint usr/scripts/prayer-corpus` passed. The gem's default RuboCop style checks flag the separate maintainer scripts, including kebab-case filenames and method lengths. `cd rubygems/pray-cli && bundle exec rubocop --cache false --format simple --only Lint ../../usr/scripts/compat-resolution*.rb` passed.
- `git diff --check` and `git diff --exit-code HEAD -- scripts/pressure-ceilings.json` passed. A before/after `shasum -a 256` comparison verified the gate driver, its library, the ceilings and RFC 0128 against the starting worktree.

## Next

Keep the existing gate visible. Before any performance change, reproduce the selected interval on the target host with matching fixture and build settings. Preserve source-path checks, freshness and integrity verification. Keep separate evidence for the Ruby lock stage. Collect independent judgments on naturally authored rules before considering changes to segmentation or duplicate handling.

## Source

- [Earlier isolated processes](../issues/20261220193228_compatibility-stage-profile.md), [frequency export study](20261220203520_frequency-exports.md), [request study](20261220204920_confidentiality-and-rule-evaluation.md)
- [Rust resolution](../../crates/pray-core/src/resolve_one.rs), [Ruby resolution](../../rubygems/pray-cli/lib/pray/resolve_package.rb), [TypeScript resolution](../../npmjs/pray-core/src/resolve/project.ts)
- [Process resource probe](../../crates/pray-bench/src/resource.rs), [analysis guide](../text-analysis.md#read-a-row)
