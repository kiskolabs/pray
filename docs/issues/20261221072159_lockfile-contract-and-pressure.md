# Lockfile validation, equivalence and construction cost

## Participants

Andrei Makarov

## Decisions

Use RFC 0020 as the contract. Check the same lock through the library and the installed project workflow. A failed parse must stop resolution before a write. Reordering records and changing a nonempty producer must preserve equivalence in both directions. The hash still covers the producer. Keep the existing shared ceilings.

The local project owns the accepted lock and any manual destination edits. The manifest, selected packages and original bodies produce a candidate lock. A package cache can supply bytes for the pinned identity. It cannot replace a missing pin or prove destination ownership. If the lock is damaged, restore the accepted bytes from version control before retrying. No recovery time guarantee was measured.

## Effects

Findings in order of impact. All were observed with high confidence in the working tree based on `1677202` with local input and analysis changes. The checks cover the lock boundary of three local clients.

1. High, resolution and writes. All three clients accepted an opening marker at line zero. Rust still repaired the lock after its parser started refusing the record. The resolver discarded parse failures, and materialization treated a failed parse as absence. Only a missing file now permits first resolution. The CLI matrix checks line zero and a missing dependency array through plan, render and install. Each must return 2 and preserve both files.
2. Medium, lock input. Ruby accepted missing and mistyped fields in complete records. Complete reads now check required strings, arrays, optional strings, booleans and line numbers. Partial library reads without a producer retain the existing fragment mode. All clients reject reversed or coincident marker lines. TypeScript also rejects fractions and unsafe integers.
3. Medium, equivalence and serialization. A single-element reversal in the Rust test could never exercise order. Reversing two spans exposed asymmetric comparison. The replacement also checks a substantive field change. All three comparators reject an empty producer. TypeScript now orders Unicode scalar values consistently and escapes TOML controls. Ruby compares the actual bytes of an unchanged UTF-8 lock before writing. Its previous byte-only test missed a changed timestamp.
4. Medium, construction. A Ruby lock with 100 path packages and no spans allocated 41,399 objects before the change, above the new regression limit of 15,000. The separate compatibility workload includes 100 spans. It spent most of the lock loop normalizing the package and artifact paths. The selected implementation shares the normalized path within one package and uses a component boundary before removing the project prefix. A lexical path model caught a double-slash regression at the filesystem root. Ambiguous prefixes now use the general path operation.

The CLI tests check output bytes, refusal and repeated installation in temporary projects. No new screen or interactive controls. Narrow terminal wrapping and assistive technology remain untested. The measured workload used local synthetic data. No identity instrumentation or external request was added. No packet capture. The scoped lock operation has no database, queue, model execution, account, browser or service lifecycle. The exercise does not assess registry authentication or remote recovery.

### Pressure procedure

Darwin arm64, Rust 1.99.1 release, Ruby 4.0.7, Node 22.14.0. Local files, network `not_in_scope`, RSS `process_lifetime`, process CPU as energy proxy. Each compatibility process used five warmups then 50 measured iterations. Three processes per cell with rotated client order. The isolated lock probe alternated 10 and 100 packages across rounds. Each cycle used 100 packages and three fresh processes. No machine-wide isolation.

- `ruby scripts/pressure-bench.rb --self-test` passed. Distinct parse, resolve, render and lock p95 values were 9.5, 100584.04, 20 and 4714.04 us.
- `PRAY_BENCH_PACKAGES=10 ruby rubygems/pray-cli/benchmarks/compat_bench.rb` measured 573.75, 2972.88, 80.50 and 1137.42 us against 1872.39 ms wall and 1856.66 ms CPU at the direct probe defaults of 500 iterations and 20 warmups.
- `PRAY_PRESSURE_SAMPLES=3 make -s pressure-bench PRESSURE_ARGS="--gate --json"` measured all stages before and after the changes. The gate checks medians at 1 and 10 packages. No checked-in gate covers 100 packages.
- `PRAY_BENCH_PACKAGES=100 PRAY_BENCH_ITERATIONS=50 PRAY_BENCH_WARMUP=5 ruby rubygems/pray-cli/benchmarks/compat_bench.rb --profile-stage=lock` isolated the repeated loop. Substitute 10 for the lower step. A separate local probe counted allocations around `serialize_lock` using `GC.stat(:total_allocated_objects)` after one warmup, then compared the returned bytes by digest. The stage harness itself reports the rendered digest.

