# Compatibility stage profile

## Participants

Andrei Makarov

## Decisions

Keep the [version 2 gate](../../scripts/pressure-ceilings.json) visible and unchanged. Both full runs failed. Keep the 50 measured iterations and five warmups. The 100-package load has no checked-in limits. This is diagnostic work on the legacy compatibility workload. No budget proposal, optimization acceptance or change to the analysis algorithm.

## Effects

Worktree at `1677202` plus local prayer input and text analysis changes. All runs used the same Darwin arm64 host, Rust 1.99.1 release, Ruby 4.0.7 and Node 22.14.0. The first full run was 2026-12-20 17:32:44–17:33:05 UTC. The confirmation ran 17:35:18–17:35:39 UTC and the isolated processes 17:35:39–17:35:56 UTC. Five samples per cell with rotated order. Local fixture only, network `not_in_scope`, memory `process_lifetime`. Input / rendered output bytes were 278 / 48, 2,573 / 489 and 25,523 / 4,899 for 1, 10 and 100 packages respectively.

### Gate remains red

Both `make` invocations exited 2. Twelve failures repeated across both runs. The npm one-package wall median moved from 16.75 to 18.30 ms across the 17 ms ceiling. The current gate compares medians. All six gated resolve p95 medians passed. The other three stage p95 values are observations only.

Each cell gives the first median / confirmation median / checked-in ceiling. A dash means no ceiling.

| Client | Packages | Wall ms | CPU ms | Peak RSS bytes | Resolve p95 µs |
| --- | --- | --- | --- | --- | --- |
| rust | 1 | 4.42 / 4.42 / 3 | 4.42 / 4.42 / 3 | 8077312 / 8077312 / 4371252 | 80.25 / 80.0 / 114 |
| rust | 10 | 33.96 / 34.7 / 13 | 33.9 / 34.64 / 13 | 8454144 / 8454144 / 5143757 | 719.12 / 733.75 / 807 |
| rust | 100 | 329.87 / 341.75 / – | 329.61 / 341.5 / – | 11255808 / 11075584 / – | 6913.96 / 7047.88 / – |
| ruby | 1 | 25.13 / 28.39 / 16 | 25.12 / 28.35 / 16 | 33538048 / 33652736 / 37513626 | 607.38 / 734.88 / 2038 |
| ruby | 10 | 166.72 / 182.42 / 84 | 166.68 / 181.85 / 84 | 34029568 / 33816576 / 38097716 | 2021.5 / 2501.0 / 4672 |
| ruby | 100 | 1686.63 / 1711.13 / – | 1685.21 / 1706.79 / – | 36732928 / 37322752 / – | 21288.67 / 21225.42 / – |
| npm | 1 | 16.75 / 18.3 / 17 | 26.62 / 28.46 / 30 | 70615040 / 70631424 / 81791386 | 454.75 / 525.75 / 1320 |
| npm | 10 | 78.22 / 82.06 / 42 | 130.46 / 135.78 / 71 | 83869696 / 80855040 / 87801856 | 1500.38 / 1564.71 / 3039 |
| npm | 100 | 552.47 / 611.59 / – | 781.6 / 861.34 / – | 110870528 / 110575616 / – | 9439.42 / 10887.88 / – |

### Isolated processes

Each process loads the normal fixture and performs one initial resolve and render for the output digest. The new benchmark-only `--profile-stage` selector then runs just one repeated operation. The `setup` control skips all timed loops. Its reported elapsed and CPU figures cover the reporting tail only. The timer starts after setup. Stage wall and process CPU include the warmup calls, measurement loop and reporting overhead. p95 uses the 50 measured calls only. All 150 observations agreed with the full run's fixture sizes and rendered digests. The driver also verifies stage names, workload and Rust peak ordering.

Medians below are per fresh process. Times for separate processes cannot be added to reconstruct a complete run. Resolve parses the manifest again and reads local packages. Separate processes also change cache warmth, JIT work and collection timing. Peak RSS includes runtime and setup in every row.

