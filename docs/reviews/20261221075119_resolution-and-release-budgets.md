# Resolution and release budgets for 1.31.0

## Participants

Andrei Makarov

## Decisions

Keep the release open. Both full compatibility runs failed. All five size measurements exceeded the existing limits. No budget changes, dependency changes or release actions. Isolated resolution and startup measurements explain costs. The isolated lock measurement has no role in this decision.

## Effects

Local working tree at `1677202` with the uncommitted 1.31.0 changes. Darwin arm64, Rust 1.99.1 release, Ruby 4.0.7, Node 22.14.0, npm 10.9.2. Measurements on December 21, 2026 in UTC. The fixture uses explicit local paths, one specification and one two-byte export per package. Network `not_in_scope`. Wall and CPU totals include warmup. CPU is the resource proxy. RSS is the process-lifetime peak.

### Full compatibility gate

The first run at 07:51:19 to 07:51:46 missed 18 limits. The confirmation at 07:54:28 to 07:54:56 missed 16. The same 16 failed twice. All clients exceeded wall and CPU budgets at both gated loads. Rust also exceeded both RSS and both resolve p95 limits. Ruby and npm crossed the ten-package resolve p95 limits only in the first run.

Each cell is first median / confirmation median / existing ceiling. Five fresh processes per client and load in rotated order, five warmups and 50 measured iterations per operation. The gate uses the median of process-level measurements. At 100 packages there is no checked-in ceiling.

```text
client count wall_ms             cpu_ms              peak_rss_bytes                resolve_p95_us
rust       1 6.67/6.13/3         6.65/6.09/3         8077312/8060928/4371252       129.79/156.71/114
rust      10 52.49/46.15/13      51.06/45.75/13      8454144/8437760/5143757       1389.75/1316.67/807
ruby       1 31.99/32.23/16      30.76/31.49/16      33243136/33390592/37513626    1175.29/1111.17/2038
ruby      10 186.16/179.66/84    177.33/174.91/84    35586048/35225600/38097716    5190.54/3378.25/4672
npm        1 22.12/22.31/17      33.54/33.70/30      70893568/70860800/81791386    696.88/610.38/1320
npm       10 131.71/103.24/42    186.50/164.17/71    84262912/84312064/87801856    3696.04/2162.29/3039
```

### Repeated resolution

The diagnostic at 07:53:15 to 07:54:18 alternated 45 original and 45 instrumented processes. All matched the first gate's workload, byte counts and rendered digests. Initial setup is excluded. Each instrumented process recorded 55 manifest reads with parsing, then 55, 550 or 5500 calls each to specification discovery, specification read, specification parse and declared file load at 1, 10 or 100 packages respectively. That is one of each per package per resolution on average. No evidence of a duplicate pass inside one resolution. The counts measure logical calls, not physical disk reads.

Medians in ms per process for 55 resolutions. The original and timed columns are wall times for the isolated resolve loop. Other columns are separate intervals in the timed copy. Manifest includes reading and parsing the Prayfile. Read and parse refer only to the prayspec. Files includes loading the declared export. Rust decodes UTF-8 during the read, Node during parsing, and Ruby sets the encoding during the read. Intervals include language-specific validation. Independent medians need not sum to elapsed time.

```text
client count original   timed manifest    root discover    read   parse   files
rust       1     8.44    9.98    1.767   0.655    1.903   1.466   0.209   1.907
rust      10    62.22   63.77    2.571   5.972   18.881  15.198   1.734  16.315
rust     100   576.81  613.64    9.413  55.674  163.855 149.221  16.275 183.420
ruby       1    30.71   26.24    6.163   1.053    2.811   2.505   6.605   3.859
ruby      10   170.30  169.74   27.886  10.480   25.159  22.413  40.786  27.169
ruby     100  1875.33 1725.24  234.909 100.795  247.282 251.873 369.748 323.314
npm        1    20.34   25.70    5.109   1.285    2.338   2.817   3.487   3.861
npm       10   108.79  137.05   10.349  11.178   20.969  25.632  15.755  32.139
npm      100   931.82  968.12   39.460  91.073  202.409 212.534  89.815 256.339
```