### Ten cycles

The primary series for every cycle was Ruby `lock_p95_us`. The local target at 100 packages was 5000 us including 15 percent headroom on the largest sample, down from a baseline envelope of 12696 us. The process RSS reference was 39925351 bytes (baseline median times 1.15). No shared limits were written. The same lock digest was observed on every cycle. The first two cycles still failed the allocation test. From cycle 3 the focused tests passed.

1. Reuse the normalized package path for an artifact at that location. Continue after a timing miss.
2. Let `relative_path_from` normalize the paths once. Timing passed. Continue to reduce allocations.
3. Handle normalized descendants directly. Keep the general operation for other paths.
4. Compute the project prefix once per lock. Keep.
5. Emit package fields without building temporary pairs. Keep.
6. Enumerate span and provisioned record fields dynamically. Replace in cycle 7 to keep the serialized field set explicit.
7. Emit the explicit fields directly. Keep.
8. Append sections to one line array. Keep.
9. Compare sort keys lazily. Revert. Median p95 rose from 997.62 to 1031.71 us and wall time also rose. The small difference may include noise.
10. Quote escaped strings in the final line. Keep. Recheck after separating validation and path handling, then after the double-slash correction.

### Outcome

Stop the lock loop after ten cycles. The isolated 100-package p95 median fell from 9249.58 to 992.62 us. The final maximum times 1.15 rounds up to 1236 us. Median wall and CPU time fell from 483.93 and 479.32 ms to 41.95 and 41.88 ms. Process peak RSS medians rose from 34717696 to 35717120 bytes. The latter with headroom reaches 41074688 bytes, above the initial envelope. Keep the allocation check and leave the memory limit unchanged.

The full 100-package Ruby probe measured 2065.73 then 1479.72 ms median wall, 1976.84 then 1468.11 ms CPU and 36814848 then 38043648 bytes peak RSS. The full loop also measures resolution, which varied between runs. Its aggregate change cannot be attributed entirely to locking.

The gate returned make status 2 in all three runs with 16, 15 and 16 misses. At both 1 and 10 packages every client exceeded wall and CPU budgets. Rust also exceeded both RSS limits and both resolve p95 limits in the final run. The confirmation passed Rust resolve at one package. The 100-package series is diagnostic. No new limit was promoted.

### Validation