| Client | Packages | Loop | Wall ms | CPU ms | p95 µs | Peak RSS bytes |
| --- | --- | --- | --- | --- | --- | --- |
| rust | 1 | setup | 0.0 | 0.0 | – | 7192576 |
| rust | 1 | parse | 0.16 | 0.16 | 4.42 | 7454720 |
| rust | 1 | resolve | 4.11 | 4.11 | 86.46 | 7798784 |
| rust | 1 | render | 0.11 | 0.1 | 3.04 | 7372800 |
| rust | 1 | lock | 0.28 | 0.28 | 6.79 | 7618560 |
| rust | 10 | setup | 0.0 | 0.0 | – | 7667712 |
| rust | 10 | parse | 0.71 | 0.71 | 14.29 | 7929856 |
| rust | 10 | resolve | 31.69 | 31.68 | 680.29 | 8208384 |
| rust | 10 | render | 0.64 | 0.64 | 12.58 | 7766016 |
| rust | 10 | lock | 1.6 | 1.6 | 30.58 | 8044544 |
| ruby | 1 | setup | 0.01 | 0.01 | – | 31604736 |
| ruby | 1 | parse | 3.53 | 3.53 | 107.96 | 31719424 |
| ruby | 1 | resolve | 18.86 | 18.8 | 904.71 | 32686080 |
| ruby | 1 | render | 0.44 | 0.43 | 10.54 | 31653888 |
| ruby | 1 | lock | 6.78 | 6.74 | 179.42 | 32014336 |
| ruby | 10 | setup | 0.02 | 0.01 | – | 31850496 |
| ruby | 10 | parse | 20.56 | 20.52 | 628.0 | 32423936 |
| ruby | 10 | resolve | 111.6 | 111.38 | 2389.79 | 33865728 |
| ruby | 10 | render | 2.64 | 2.63 | 71.08 | 32653312 |
| ruby | 10 | lock | 46.7 | 46.7 | 969.54 | 32407552 |
| npm | 1 | setup | 0.35 | 0.33 | – | 67141632 |
| npm | 1 | parse | 3.02 | 6.65 | 91.58 | 68567040 |
| npm | 1 | resolve | 14.1 | 22.56 | 357.75 | 68763648 |
| npm | 1 | render | 1.28 | 1.27 | 24.08 | 67387392 |
| npm | 1 | lock | 1.96 | 1.95 | 29.21 | 67321856 |
| npm | 10 | setup | 0.41 | 0.39 | – | 69877760 |
| npm | 10 | parse | 6.93 | 16.82 | 278.17 | 73433088 |
| npm | 10 | resolve | 68.65 | 108.07 | 1634.96 | 78757888 |
| npm | 10 | render | 2.64 | 3.29 | 39.38 | 70631424 |
| npm | 10 | lock | 7.32 | 14.62 | 170.75 | 72974336 |

- At ten packages, repeated resolution alone exceeded each client's full wall and CPU budget. The resolve p95 limit measures one invocation. A passing p95 can coexist with an aggregate overrun. Start investigation with the work repeated on every resolution, including catalog and package reads, parsing, and hashing. These observations cannot assign time to a particular subroutine.
- Ruby lock construction and serialization took 46.70 ms wall at ten packages. Investigate it separately after resolution. Rust and npm render timings were far below their full workload totals.
- The Rust setup controls sampled peak RSS before fixture creation, after writing the fixture, after first resolution and after first render. The first checkpoint was 6,160,384 bytes on every run, already above both limits. This puts a lower bound on the observed process peak for this executable and host. It cannot identify an allocator or measured stage as the cause. Never subtract two high-water marks to estimate stage allocations.

| Rust packages | Start | Fixture | Resolved | Rendered |
| --- | --- | --- | --- | --- |
| 1 | 6160384 | 6258688 | 7127040 | 7176192 |
| 10 | 6160384 | 6373376 | 7585792 | 7651328 |

### Reproduction

Run at the workspace root. The full gate is authoritative. Capture its JSON and preserve its failing status even when running the diagnostic afterward.

