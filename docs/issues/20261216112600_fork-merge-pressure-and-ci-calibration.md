# Path-fork merge pressure and CI calibration

## Participants

- Andrei Makarov

## Decisions

Retain the release size check as the CI budget gate. Keep pressure benchmarking out of CI. Run `make pressure-bench` and `ruby scripts/pressure-bench.rb --self-test` locally during hardening episodes. Do not enable a continuous pressure gate. Keep the current ceiling file as recorded evidence from local samples.

Compare samples with matching host class, architecture, toolchains, workload, and output digest. Keep the process-lifetime RSS series separate from stage timings. Drop the GitHub Actions pressure-calibration workflow; runner-hosted calibration is not required for this tree.

## Effects

The measure host was arm64 macOS. `ruby scripts/pressure-bench.rb --self-test` passed. Direct Rust, Ruby, and Node compatibility probes reported distinct parse, resolve, render, and lock p95 series and separate process CPU and elapsed totals.

`PRAY_PRESSURE_SAMPLES=3 make pressure-bench` completed the local 1, 10, and 100-package ladder with matching output digests. The 100-package medians for Rust, Ruby, and Node respectively were 393.55, 2329.87, and 805.36 ms wall time, 391.80, 2313.72, and 1032.03 ms CPU, and 10,813,440, 42,090,496, and 111,312,896 bytes peak process RSS. These are local-only fixtures. CPU is the utilization measure. No network bytes or energy meter were in scope.

`PRAY_PRESSURE_SAMPLES=3 PRAY_PRESSURE_LOADS=1,10 make pressure-bench PRESSURE_ARGS=--gate` exceeded 18 ceilings with 50 measured iterations. Repeating with `PRAY_BENCH_ITERATIONS=15` exceeded nine ceilings. Both runs used five warmups. Rust peak RSS at 10 packages remained 8,388,608 bytes against 5,143,757 bytes. The earlier single-sample ceilings lack the matching warmup and process conditions needed to infer a product slowdown from these failures.

The calibration driver builds the Rust and npm probes once, starts a fresh process for every sample, rotates implementation order, and checks the reported package count, iterations, warmups, and digest across every sample. The workflow retains raw values for all stages, elapsed time, CPU, peak RSS, and fixture sizes, along with image, machine class, toolchain versions, and revision. It uses local fixtures and records no network series.

`ruby scripts/pressure-bench.rb --self-test` passed the stage and sample checks. `LC_ALL=C TZ=UTC PRAY_BENCH_ITERATIONS=15 PRAY_BENCH_WARMUP=5 PRAY_PRESSURE_SAMPLES=5 PRAY_PRESSURE_LOADS=1,10,100 make --silent pressure-bench PRESSURE_ARGS=--json` produced 45 local process samples with matching digests. A local run of the workflow's collection step also produced 45 samples with the same digests, using the host C locale. The 100-package fixture had 25,523 input and 4,899 output bytes per implementation. Elapsed medians in the latter run were 135.69 ms in Rust, 817.70 ms in Ruby, and 315.94 ms in Node.

`bundle exec ruby scripts/pressure-bench.rb --json` reproduced a Ruby 4.0.7 startup failure because the project bundle excludes the bundled Fiddle gem used by the RSS probe. Local collection uses `ruby scripts/pressure-bench.rb --json` with the project's installed bundle directory and Ruby's default gem directory on `GEM_PATH`. The draft GitHub Actions pressure-calibration workflow was removed; calibration stays local.

### Path-fork merge

The primary series was elapsed time for text merges with independent edits far apart. The inputs have 4,096 LF-terminated lines per file. One side changes lines 2 and 4,002. The other changes lines 3 and 4,003. The probe checks all four edits in the result. Rust uses ten repetitions over 100 files. Ruby and Node use 100 merges of the same three file contents. Runs alternate before and after variants.