At ten packages the unmodified resolution loop alone exceeded each client's entire four-operation wall and CPU budgets. Original CPU medians were 56.27, 161.22 and 147.44 ms for Rust, Ruby and npm. Root lookup, discovery, specification reads and file loading together accounted for 87.0%, 49.9% and 66.4% of timed wall respectively. Specification parsing accounted for 3.0%, 23.8% and 11.9%. Shares are medians of per-process ratios. Probe overhead and scheduling affect the observations. For example, Ruby specification reads ranged from 17.461 to 124.717 ms at this load.

### Process memory

All 20 Rust samples at the two gated loads exceeded their RSS ceilings. All 40 Ruby and npm samples at those loads were within theirs. The separate setup control ran 45 fresh processes at 07:54:18 to 07:54:27. It includes one initial resolution and render, with no repeated loop. Medians in bytes follow. The final column is the second full run.

```text
client count setup_peak full_peak
rust       1    7258112   8060928
rust      10    7700480   8437760
rust     100    9011200  11550720
ruby       1   31768576  33390592
ruby      10   31965184  35225600
ruby     100   33472512  39682048
npm        1   67584000  70860800
npm       10   70123520  84312064
npm      100   73400320 111263744
```

In 30 original Rust starts across both diagnostics, the minimum pre-fixture peak was 6160384 bytes. That already exceeds the larger 5143757-byte ceiling. The 90 rotating startup controls included 15 observations per binary. Median peak on entry was 1949696 bytes for the plain executable, 5423104 with CoreFoundation alone, 5849088 with Security alone and 5849088 for the short control linked like the benchmark. The driver verified direct links with `otool -L`. The two individual framework controls each crossed both limits before package work. These are high-water marks on this host. They do not measure memory owned by any single library. Optimizing the resolver alone cannot clear these RSS limits with this startup footprint.

### Package sizes

The 1.30.0 comparison is a local build from commit `1677202`. Both trees used the same host, toolchains and limits. The comparison tree passed every size limit. The current working tree exceeded all five. Units are bytes except for npm entry count.

```text
artifact             1.30.0   1.31.0    limit   growth     over
Rust CLI            9482112  9734608  9500000   252496   234608
Ruby gem             144384   158720   147456    14336    11264
npm core packed      163210   181750   163840    18540    17910
npm core unpacked    694909   764143   700000    69234    64143
npm core entries        383      417      400       34       17
```

- Rust had 17888 bytes of space left at HEAD. The Mach-O `__TEXT,__text` section grew from 7776836 to 8017924 bytes, a 241088-byte increase. The `__TEXT,__cstring` section grew by 1429 bytes. Investigate compiled code first. Section counts cannot assign the increase to a feature. Only on-disk binary length counts against the ceiling.
- The Ruby gem gained 13 files and removed none. Their uncompressed contents total 47461 bytes. Analysis and its CLI command contributed 24323, input handling and the literal parser 18556, the two lock helpers 4582. Total uncompressed file bytes increased by 51744 including existing file changes. These figures cannot assign shares of the compressed overrun.
- npm core gained 17 JavaScript files and 17 matching declarations and removed none. The complete package grew by 53291 JavaScript bytes, 14426 declaration bytes and 1517 other bytes. Seven new analysis modules account for 14 entries and 36044 unpacked bytes. The CLI imports `pray-core/analysis/index.js`. The two existing `render-test-package` files total 925 bytes and have test consumers in both packages. Even excluding those files would leave 415 entries and 763218 bytes. Preserve published imports when considering packaging changes.

### Reproduction and checks

Run from the repository root on Darwin with build dependencies installed. Local files in `tmp/resolution-20261221` contain the reports and temporary measurement scripts. The following commands describe the underlying checks.

