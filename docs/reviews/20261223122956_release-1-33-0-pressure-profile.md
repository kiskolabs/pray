# Release 1.33.0 pressure profile

## Participants

Andrei Makarov

## Decisions

Profile the one- and ten-package regressions before publication. Compare two runs of the full five-sample gate on the uncommitted 1.33.0 tree based on `f885926`. Keep the [ceilings](../../scripts/pressure-ceilings.json) unchanged. No change to production code, workload, dependencies, gate or release version in this review.

## Effects

Both gates failed. The first exceeded 13 timing limits and the repeat exceeded 11. All six elapsed-time medians and five CPU medians exceeded their limits in both runs. For those 11 series, every individual sample also exceeded the limit in both runs. The difference in counts cannot establish a speedup. No production change separated the runs.

The two other failures in the first run were Rust ten-package resolve p95 and npm one-package CPU. Three of five Rust samples exceeded 807 µs initially and zero on repeat. Four of five npm samples exceeded 30 ms initially and two on repeat. The repeat npm median was only 0.01 ms below its limit. All six RSS medians passed twice.

### Controls and scope

Used one shared 14-core arm64 Mac with 36 GiB RAM on AC power, macOS 27.2.1, Rust 1.99.1, Ruby 4.0.7 and Node 22.14.0. Prebuilt the probes and ran one command at a time. No other builds or tests from this review ran alongside measured samples. A local monitor discarded the first cumulative reading from `iostat -w 1` and waited for five consecutive seconds at or above 70% aggregate idle before launching each command. Every launch met the condition within 60 seconds. No sample was discarded. This controls the start condition. Background activity continued and CPU placement was not pinned.

Aggregate CPU idle readings at one-second intervals during each reported sampling window, excluding builds, were as follows.

| Run | UTC on 2026-12-23 | Minimum | Median | Maximum |
| --- | --- | ---: | ---: | ---: |
| Initial | 10:32:04 to 10:32:23 | 42% | 70% | 80% |
| Stages | 10:32:51 to 10:33:11 | 32% | 68.5% | 77% |
| Resolution | 10:34:42 to 10:35:19 | 53% | 71% | 79% |
| Repeat | 10:35:34 to 10:35:53 | 58% | 75% | 79% |

The initial one-package Ruby run included a 106.42 ms wall sample. The repeat range was 18.95 to 22.74 ms against 16 ms. Scheduling noise can affect the spread. It cannot alone account for CPU overruns in every process for the five persistent CPU misses.

Each process used local path packages, one prayspec and one exported file per package. The 1, 10 and 100 package fixtures used 278, 2573 and 25523 input bytes and rendered 48, 489 and 4899 bytes. No network transfers, Git adoption, registry cache hits or misses, signing, UI or telemetry are part of the measured path. Only 1 and 10 have limits. The [older short run](../issues/20261106152100_pressure-optimize-iterations.md) used 15 iterations. Both release gates here use the current 50 measured iterations and five warmups.

### Reproduction

Run from the root with the default legacy fixture. The filenames below stand for local reports. No ceiling override, proposal or write was used.

```sh
ruby scripts/pressure-bench.rb --self-test
PRAY_BENCH_PACKAGES=1 PRAY_BENCH_ITERATIONS=50 PRAY_BENCH_WARMUP=5 ruby rubygems/pray-cli/benchmarks/compat_bench.rb
cargo build --locked --release -q -p pray-bench --example compat_bench
npm run --silent build --prefix npmjs/pray-core
export PRAY_PRESSURE_SAMPLES=5 PRAY_BENCH_ITERATIONS=50 PRAY_BENCH_WARMUP=5
export PRAY_PRESSURE_LOADS=1,10,100 PRAY_PRESSURE_IMPLS=rust,ruby,npm
make -s pressure-bench PRESSURE_ARGS='--gate --json' > initial.json
ruby usr/scripts/compat-stage-profile.rb initial.json > stages.json
CARGO_BUILD_JOBS=6 ruby usr/scripts/compat-resolution-profile.rb initial.json > intervals.json
make -s pressure-bench PRESSURE_ARGS='--gate --json' > repeat.json
ruby usr/reports/pressure-delta.rb initial.json repeat.json
```

The self-test passed. The direct Ruby probe distinguished parse, resolve, render and lock p95 at 57.38, 656.58, 7.83 and 25.75 µs from 23.15 ms wall and 23.11 ms CPU. Both gates rotate client order. Each compares the median of five processes, including the median of five per-process p95 values. Wall and process CPU include warmups and reporting. RSS covers the process lifetime.

### Full gates

Both make commands exited 2. The comparison passed the workload, input and output byte counts and rendered digest checks across all 90 samples. Recomputing each median and applying the checked-in limits reproduced both failure lists. The Git blob for the ceilings was `b81f4bee556799dc1b1122ded79a9c36b881c080` before and after, matching HEAD.

Cells show initial median / repeat median / limit.