```sh
ruby scripts/pressure-bench.rb --self-test
cargo build --locked --release -p pray-bench --example compat_bench
PRAY_BENCH_PACKAGES=10 PRAY_BENCH_ITERATIONS=50 PRAY_BENCH_WARMUP=5 target/release/examples/compat_bench --profile-stage=setup
work=$(mktemp -d)
status=0
PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json" > "$work/gate.json" || status=$?
if [ "$status" -ne 0 ]; then
  ruby usr/scripts/compat-stage-profile.rb "$work/gate.json" > "$work/stages.json" || exit "$status"
fi
exit "$status"
```

The first run used `PRAY_PRESSURE_SAMPLES=5 make pressure-bench PRESSURE_ARGS="--gate --json"`. The confirmation used the silent make form above. The self-test distinguished 9.5, 100584.04, 20 and 4714.04 µs p95 from 3.5 ms elapsed and 2.25 ms CPU. The initial direct ten-package compatibility probe gave 15.21, 574.79, 11.08 and 37.92 µs with 33.24 ms wall and 32.95 ms CPU. The driver rejected unmodified benchmarks that printed four stages when one was requested, then rejected missing Rust memory checkpoints before those were added.

### Validation

- `cargo fmt --check` and `cargo clippy --locked -p pray-bench --example compat_bench -- -D warnings` passed.
- `cargo test --locked -p pray-bench` passed one test and skipped ten scaling checks. `GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false cargo test --locked -p pray-bench -- --ignored --test-threads=1` passed those ten. These scaling checks do not enforce the absolute compatibility ceilings.
- `cd rubygems/pray-cli && bundle exec rubocop --cache false --format simple benchmarks/compat_bench.rb` passed. `node --check npmjs/pray-cli/scripts/compat-bench.mjs` and `ruby -c usr/scripts/compat-stage-profile.rb` passed.
- `make loc-check` reported 174 warnings and zero failures. `git diff --check` passed. `shasum -a 256 scripts/pressure-ceilings.json` returned the same digest before and after the study.

### Raw observations

<details>
<summary>Five samples per series in observation order</summary>

Full runs A and B. Columns after the package count give wall and CPU ms, peak RSS bytes and parse, resolve, render and lock p95 µs.