- `ruby scripts/pressure-bench.rb --self-test` passed. `PRAY_BENCH_PACKAGES=10 PRAY_BENCH_ITERATIONS=50 PRAY_BENCH_WARMUP=5 target/release/examples/compat_bench` returned stage p95 values 16.42, 1008.33, 15.25 and 39.17 us for manifest parse, resolve, render and lock. Wall was 42.80 ms and CPU 41.76 ms.
- `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` exited 2 twice. Save stdout separately as `gate.json` and `check.json`. Both reports agreed on workloads, input and output sizes, and rendered digests. Input / output bytes were 278 / 48, 2573 / 489 and 25523 / 4899. Evaluating the saved summaries against the checked-in limits reproduced both failure lists.
- `ruby usr/scripts/compat-resolution-profile.rb tmp/resolution-20261221/gate.json` passed count, workload, interval and linkage checks. `cargo tree --locked --offline -p pray-bench -i security-framework` traced the framework dependency through the platform verifier, reqwest and pray-core.
- `ruby tmp/resolution-20261221/setup.rb` ran `target/release/examples/compat_bench --profile-stage=setup`, `ruby rubygems/pray-cli/benchmarks/compat_bench.rb --profile-stage=setup` and `node npmjs/pray-cli/scripts/compat-bench.mjs --profile-stage=setup` at each load with the gate's iteration and warmup settings. All 45 matched the fixture.
- `make size-check` exited 2 at the first overrun. `ruby tmp/resolution-20261221/sizes.rb` measured all artifacts between 07:54:57 and 07:56:20. For the comparison it extracted `git archive 1677202 Cargo.toml Cargo.lock rust-toolchain.toml crates npmjs/pray-core npmjs/package.json npmjs/package-lock.json rubygems/pray-cli` into an empty temporary directory and linked the existing `npmjs/node_modules`. The Rust comparison build used an empty target directory. The working tree reused its release build. Build times are not comparable.
- Both trees ran `cargo build --offline --release --locked -p pray-cli` and `size -m target/release/pray`. In `rubygems/pray-cli`, `gem build pray-cli.gemspec --output "$gem_path"` built each gem at its own temporary path. In `npmjs/pray-core`, `npm run --silent build` then `npm pack --dry-run --json --ignore-scripts` reported sizes and file lists. The npm file sums and counts matched the reports. `ruby tmp/resolution-20261221/breakdown.rb` compared those lists and the file sets from both gem specifications.

### Measurements

Five samples per series in observation order. Times in ms, peaks in bytes and stage p95 in us. A and B are full runs. Only these full runs are evaluated against the compatibility limits.