- `cargo test -p pray-core --lib lockfile` reproduced the asymmetric comparison and then the invalid marker interval. All eight passed after correction. `cargo test -p pray-core --lib transaction::destination_tests` exposed two tests using an empty producer. Those tests now build the previous lock from the actual project. All three passed with the original concurrent-edit assertions.
- `cd npmjs/pray-core && ../node_modules/.bin/tsc -p tsconfig.test.json && node --test dist-test/lockfile.test.js` initially failed four cases, then the added interval case. All 13 passed.
- `cd rubygems/pray-cli && bundle exec rspec spec/pray/lockfile{,_performance}_spec.rb` failed the malformed records, producer, unchanged write and allocation checks before correction. The path model subsequently caught a root prefix mismatch. All 19 passed. `ruby tmp/lock-audit/model.rb` was an additional local comparison against the previous lexical algorithm with six roots, eight path components in triples and two path forms. All 6144 matched. The committed model test exercises 375 combinations.
- `cargo build -p pray-cli` and `npm run build --prefix npmjs/pray-cli` passed. `ruby usr/scripts/lock-matrix.rb invalid` originally saw successful installs in all three clients. After the parser changes Rust still returned success. The resolver fix closed this gap. `ruby usr/scripts/lock-matrix.rb invalid compose-fragment provisioned inputs unchanged preview` passed 18 cases including cross-client frozen installs and preview IDs.
- The full suites used local test listeners after sandbox port failures. The four full suites used `GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false` to disable signing in temporary test repositories. `cargo test` passed with 12 ignored tests. `npm test --prefix npmjs/pray-core` passed 306 tests. `npm test --prefix npmjs/pray-cli` passed 101. `bundle exec rspec` in `rubygems/pray-cli` passed 526. `make -C rubygems/pray-cli properties` passed 550 property checks and eight invariants with seed 1.
- `cargo fmt --check`, `cargo clippy` and `git diff --check` passed. `make loc-check` reported 173 warnings and zero failures.
- `cd npmjs/pray-core && ../node_modules/.bin/biome check src/lockfile{.test.ts,/{types,parse,serialize,text}.ts}` passed. `cd rubygems/pray-cli && bundle exec rubocop --cache false --format simple lib/pray/lockfile{,_paths,_serialize,_validation}.rb spec/pray/lockfile{,_performance}_spec.rb` passed.
- `ruby scripts/check-package-sizes.rb` stopped at the Rust binary both times. It measured 9734560 then 9734608 bytes against 9500000. The independent `gem build pray-cli.gemspec --output ../../tmp/lock-audit/pray-cli.gem` in `rubygems/pray-cli` produced 158208 then 158720 bytes against 147456. `NPM_CONFIG_CACHE=../../tmp/lock-audit/npm-cache npm pack --dry-run --json --ignore-scripts` in `npmjs/pray-core` reported packed bytes 181579 then 181750 against 163840, unpacked bytes 763413 then 764143 against 700000 and 417 entries both times against 400. These are working tree samples, not a clean release comparison.

### Compatibility samples

Local legacy fixture. Each series lists three observations in run order. Input and rendered output sizes were 278/48, 2573/489 and 25523/4899 bytes at 1, 10 and 100 packages.