```text
A rust 1 8.14,4.26,4.32,4.55,4.42 8.14,4.26,4.32,4.55,4.42 8077312,8077312,8060928,8077312,8060928 7.46,6.88,4.46,4.0,4.33 167.33,73.79,74.42,103.83,80.25 2.58,1.46,2.54,1.5,1.42 9.0,4.54,4.42,4.83,4.42
A rust 10 32.12,31.8,35.17,33.96,34.1 32.1,31.8,34.89,33.9,33.98 8437760,8421376,8486912,8454144,8519680 14.08,13.38,24.04,13.83,14.33 581.12,566.04,813.04,719.12,788.62 11.25,10.92,14.08,11.25,11.08 31.67,27.96,39.83,50.88,47.29
A rust 100 321.7,350.98,329.87,342.07,324.7 320.48,350.41,329.61,341.66,324.24 10960896,11190272,11321344,11337728,11255808 122.17,121.5,116.33,117.75,123.08 6100.21,7285.0,6913.96,7081.29,6667.29 125.29,123.75,121.58,138.04,132.29 297.83,311.88,292.25,341.79,295.5
A ruby 1 25.13,24.84,24.59,25.67,28.22 25.12,24.82,24.59,25.57,28.17 33456128,32833536,33538048,33751040,33898496 86.92,85.25,109.42,96.5,128.83 537.08,744.96,534.88,607.38,655.04 18.71,6.54,13.62,11.08,40.17 123.12,131.46,131.75,118.46,137.71
A ruby 10 166.42,169.77,166.04,166.72,177.24 166.37,169.73,165.97,166.68,177.13 33767424,34029568,34439168,33734656,34390016 509.17,588.21,695.21,685.5,628.42 2028.54,2012.71,2017.08,2021.5,2469.54 76.92,103.38,88.54,71.71,79.83 959.25,1002.83,879.92,896.71,941.83
A ruby 100 1689.42,1686.63,1613.81,1687.08,1672.49 1687.27,1685.21,1612.18,1685.43,1666.43 36651008,38469632,38027264,36700160,36732928 3958.25,3405.21,3365.0,3776.5,3348.04 21288.67,23997.83,19824.0,21089.75,21304.54 642.96,531.12,562.42,523.38,553.42 8794.71,8480.29,8188.04,8661.33,8513.04
A npm 1 16.75,18.95,16.38,16.3,18.22 26.62,29.5,25.77,25.82,28.17 70352896,70631424,70402048,70615040,70860800 92.33,81.63,91.17,80.71,94.38 357.92,564.33,410.63,454.75,487.46 21.13,25.92,28.83,24.33,24.38 27.58,35.46,27.67,28.17,27.83
A npm 10 78.17,78.22,76.76,83.81,80.97 129.89,130.46,128.17,137.45,134.59 83869696,83836928,83836928,84180992,84262912 287.71,220.08,279.54,291.0,301.25 1500.38,1366.0,1368.25,1744.33,1814.29 32.71,38.17,39.33,45.13,43.92 121.46,193.75,157.08,124.38,159.25
A npm 100 552.47,551.37,552.27,590.09,615.23 780.54,776.28,781.6,828.75,850.65 110477312,109953024,110870528,112656384,110919680 824.83,770.38,745.92,767.38,700.67 9439.42,9313.5,9204.96,10469.79,11227.79 225.0,220.58,219.63,251.92,228.88 773.38,865.29,838.29,873.21,930.29
B rust 1 6.42,4.38,4.42,4.4,4.42 6.42,4.38,4.42,4.4,4.42 8060928,8159232,8093696,8077312,8060928 6.83,5.08,3.88,4.79,3.83 138.92,80.0,77.5,87.38,77.29 1.96,1.46,2.5,1.5,1.88 6.92,4.79,5.46,4.96,4.79
B rust 10 34.7,33.0,36.84,35.48,32.87 34.64,32.99,36.65,35.45,32.86 8372224,8355840,8568832,8454144,8503296 13.46,12.88,16.62,20.88,14.42 761.21,596.0,733.75,782.96,594.0 11.17,14.75,10.96,14.96,15.17 28.29,32.71,42.46,34.0,30.83
B rust 100 341.75,340.69,350.57,340.96,360.3 341.5,340.31,349.97,340.26,359.69 11059200,11026432,11272192,11075584,11337728 121.5,117.83,122.42,125.25,120.42 7047.88,7335.54,7326.79,6258.38,6886.17 127.38,134.62,143.92,135.88,131.88 312.54,316.46,305.75,318.04,337.54
B ruby 1 25.05,25.09,28.56,28.39,29.17 25.04,25.08,28.35,28.35,29.01 34308096,33652736,33161216,33669120,32686080 110.5,97.25,161.83,101.92,100.5 567.5,663.29,860.21,866.0,734.88 8.46,12.71,8.12,13.58,8.38 118.25,125.29,133.75,133.08,132.25
B ruby 10 182.42,169.23,185.13,188.07,178.23 181.85,169.18,184.14,187.57,177.83 33767424,33898496,33783808,34291712,33816576 912.17,650.21,665.38,619.75,588.12 2649.33,2052.0,2501.0,2675.83,2197.46 73.71,81.96,62.67,92.12,108.79 944.88,1017.04,987.75,1165.83,1005.71
B ruby 100 1711.13,1682.0,1716.59,1688.16,1721.75 1706.79,1680.06,1712.72,1684.47,1718.63 36945920,37552128,37470208,37027840,37322752 3881.75,3645.67,3580.62,3648.79,3492.79 20732.0,21402.71,21225.42,20989.21,22107.21 543.0,542.79,555.96,539.0,530.54 9583.04,8210.58,8624.08,8267.83,8748.92
B npm 1 19.98,18.3,16.71,18.44,16.93 28.8,28.65,26.02,28.46,26.77 70696960,70582272,70631424,70811648,70565888 92.83,91.96,86.46,80.54,79.88 638.96,492.42,459.88,592.42,525.75 22.88,34.75,22.17,25.25,22.17 27.33,29.5,29.25,29.46,28.96
B npm 10 86.62,79.52,82.06,89.2,78.14 142.62,132.63,135.78,149.59,129.59 80855040,80510976,84066304,80871424,80216064 253.33,236.63,297.46,327.71,249.46 1698.46,1564.71,1457.67,1829.79,1471.42 82.88,42.17,39.42,56.92,36.25 134.33,129.04,227.33,147.21,141.21
B npm 100 642.18,570.64,611.59,617.65,584.75 892.96,799.4,862.59,861.34,823.6 112295936,110149632,110575616,110526464,111902720 809.92,721.33,739.54,738.75,787.96 11720.92,10164.29,10887.88,11459.08,10409.88 296.04,207.58,218.83,262.21,258.46 949.67,876.58,808.0,862.04,792.63
```