```text
run client load wall cpu peak_rss parse resolve render lock
A rust 1 6.38,5.73,10.54,7.11,6.67 6.33,5.71,7.5,6.81,6.65 8060928,8110080,8077312,8077312,8060928 10.08,5.25,5.42,4.25,4.75 113.62,109.88,394.62,213.83,129.79 1.67,1.67,6.04,3.29,5.33 5.33,5.29,5.62,5.58,5.75
A rust 10 55.09,52.12,52.49,48.67,67.68 49.27,51.06,51.16,48.14,54.69 8486912,8454144,8454144,8503296,8306688 15.21,15.25,17.21,16.21,14.46 1389.75,1461.46,1107.29,1136.08,2445.0 12.38,13.83,12.54,14.33,50.5 35.58,32.5,34.79,39.88,52.58
A rust 100 470.87,523.0,630.11,434.88,824.16 455.17,476.55,487.16,428.14,546.13 11255808,11780096,11550720,11386880,10911744 136.75,183.62,147.96,123.96,289.92 10898.67,14443.17,23833.38,8362.54,68785.17 126.75,136.42,2816.96,146.04,144.42 351.21,346.83,1198.75,401.17,362.83
A ruby 1 32.68,28.02,31.99,34.19,27.45 31.65,27.58,30.76,31.93,27.31 33259520,33161216,33193984,33243136,33243136 109.5,106.5,112.67,107.67,111.42 1331.46,923.29,1175.29,1240.17,944.08 10.58,7.46,45.46,8.08,9.33 22.83,21.71,22.17,24.79,19.71
A ruby 10 219.1,176.17,312.11,186.16,182.04 184.68,171.02,208.5,169.37,177.33 35586048,35651584,34750464,35962880,34947072 1515.75,1118.38,1573.54,1352.17,956.5 8075.62,3592.25,11112.67,5190.54,3576.58 149.17,133.17,92.04,90.0,107.5 112.5,149.42,107.71,113.08,134.79
A ruby 100 1627.43,1662.1,1767.05,1729.94,1766.25 1569.29,1590.88,1636.71,1625.67,1616.33 38813696,40534016,37388288,38027264,35094528 5652.46,4598.04,11263.33,6081.75,13352.67 32686.5,31893.92,37465.62,32434.96,35227.92 646.62,656.67,676.38,719.04,712.08 950.29,1001.25,946.38,934.75,1321.12
A npm 1 21.2,22.28,49.1,20.88,22.12 32.86,33.54,46.37,32.04,33.93 70615040,70942720,70909952,70893568,70811648 95.42,114.79,97.42,92.33,95.25 708.42,696.88,3543.96,466.54,603.54 32.33,56.25,25.88,24.29,26.67 30.88,35.83,31.71,40.33,134.83
A npm 10 113.12,131.71,181.08,153.49,103.15 170.73,186.5,196.05,202.74,164.34 84590592,83935232,84164608,84262912,84328448 309.67,405.25,303.46,317.75,347.33 2615.08,3696.04,7786.75,4997.17,2141.71 89.54,62.21,66.71,39.0,65.0 222.5,263.5,305.25,153.13,194.29
A npm 100 794.61,914.36,901.62,816.85,828.36 1025.88,1102.66,1073.55,1055.86,1055.99 113917952,112148480,110804992,112492544,112459776 950.75,922.08,907.29,1188.71,2974.5 16597.96,22302.0,18346.71,20681.0,16959.04 296.79,919.54,244.58,307.25,292.08 1019.33,2005.71,1057.67,1146.92,1401.5
B rust 1 6.52,7.44,4.98,6.13,5.24 6.29,7.12,4.98,6.09,5.18 8044544,8060928,8093696,8044544,8077312 4.33,4.21,4.42,3.83,4.75 173.54,266.83,87.96,156.71,111.29 1.96,1.92,2.0,1.75,1.67 5.92,5.54,5.54,5.54,5.33
B rust 10 92.11,43.18,164.88,46.15,43.89 82.12,42.51,73.12,45.75,43.72 8421376,8421376,8486912,8454144,8437760 15.25,16.25,102.71,16.46,14.5 2703.33,965.54,7949.71,1316.67,1130.92 14.96,13.54,14.08,12.17,12.46 34.38,59.92,164.58,36.5,33.25
B rust 100 517.78,534.11,479.81,547.11,421.45 511.58,483.96,474.57,480.36,412.48 11239424,11616256,11272192,11763712,11550720 163.88,135.58,125.54,122.12,135.88 11085.67,13659.54,10521.71,26090.67,10947.54 129.33,162.33,144.5,170.42,130.5 366.58,380.08,368.25,374.0,347.58
B ruby 1 32.23,32.82,27.99,43.7,26.56 31.49,31.98,27.7,41.11,26.52 33439744,33325056,33390592,33538048,33341440 212.25,267.62,128.96,292.17,107.38 1111.17,1328.75,724.17,1618.58,1002.0 14.0,13.25,7.58,10.58,10.29 25.42,22.75,19.38,21.04,22.29
B ruby 10 182.76,179.24,179.66,169.57,196.98 178.28,176.4,174.91,166.46,168.86 34897920,35061760,35225600,35831808,35405824 770.08,834.42,859.21,1156.46,883.17 3358.04,3077.04,3450.58,3378.25,9172.12 81.04,112.21,100.0,111.38,189.88 152.54,126.42,130.54,133.33,379.04
B ruby 100 1695.28,2276.47,1799.34,1933.88,1880.3 1629.22,2035.27,1684.7,1738.57,1588.56 40419328,39665664,40239104,39682048,37699584 4112.04,4169.96,4065.33,4514.33,4258.46 32266.29,79644.62,37961.46,45369.42,50864.54 679.08,1260.92,751.96,594.04,1767.67 975.0,1810.83,933.33,967.33,1005.71
B npm 1 22.35,26.85,22.31,20.0,20.49 33.7,37.55,33.85,31.47,32.11 71254016,70582272,70860800,70893568,70680576 91.83,92.63,102.29,124.92,86.08 646.21,680.08,600.46,610.38,578.0 28.21,26.88,26.04,23.79,25.13 104.92,85.17,62.88,34.17,31.54
B npm 10 147.45,103.24,138.27,97.29,93.87 203.95,164.17,190.88,159.94,154.95 80117760,84312064,84410368,84180992,84377600 306.08,311.38,756.21,419.38,327.0 3043.38,2162.29,4257.46,2121.54,1907.75 48.08,42.42,136.63,39.17,60.54 185.92,151.21,224.25,168.04,139.67
B npm 100 1091.93,849.94,842.12,1052.1,779.51 1338.03,1087.16,1106.97,1153.1,1030.78 111263744,111280128,111607808,103432192,111017984 868.08,1099.63,851.75,815.29,857.96 22785.33,16233.29,15513.88,49464.58,14563.54 559.29,305.58,309.33,340.38,272.21 1132.5,1087.29,1069.54,1486.58,1015.25
```