| Client | Packages | Wall ms | CPU ms | Resolve p95 µs | Peak RSS bytes |
| --- | ---: | ---: | ---: | ---: | ---: |
| Rust | 1 | 4.60 / 4.73 / 3 | 4.58 / 4.73 / 3 | 85.46 / 86.29 / 114 | 4227072 / 4243456 / 4371252 |
| Rust | 10 | 35.74 / 34.72 / 13 | 35.65 / 34.30 / 13 | 856.83 / 756.38 / 807 | 4620288 / 4669440 / 5143757 |
| Ruby | 1 | 20.36 / 21.80 / 16 | 20.22 / 21.78 / 16 | 571.08 / 785.12 / 2038 | 33636352 / 33587200 / 37513626 |
| Ruby | 10 | 126.60 / 127.09 / 84 | 126.25 / 125.81 / 84 | 2333.75 / 2242.33 / 4672 | 35061760 / 35209216 / 38097716 |
| npm | 1 | 19.58 / 19.06 / 17 | 31.31 / 29.99 / 30 | 554.08 / 412.63 / 1320 | 71090176 / 71254016 / 81791386 |
| npm | 10 | 84.86 / 82.73 / 42 | 136.13 / 133.31 / 71 | 1578.83 / 1617.54 / 3039 | 84836352 / 85262336 / 87801856 |

### Isolated stages

Five fresh processes per stage, client and load produced 150 observations including setup controls. Setup runs the normal initial resolve and render before the timer, then skips the repeated loops. Its measured time is the reporting tail. Compare stages separately. Their medians cannot be added to reconstruct a full gate.

Median elapsed ms for isolated loops and process CPU ms for resolution.

| Client | Packages | Setup | Parse | Resolve | Render | Lock | Resolve CPU |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Rust | 1 | 0.00 | 0.18 | 3.95 | 0.12 | 0.33 | 3.95 |
| Rust | 10 | 0.00 | 0.75 | 33.67 | 0.69 | 1.76 | 33.58 |
| Ruby | 1 | 0.02 | 3.89 | 16.74 | 0.47 | 0.98 | 16.67 |
| Ruby | 10 | 0.02 | 15.83 | 98.37 | 3.87 | 6.95 | 97.92 |
| npm | 1 | 0.42 | 3.35 | 14.55 | 1.40 | 2.30 | 23.98 |
| npm | 10 | 0.50 | 7.70 | 70.03 | 3.24 | 8.72 | 107.55 |

At ten packages the isolated resolve loop alone exceeded each client's full wall and CPU budgets. This is diagnostic evidence for prioritizing resolution. Process CPU can exceed elapsed time when runtime threads run concurrently.

### Resolution detail

The initial `ResolutionProbe#prepare` check failed at the removed Rust call to `resolve_manifest_in_context(manifest_path,`. Updated the [instrumentation](../../usr/scripts/compat-resolution-probes.rb) to stop the timer at `resolve_manifest(manifest_path,` after the same manifest read and parse. The failure occurred in the diagnostic copy before compilation. The normal gate does not use this instrumentation.

The repaired driver passed its checks for 90 paired control and instrumented observations in total and 90 startup observations across three loads. Each instrumented process observed 55 manifest reads with parsing and 55 or 550 package visits at loads 1 and 10. The probe checks call counts, fixture bytes, digests and non-overlapping Rust timers. Timers affect the results. The gate runs without them.

Median elapsed ms per process. Control and timed columns cover the whole resolution loop without and with instrumentation. The other columns are selected interval totals over that loop. Manifest includes reading and parsing. Discover includes opening the directory in Rust. Files includes validation. The intervals omit some work.

| Client | Packages | Control | Timed | Manifest | Discover | Read spec | Parse spec | Files |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Rust | 1 | 4.33 | 4.92 | 1.018 | 1.038 | 0.778 | 0.157 | 1.034 |
| Rust | 10 | 31.96 | 34.53 | 1.626 | 9.824 | 7.607 | 1.345 | 9.551 |
| Ruby | 1 | 16.72 | 16.98 | 6.313 | 1.577 | 1.370 | 2.437 | 1.570 |
| Ruby | 10 | 104.28 | 106.93 | 19.128 | 15.439 | 14.470 | 23.795 | 16.500 |
| npm | 1 | 15.94 | 15.45 | 3.689 | 1.507 | 1.336 | 2.564 | 1.686 |
| npm | 10 | 70.82 | 69.94 | 6.720 | 11.766 | 11.135 | 11.400 | 14.302 |

Across 250 measured Rust calls per load, the median fraction of each call spent on discovery, reading the spec and loading files was 60.4% at one package and 78.7% at ten. In the slowest 13 ten-package calls, discovery was the longest measured interval nine times and file loading four times. Ruby spent the most time reading and parsing the manifest at one package and parsing prayspecs at ten. For npm the largest measured interval shifted from the manifest to file loading.

## Next

Keep publication on hold. Start with Rust package discovery and validated reads, then Node file loading and Ruby prayspec parsing at ten packages. Preserve directory identity, symlink rejection, file contents and output digest checks. Use both loads and the unchanged full gate to test any candidate. The one-package npm CPU and ten-package Rust p95 results need more samples before treating either as stable.

## Source

- [Release checks](../issues/20261223114320_prepare-1-33-0-release.md) and [earlier 14 failures](../issues/20261223115809_adopt-git-forks.md#compatibility-budgets)
- [Gate](../../scripts/pressure-bench.rb), [stage profile](../../usr/scripts/compat-stage-profile.rb) and [resolution profile](../../usr/scripts/compat-resolution-profile.rb)