Isolated runs. Columns after the loop name give wall and CPU ms, peak RSS bytes and loop p95 µs. Rust setup rows append pre-fixture, fixture, resolved and rendered peaks in bytes.

```text
rust 1 setup 0.0,0.0,0.0,0.0,0.0 0.0,0.0,0.0,0.0,0.0 7192576,7192576,7159808,7176192,7192576 - 6160384,6160384,6160384,6160384,6160384 6258688,6275072,6258688,6258688,6258688 7127040,7127040,7094272,7110656,7127040 7176192,7176192,7143424,7159808,7176192
rust 1 parse 0.16,0.16,0.17,0.15,0.18 0.15,0.16,0.17,0.15,0.18 7487488,7471104,7454720,7421952,7438336 3.96,4.46,4.67,3.67,4.42
rust 1 resolve 3.9,4.23,4.11,4.0,4.16 3.9,4.22,4.11,3.99,4.15 7880704,7798784,7847936,7766016,7782400 76.96,86.46,112.79,81.58,107.38
rust 1 render 0.1,0.11,0.11,0.12,0.11 0.1,0.1,0.1,0.12,0.1 7372800,7356416,7372800,7372800,7356416 3.21,2.58,2.92,3.29,3.04
rust 1 lock 0.28,0.27,0.27,0.3,0.29 0.28,0.27,0.27,0.3,0.28 7618560,7602176,7651328,7634944,7618560 6.33,6.79,6.88,8.96,6.62
rust 10 setup 0.0,0.0,0.0,0.0,0.0 0.0,0.0,0.0,0.0,0.0 7651328,7634944,7684096,7716864,7667712 - 6160384,6160384,6160384,6160384,6160384 6356992,6373376,6356992,6406144,6373376 7585792,7569408,7569408,7667712,7602176 7634944,7618560,7667712,7700480,7651328
rust 10 parse 0.73,0.69,0.71,0.74,0.69 0.73,0.69,0.71,0.74,0.69 7913472,7897088,7929856,7929856,7929856 15.67,14.29,14.21,15.29,14.21
rust 10 resolve 33.36,31.82,31.69,31.12,31.42 33.35,31.73,31.68,31.11,31.38 8208384,8142848,8208384,8159232,8241152 794.5,680.29,582.96,606.54,776.62
rust 10 render 0.65,0.62,0.64,0.67,0.63 0.65,0.62,0.64,0.67,0.63 7733248,7766016,7766016,7782400,7782400 12.58,11.67,12.58,13.25,11.0
rust 10 lock 1.63,1.72,1.58,1.58,1.6 1.63,1.72,1.58,1.58,1.6 8044544,8093696,8028160,8044544,8077312 32.46,37.25,29.21,28.46,30.58
ruby 1 setup 0.01,0.02,0.01,0.02,0.01 0.01,0.01,0.01,0.01,0.01 31866880,31178752,31604736,30998528,31637504 -
ruby 1 parse 3.53,3.47,3.46,4.21,3.63 3.53,3.47,3.46,4.15,3.63 31604736,31719424,32047104,31604736,31866880 107.58,107.96,111.25,122.08,101.67
ruby 1 resolve 20.23,21.0,18.2,17.2,18.86 20.21,20.81,18.17,17.1,18.8 32686080,32702464,32538624,32522240,32833536 904.71,1046.25,791.42,1111.0,800.83
ruby 1 render 0.38,0.44,0.58,0.47,0.43 0.38,0.43,0.56,0.47,0.43 31653888,31424512,31801344,31866880,31637504 7.38,12.96,9.67,10.92,10.54
ruby 1 lock 6.78,6.52,6.85,6.94,6.71 6.74,6.51,6.85,6.93,6.71 32014336,31719424,32063488,32423936,31997952 180.96,179.42,167.96,164.54,199.38
ruby 10 setup 0.02,0.02,0.01,0.02,0.01 0.01,0.01,0.01,0.01,0.01 31981568,31883264,31719424,31850496,31375360 -
ruby 10 parse 20.56,20.14,21.31,20.29,20.76 20.52,20.14,21.3,20.26,20.75 32030720,32276480,32423936,32555008,32489472 712.92,669.58,537.67,628.0,520.21
ruby 10 resolve 111.6,107.76,113.9,113.96,109.32 111.38,107.73,113.73,113.89,108.85 33472512,33865728,33882112,34127872,33832960 2799.21,2361.08,2389.79,2358.42,2403.75
ruby 10 render 2.64,3.5,2.43,3.71,2.59 2.63,3.5,2.42,3.7,2.58 32653312,32243712,32997376,32653312,32849920 71.08,99.92,55.75,99.96,52.62
ruby 10 lock 46.55,46.7,46.95,45.95,47.65 46.52,46.7,46.92,45.94,47.63 32227328,32423936,32407552,32129024,32735232 1081.29,969.54,1012.46,956.17,940.33
npm 1 setup 0.37,0.32,0.35,0.35,0.31 0.34,0.31,0.33,0.33,0.3 67108864,67354624,67076096,67141632,67338240 -
npm 1 parse 3.0,3.03,3.02,3.19,3.02 6.65,6.55,6.7,6.94,6.59 68435968,68485120,68567040,69091328,69320704 98.33,94.54,88.13,91.58,91.33
npm 1 resolve 13.25,14.45,13.4,14.1,14.7 21.58,23.87,21.8,22.56,23.75 68698112,68878336,68632576,68763648,69763072 357.75,335.63,348.54,541.13,425.54
npm 1 render 1.36,1.22,1.3,1.28,1.22 1.34,1.21,1.28,1.27,1.21 67387392,67141632,67469312,67387392,67584000 25.33,22.96,24.21,24.08,22.5
npm 1 lock 2.1,1.87,2.25,1.96,1.91 2.09,1.86,2.24,1.95,1.9 67321856,67059712,67616768,67239936,68288512 28.92,29.0,33.17,29.38,29.21
npm 10 setup 0.44,0.41,0.38,0.41,0.35 0.42,0.39,0.36,0.39,0.34 69959680,69943296,69763072,69877760,69648384 -
npm 10 parse 7.37,6.93,6.91,6.93,7.19 17.6,16.82,16.64,16.42,16.98 73547776,73334784,73449472,73269248,73433088 275.17,299.04,293.17,278.17,243.33
npm 10 resolve 68.99,65.7,68.65,66.9,75.93 108.48,104.49,108.07,106.17,119.4 74645504,78757888,74153984,81788928,81952768 1634.96,1459.29,1759.29,1446.88,2020.13
npm 10 render 2.64,2.33,2.66,2.59,2.89 3.32,2.59,3.29,3.17,3.64 70582272,71090176,70631424,70516736,70811648 52.13,35.83,39.38,38.46,49.71
npm 10 lock 7.62,7.23,7.32,7.41,7.21 15.09,14.31,14.63,14.62,14.28 72826880,73105408,72974336,72843264,73187328 181.17,181.75,170.75,164.5,165.5
```

</details>

## Next

The [follow-up measurements](../reviews/20261220211656_loaded-forms-and-resolution-cost.md#repeated-resolution-below-the-operation-boundary) cover repeated package work and matched Rust startup controls. The gate remains red. Preserve the existing absolute budgets and investigate the Ruby lock stage separately.

## Source

- [Earlier compatibility gate and analysis measurements](20261220183641_text-analysis.md#existing-compatibility-gate)
- [Benchmark driver](../../scripts/pressure-bench.rb) and [isolated stage driver](../../usr/scripts/compat-stage-profile.rb)
- [Rust](../../crates/pray-bench/examples/compat_bench.rs), [Ruby](../../rubygems/pray-cli/benchmarks/compat_bench.rb) and [Node](../../npmjs/pray-cli/scripts/compat-bench.mjs) probes