1. Rust: Backtracking returns edit ranges and omits the matching line pairs. The 100-file medians improved from 204.240 to 187.308 ms across three samples. Process CPU changed from 230.76 to 214.54 ms. Peak process RSS increased from 37,322,752 to 41,615,360 bytes in that run. An exhaustive comparison over 65,025 pairs of short line sequences produced identical edit ranges.
2. Rust: Reserving the result buffer from the base length changed the elapsed median from 196.574 to 194.427 ms across ten alternating samples. The change was within the observed spread and was reverted.
3. Ruby: Using edit ranges directly changed the median from 324.814 to 88.527 ms across five alternating samples. CPU changed from 372.20 to 134.11 ms and peak RSS from 22,626,304 to 21,889,024 bytes.
4. TypeScript: Using edit ranges directly changed the Node median from 74.315 to 59.793 ms across five alternating samples. CPU changed from 133.83 to 108.59 ms and peak RSS from 85,950,464 to 67,190,784 bytes.

The follow-up ran on 2026-12-16 on Darwin arm64 at `ad247eb` plus working-tree changes. Ruby StackProf put 922 of 1,161 CPU samples in garbage collection and highlighted line splitting in the allocation profile. The Node CPU profile sampled line matching and Myers diff. The macOS Rust stack sample found most merge time in newline splitting and additional time in result copying. The following six comparisons used ten sequential before/after process pairs with alternating order. Elapsed time was the primary series. Fixture size and expected output were held constant, and `wait4` supplied process CPU and peak RSS.

5. TypeScript: Splitting at LF and reattaching it to each terminated line took 67.856 ms versus 59.840 ms. Rejected after all ten pairs got slower.
6. TypeScript: Indexing the original arrays during the Myers walk in place of slicing took 59.636 ms versus 60.403 ms. Rejected within the 59.009 to 64.311 ms baseline spread.
7. Ruby: Using binary strings for line splitting after UTF-8 validation took 89.269 ms versus 89.255 ms. Rejected within the 88.360 to 91.307 ms baseline spread.
8. Ruby: Keeping the original arrays and applying an offset during the Myers walk took 88.764 ms versus 89.013 ms. Rejected within the 88.394 to 90.901 ms baseline spread.
9. Rust: Splitting borrowed byte slices on LF after UTF-8 and NUL checks took 135.274 ms versus 190.454 ms in isolation. The complete file-tree merge took 133.122 ms versus 192.091 ms. Kept after winning all ten full-path pairs.
10. Rust: Copying contiguous byte spans instead of appending individual lines took 172.641 ms versus 190.324 ms in isolation. Applied on top of cycle 9, the complete file-tree merge took 111.859 ms versus 130.656 ms and won all ten pairs. Kept.

Measuring both kept Rust changes together on the 100-file fixture changed full-path elapsed time from 191.840 to 114.152 ms and process CPU from 219.5 to 142.5 ms. Median process RSS was 43,966,464 before and 44,548,096 bytes after. Peak RSS moved in both directions across the follow-up comparisons. Each full-path sample checked the exact merged bytes for all 100 files. The raw elapsed times in milliseconds follow in pair order.

```text
Baseline  186.824 191.609 195.623 192.264 190.154 190.946 194.082 189.992 192.070 193.128
Candidate 111.378 113.809 116.476 117.338 114.761 112.017 114.801 114.494 112.877 111.602
```

The original and optimized Rust mergers returned equal bytes or equal errors for 5,088,448 generated triples. Inputs included empty lines, non-ASCII text, CRLF, missing final LF, NUL, and invalid UTF-8. The shared merge fixture now covers Unicode line separators inside an LF-delimited line. The Rust suite also covers the invalid UTF-8 whole-file conflict path.

`make size-check` first reported 361 npm entries against the 360 budget. Consolidating the registry signature checks into the signature module reduced the pack to 359 entries. The repeated size check passed.

`cargo test --locked --workspace -- --test-threads=1` passed 637 tests with 23 ignored. `bundle exec rspec` passed 411 examples under Ruby 4.0.7 with its own gem directory. `npm test --prefix npmjs/pray-core` passed 280 tests. `cargo clippy --workspace --all-targets -- -D warnings`, `cargo fmt --all --check`, `make loc-check`, `make size-check`, and `git diff --check` passed.

## Source

- [Earlier calibration](20261106152100_pressure-optimize-iterations.md)
- [RFC 0114](../../rfcs/0114-package-upstream.md)
- `scripts/pressure-bench.rb`
- `scripts/pressure-ceilings.json`
- `make pressure-bench`