```text
run client packages wall_ms cpu_ms peak_rss_bytes parse_p95_us resolve_p95_us render_p95_us lock_p95_us
base 2026-12-21T07:21:59Z to 2026-12-21T07:22:14Z
base rust 1 7.7,6.16,5.02 7.0,5.91,5.02 8044544,8011776,8028160 4.67,5.46,4.38 232.71,235.71,96.92 1.71,1.71,1.54 4.46,4.17,4.38
base rust 10 39.43,44.75,63.03 39.33,43.02,54.09 8486912,8585216,8552448 14.88,63.46,18.62 1119.54,1169.54,1851.0 11.83,11.88,13.17 31.5,30.46,31.62
base rust 100 489.82,421.31,387.84 422.31,411.83,386.67 11780096,11599872,11550720 144.12,132.0,123.25 20624.62,7864.67,7775.17 370.62,141.04,122.92 470.04,523.0,339.54
base ruby 1 31.76,31.42,30.21 31.66,31.19,30.1 33030144,33161216,32931840 106.38,97.42,88.92 962.67,932.71,771.04 8.17,8.83,8.17 158.0,141.04,165.58
base ruby 10 207.83,208.89,225.55 203.94,204.03,211.94 34045952,34209792,34209792 578.12,761.88,604.17 2919.08,3414.38,3766.04 132.54,135.38,82.92 1216.25,1131.46,1105.29
base ruby 100 2065.73,2001.26,2115.35 1984.17,1940.21,1976.84 36765696,37109760,36814848 3960.33,4210.54,7104.75 32829.92,28956.08,35593.71 629.71,650.42,703.67 9892.33,11095.54,9095.79
base npm 1 20.86,19.5,21.98 32.76,30.81,34.5 71008256,70598656,71319552 116.71,90.0,123.79 692.17,498.25,558.83 26.08,28.08,25.21 29.46,30.92,30.42
base npm 10 92.83,94.59,95.08 151.36,153.65,154.2 84213760,84197376,80150528 300.46,293.63,299.08 1868.38,1941.63,1908.42 54.38,70.25,45.79 245.54,321.08,208.63
base npm 100 785.36,758.48,665.93 999.16,975.04,919.14 110657536,112558080,110575616 839.71,847.71,823.71 21548.67,20315.42,12147.13 232.5,320.5,273.58 944.75,1047.79,994.0
confirm 2026-12-21T07:33:53Z to 2026-12-21T07:34:07Z
confirm rust 1 5.29,5.14,6.95 5.27,5.03,6.9 8077312,8093696,8044544 4.25,4.67,3.96 107.17,107.04,151.5 3.0,2.96,1.62 5.46,5.33,5.21
confirm rust 10 40.33,38.63,37.99 40.23,38.57,37.82 8306688,8421376,8404992 14.17,14.88,14.0 884.38,867.71,989.58 11.83,11.83,24.04 30.75,38.92,34.25
confirm rust 100 462.85,455.72,653.06 448.63,448.12,587.04 11321344,11583488,11698176 129.0,126.46,308.79 14106.79,15561.46,16913.5 123.58,137.29,124.75 316.5,349.54,338.25
confirm ruby 1 29.09,25.4,23.91 28.59,25.34,23.8 33292288,33128448,32915456 103.71,133.54,99.96 939.25,926.96,905.21 39.54,15.58,7.04 63.96,23.83,21.21
confirm ruby 10 216.27,154.47,157.91 168.4,153.95,157.56 35717120,35667968,35258368 1185.42,1039.92,890.92 5789.29,2682.5,2828.67 97.67,120.04,107.54 133.75,130.54,96.04
confirm ruby 100 1570.79,1480.18,1686.78 1541.67,1453.64,1664.96 40239104,37715968,38731776 5743.29,4144.92,3816.42 29715.08,23237.83,31451.71 646.25,565.04,626.96 892.58,1054.17,903.46
confirm npm 1 19.83,19.36,19.96 31.08,30.05,30.26 70828032,70795264,70565888 86.33,98.79,91.08 622.83,568.79,508.58 23.92,23.33,34.13 29.96,80.5,31.71
confirm npm 10 88.58,90.45,130.94 145.31,147.18,167.5 83607552,84377600,84459520 259.92,294.96,2375.0 1773.58,1817.29,2250.42 46.13,96.54,44.29 139.46,158.75,164.25
confirm npm 100 687.67,664.07,943.64 948.1,912.49,1171.04 112246784,112148480,110198784 803.04,782.42,793.75 12326.75,11766.92,20369.42 305.71,340.75,403.96 1012.21,1059.29,1178.67
final 2026-12-21T07:37:16Z to 2026-12-21T07:37:28Z
final rust 1 6.13,5.95,4.93 6.12,5.88,4.92 8060928,8110080,8093696 4.21,6.21,4.12 115.5,165.71,97.67 1.62,2.71,2.75 5.38,6.0,5.54
final rust 10 40.96,39.4,41.62 40.91,39.36,41.53 8470528,8421376,8454144 15.62,13.88,14.12 1042.92,858.08,890.5 19.38,11.79,21.92 39.88,38.12,31.96
final rust 100 399.3,387.42,391.28 396.83,385.7,390.53 11452416,11354112,11223040 123.42,122.79,143.54 8102.29,7467.67,7804.17 125.25,142.5,122.29 345.58,365.79,354.21
final ruby 1 25.4,25.96,28.27 25.36,25.9,28.08 33423360,33701888,33898496 101.83,101.96,113.17 966.04,766.08,890.67 9.54,6.88,17.58 24.04,21.12,28.58
final ruby 10 157.94,153.15,152.92 156.11,152.53,152.36 35405824,35635200,35913728 1024.21,1269.54,1254.46 2874.71,2683.58,2533.58 78.12,90.96,165.88 106.58,166.21,109.54
final ruby 100 1504.07,1455.74,1479.72 1497.49,1451.92,1468.11 41779200,37650432,38043648 6006.04,4170.38,4253.12 25381.5,23200.38,23419.54 688.46,820.08,712.08 1077.83,933.0,1350.92
final npm 1 19.8,20.31,19.96 30.65,31.59,31.14 70533120,70795264,70959104 90.58,91.92,98.08 485.75,404.75,549.83 26.0,23.38,31.25 30.79,38.58,42.21
final npm 10 92.55,92.42,101.94 152.1,152.26,164.59 84344832,84819968,80592896 301.0,277.08,339.46 1867.5,1974.08,1922.21 45.63,67.08,44.0 173.83,162.79,179.63
final npm 100 683.92,672.4,666.45 947.35,940.63,932.58 110755840,112607232,110247936 797.33,807.83,842.63 12082.67,11777.83,11392.04 254.63,300.25,308.38 936.88,1009.25,959.83
```