Instrumented interval totals in ms. Each column contains five independent process observations.

```text
client load discover read parse files
npm 1 2.338,2.29,3.27,1.762,2.909 2.738,2.817,3.722,1.971,3.536 3.71,3.488,3.208,3.018,3.487 4.071,3.284,4.81,2.529,3.861
npm 10 23.041,18.283,18.14,20.969,25.695 26.312,19.528,20.608,25.632,27.74 18.255,15.314,11.741,15.755,17.354 33.645,24.447,25.065,33.215,32.139
npm 100 202.409,144.903,219.436,278.137,161.109 212.534,151.753,252.907,341.575,180.549 92.48,71.41,89.815,158.812,85.858 256.339,193.181,288.229,383.671,216.111
ruby 1 2.368,2.858,2.811,2.416,5.272 2.505,3.784,2.266,1.905,3.799 6.979,7.472,5.765,6.251,6.605 3.859,4.037,2.852,2.435,4.68
ruby 10 63.029,25.159,20.642,22.63,37.85 124.717,21.264,17.461,22.413,32.249 78.895,41.314,33.76,38.856,40.786 129.357,26.286,21.739,27.169,39.001
ruby 100 272.743,230.569,247.282,310.362,242.916 251.873,216.121,302.495,295.904,222.228 433.816,351.595,369.748,430.959,369.612 323.314,264.498,327.287,360.843,278.012
rust 1 1.903,1.966,2.34,1.143,1.491 1.466,1.773,2.121,0.95,1.103 0.2,0.351,0.209,0.16,0.224 2.037,1.907,2.252,1.067,1.63
rust 10 18.881,19.335,15.729,13.051,20.271 15.909,15.198,13.243,10.89,18.841 2.722,1.734,1.368,1.468,2.701 20.757,15.969,16.315,13.544,22.65
rust 100 137.025,163.855,189.494,117.066,167.352 119.859,169.114,157.708,103.939,149.221 15.746,20.347,17.073,14.638,16.275 140.788,197.271,193.95,124.752,183.42
```

## Next

- Profile directory discovery and validated file access in Rust and Node. Preserve path checks and observe edits between resolutions. In Ruby, measure the specification parser on existing bytes before changing the reader.
- Compare the Rust startup controls on the release runner. Keep platform certificate checks enabled. Record process peaks without subtracting startup.
- Investigate Rust code size and package layout separately. Recheck all five size limits, the full compatibility gate and cross-client behavior on the intended release revision.

## Source

- [Release preparation](../issues/20261220212326_prepare-1-31-0-release.md) and [lockfile investigation](../issues/20261221072159_lockfile-contract-and-pressure.md)
- [Resolution driver](../../usr/scripts/compat-resolution-profile.rb) and [interval definitions](../../usr/scripts/compat-resolution-probes.rb)
- [Compatibility limits](../../scripts/pressure-ceilings.json) and [package limits](../../scripts/check-package-sizes.rb)