### Isolated Ruby lock samples

Each row covers three fresh processes. The last column counts objects during a separate warm build and serialization of the 100-package lock. The count excludes the digest. The allocation spec uses a separate fixture without managed spans.

```text
cycle packages wall_ms cpu_ms peak_rss_bytes lock_p95_us objects
baseline 10 50.47,51.66,50.09 50.19,51.52,49.53 32849920,32473088,32391168 1160.17,1207.58,1256.04 -
baseline 100 480.37,493.20,483.93 479.32,488.20,479.06 34816000,34717696,34488320 9249.58,11039.33,9223.67 68568
1 100 268.06,260.98,257.54 266.07,260.20,256.85 34734080,34127872,34177024 5621.17,5178.58,5186.21 37668
2 100 183.12,183.10,187.77 182.82,182.71,187.26 34471936,34193408,34045952 3842.33,3659.04,3870.79 26668
3 100 58.68,61.04,59.41 58.62,60.70,59.16 35864576,36028416,34816000 1268.88,1304.58,1248.71 7667
4 100 51.60,52.26,51.65 51.49,52.14,51.42 35520512,35815424,34914304 1128.17,1155.38,1098.92 7172
5 100 50.30,49.35,49.06 50.03,49.27,48.93 34783232,35061760,35913728 1092.00,1209.29,1032.58 6372
6 100 54.62,48.72,48.43 52.05,48.61,48.28 35340288,35897344,35028992 1491.58,1086.75,1091.54 5372
7 100 43.70,44.82,43.47 43.47,44.59,43.39 35405824,35635200,35110912 1003.50,1060.62,973.21 5372
8 100 42.20,43.74,43.04 42.12,43.09,42.92 35782656,35684352,35110912 997.62,1186.12,991.88 5171
9 100 44.65,45.54,44.14 44.52,45.14,44.07 34914304,36012032,35979264 1031.71,1101.38,1019.67 4763
10 100 39.58,41.31,39.04 39.31,41.11,38.90 35241984,34308096,36388864 912.12,918.62,933.17 3865
confirm 10 6.09,6.92,7.30 6.06,6.76,7.01 34258944,34504704,34406400 133.96,189.21,187.54 -
confirm 100 46.03,55.64,42.55 43.09,48.89,42.27 35192832,35127296,35110912 1160.33,1772.12,1003.00 3863
final 10 5.55,6.46,6.17 5.55,6.44,6.16 34537472,33980416,34013184 139.29,132.75,132.00 -
final 100 40.50,42.43,41.95 40.32,42.31,41.88 36028416,34275328,35717120 992.62,966.50,1074.21 3863
```

## Next

The [resolution and release budget review](../reviews/20261221075119_resolution-and-release-budgets.md) separates reads from parsing and records the remaining memory and size overruns. Keep the isolated lock result out of release decisions.

## Source

- [Resolve and lock](../../rfcs/0020-resolve-and-lock.md) and [cross-client checks](../../usr/scripts/lock-matrix.rb)
- [Earlier stage measurements](20261220193228_compatibility-stage-profile.md) and [current ceilings](../../scripts/pressure-ceilings.json)
- [Lock resource tests](../../rubygems/pray-cli/spec/pray/lockfile_performance_spec.rb) and [compatibility harness](../../rubygems/pray-cli/benchmarks/compat_bench.rb)
