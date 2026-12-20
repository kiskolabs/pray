# Offline destination measurements

## Participants

Andrei Makarov (@amkisko)

## Decisions

Retain existing repository ceilings. Test the marker scan independently from package resolution. Keep step 1 from the controlled marker lookup run. Reject the remaining nine lookup alternatives and all December 18 resolve trials. No dependency or runtime change.

## Effects

Worktree at 46398d7 with local reliability and destination changes. Darwin arm64, Rust 1.99.1, Ruby 4.0.7, Node 22.14.0. Network is `not_in_scope`. RSS is `process_lifetime`. Use the [compatibility harness](../../scripts/pressure-bench.rb) for package work. Its render stage does not measure offline lookup.

### Lookup

The scratch probe used the [matching lock](../../fixtures/lockfile/span-matching/), 10 spans per package in one file, 12 nonempty body lines and two trailing blank lines per span. It assigned unique eight-digit hex IDs and checked the final ID, position and checksum against independently constructed expected values. The last marker was selected by current line. One scan works from lines already in memory. Full lookup reads the lock and destination again. Each series has three independent processes, three warmups and 15 timed operations. The nearest-rank p95 is the maximum of 15. CPU and elapsed time include warmups for the lookup loop. RSS includes fixture construction. Failed external `time -l` probes lacked RSS in the sandbox. The measured runs used the Ruby compat harness getrusage method.

The initial ten trials used a different Ruby string literal setting for the candidate methods. Discard that comparison. The controlled repeat ran from Thu Dec 17 16:34:03 UTC 2026 to Thu Dec 17 16:34:38 UTC 2026 with frozen literals in every candidate including the control. `bash tmp/episode/repeat` ran `ruby tmp/episode/lookup.rb N tmp/episode/candidates/I.rb` for loads N of 1, 10 and 100 at I=0, then ten alternatives at N=100. These scratch files are local. Each trial changes only the named method against the control. The primary metric is marker scan p95. Scratch limits use maximum time times 1.15 and median RSS times 1.15. At 100 packages the control maximum was 7567 us for the scan and 29948 us for lookup. The RSS median was 60063744 bytes.

1. Whitespace in the identifier regex. Scan maximum 6805 us. Keep for a final check given the lower scan maximum and no lookup or RSS regression.
2. Skip strip on lines without comment starts. Scan maximum 7912 us. Reject given the higher scan maximum.
3. Fast path for body lines without comment starts. Scan maximum 7744 us. Reject given the higher scan maximum.
4. Strip left and right separately. Scan maximum 7745 us. Reject given the higher scan and lookup maxima.
5. Hash a joined body after normalization. Scan maximum 6444 us. Reject given the creates an extra full body copy and raises the lookup maximum.
6. Remove trailing blanks in place before joining. Scan maximum 10989 us. Reject given the higher scan maximum.
7. Preallocate the map for 16-line spans. Scan maximum 8473 us. Reject given the higher scan and lookup maxima.
8. Explicit loop index. Scan maximum 7352 us. Reject given the higher lookup maximum and more code.
9. Trim only trailing whitespace on comment starts. Scan maximum 8408 us. Reject given the higher scan maximum.
10. Check the ignore directive only on candidate lines. Scan maximum 9759 us. Reject given the higher scan maximum.

Stop after ten controlled cycles. The final in-tree run includes additional checks for malformed records. Its scan and lookup maxima at 100 packages are inside the scratch limits. The complete lookup maximum did increase from the control. No claim of a faster end-to-end operation. Keep the compatibility failures open separately.

Rows list package count, scan p95 us, lookup p95 us, CPU ms, elapsed ms, peak RSS bytes, lock bytes, destination bytes and destination SHA-256 prefix. The final samples used `ruby tmp/episode/lookup.rb N` without method overrides.

```text
[1,70,537,6.69,6.74,48381952,3980,4230,"cac4fcd377ec"]
[1,74,388,6.42,6.44,48513024,3980,4230,"cac4fcd377ec"]
[1,68,515,6.38,6.39,47906816,3980,4230,"cac4fcd377ec"]
[10,2368,4187,57.31,57.41,49594368,38021,42300,"85be432ce666"]
[10,3339,5296,57.87,57.97,50577408,38021,42300,"85be432ce666"]
[10,2344,5260,56.99,57.11,49561600,38021,42300,"85be432ce666"]
[100,7462,29926,532.76,533.91,59719680,381222,423000,"671b51493e16"]
[100,7428,29924,525.1,526.4,60276736,381222,423000,"671b51493e16"]
[100,7567,29948,522.3,523.72,60063744,381222,423000,"671b51493e16"]
cycle 1 scan_p95_us
[100,6805,29166,521.02,523.21,60014592,381222,423000,"671b51493e16"]
[100,6670,29154,516.66,519.06,59621376,381222,423000,"671b51493e16"]
[100,6593,29705,523.28,526.59,59424768,381222,423000,"671b51493e16"]
cycle 2 scan_p95_us
[100,7516,29303,515.45,518.38,62341120,381222,423000,"671b51493e16"]
[100,7912,29435,515.11,517.55,63848448,381222,423000,"671b51493e16"]
[100,7193,30081,526.19,527.4,64241664,381222,423000,"671b51493e16"]
cycle 3 scan_p95_us
[100,6078,28175,493.29,494.5,63275008,381222,423000,"671b51493e16"]
[100,6995,32680,496.63,497.84,61292544,381222,423000,"671b51493e16"]
[100,7744,28657,498.11,505.74,63586304,381222,423000,"671b51493e16"]
cycle 4 scan_p95_us
[100,7555,31471,538.82,542.59,63045632,381222,423000,"671b51493e16"]
[100,7469,37672,539.24,548.25,65372160,381222,423000,"671b51493e16"]
[100,7745,36313,582.41,586.23,63619072,381222,423000,"671b51493e16"]
cycle 5 scan_p95_us
[100,6444,28055,494.52,495.75,62668800,381222,423000,"671b51493e16"]
[100,6140,29194,505.73,507.06,60260352,381222,423000,"671b51493e16"]
[100,6214,30151,519.69,520.67,60817408,381222,423000,"671b51493e16"]
cycle 6 scan_p95_us
[100,10989,31977,510.26,510.94,61014016,381222,423000,"671b51493e16"]
[100,10931,28582,503.41,504.04,59457536,381222,423000,"671b51493e16"]
[100,8178,32354,505.24,507.24,62865408,381222,423000,"671b51493e16"]
cycle 7 scan_p95_us
[100,6653,29480,519.7,521.13,59342848,381222,423000,"671b51493e16"]
[100,6757,31615,530.39,531.87,60358656,381222,423000,"671b51493e16"]
[100,8473,46557,540.37,550.78,59195392,381222,423000,"671b51493e16"]
cycle 8 scan_p95_us
[100,6738,30671,524.92,526.4,59047936,381222,423000,"671b51493e16"]
[100,6870,30370,520.7,523.36,61947904,381222,423000,"671b51493e16"]
[100,7352,31434,538.61,539.87,60030976,381222,423000,"671b51493e16"]
cycle 9 scan_p95_us
[100,6921,30881,527.97,530.14,59523072,381222,423000,"671b51493e16"]
[100,7714,30957,537.18,538.85,61243392,381222,423000,"671b51493e16"]
[100,8408,30458,535.28,536.09,60407808,381222,423000,"671b51493e16"]
cycle 10 scan_p95_us
[100,9759,39377,530.56,545.24,65470464,381222,423000,"671b51493e16"]
[100,9044,32144,517.87,519.09,59441152,381222,423000,"671b51493e16"]
[100,8597,30299,527.84,529.57,65044480,381222,423000,"671b51493e16"]
before collection validation
[1,68,390,6.59,6.63,47529984,3980,4230,"cac4fcd377ec"]
[1,70,391,6.67,6.67,48136192,3980,4230,"cac4fcd377ec"]
[1,66,504,6.84,6.86,47988736,3980,4230,"cac4fcd377ec"]
[10,2524,4180,53.07,53.17,48906240,38021,42300,"85be432ce666"]
[10,2700,4280,55.99,56.13,49233920,38021,42300,"85be432ce666"]
[10,2578,4355,56.7,56.88,48693248,38021,42300,"85be432ce666"]
[100,6736,31006,540.4,542.02,59834368,381222,423000,"671b51493e16"]
[100,7728,32278,547.29,548.43,58949632,381222,423000,"671b51493e16"]
[100,7048,32160,541.18,541.91,60178432,381222,423000,"671b51493e16"]
final with collection validation
[1,68,406,6.45,6.46,48005120,3980,4230,"cac4fcd377ec"]
[1,70,634,6.98,7.0,47955968,3980,4230,"cac4fcd377ec"]
[1,72,375,6.53,6.53,47497216,3980,4230,"cac4fcd377ec"]
[10,2664,4739,59.47,59.56,49397760,38021,42300,"85be432ce666"]
[10,2516,4489,56.44,56.5,49102848,38021,42300,"85be432ce666"]
[10,2726,4429,59.92,59.98,49577984,38021,42300,"85be432ce666"]
[100,6610,30504,517.82,518.7,62570496,381222,423000,"671b51493e16"]
[100,6420,31753,542.51,544.24,61243392,381222,423000,"671b51493e16"]
[100,6359,31313,535.88,536.63,61095936,381222,423000,"671b51493e16"]
```

After validating collection entries, the final 100-package maxima were 6610 us for scanning and 31753 us for the complete lookup. Median RSS was 61243392 bytes. The lookup maximum is 6 percent above the original control.

### Compatibility and startup

`ruby scripts/pressure-bench.rb --self-test` passed the distinct parse, resolve, render and lock checks (9.5, 100584.04, 20 and 4714.04 us). Direct one-package Rust control with one iteration and zero warmups reported 8.67, 135.33, 3.71 and 345.75 us, wall 0.53 ms and CPU 0.35 ms. This control is not a gate.

`PRAY_BENCH_PACKAGES=N PRAY_BENCH_ITERATIONS=1 PRAY_BENCH_WARMUP=0 /usr/bin/time -l target/release/examples/compat_bench` measured the earlier baseline executable. N=0 intentionally fails argument validation before creating a fixture. The three early exits reached 6373376, 6356992 and 6324224 resident bytes. N=1 reached 7421952, 7421952 and 7372800. N=10 reached 8110080, 8077312 and 8093696. External peak measurements include termination. This suggests that optimizing resolve alone cannot meet this host's process budget. No single stage can be assigned the whole peak.

### Compatibility ladder

`LC_ALL=C TZ=UTC PRAY_BENCH_ITERATIONS=15 PRAY_BENCH_WARMUP=5 PRAY_PRESSURE_SAMPLES=3 PRAY_PRESSURE_LOADS=1,10,100 make --silent pressure-bench PRESSURE_ARGS='--json --gate'` returned 2 in each run. The idle working-tree baseline had eight violations. The first proof had twelve, then ten on a repeat after all suites stopped. The final run after correcting collection validation had ten, with a different mix. Exclude the earlier concurrent build from the comparison. The load of 100 has no gate. Output digests matched across implementations and runs.

- 1 packages, `sha256:5742e01bbf663d1d2f04c3562126ec6fd494cba46d081239fa216c3be39237a5`
- 10 packages, `sha256:78095a5bec525652cda466b95faeea29d35790ea4053da0a0674d1eaca53c020`
- 100 packages, `sha256:49d47968373283b34a91e99149d1f773eb3d5e5b050152a3881535b9cf5fb285`

Each row names the implementation and package count. The three samples for each series are in run order. Times in the gate use the maximum, process RSS the median.

```text
implementation load wall_ms cpu_ms peak_rss_bytes input_bytes output_bytes parse_p95_us resolve_p95_us render_p95_us lock_p95_us
baseline 2026-12-17T16:25:33Z to 2026-12-17T16:25:42Z
rust 1 2.45,2.19,2.19 2.45,2.19,2.17 7962624,7946240,7913472 278,278,278 48,48,48 12.08,7.04,5.96 106.42,110.33,128.67 3.04,3.17,2.54 11.83,7.08,5.0
rust 10 16.0,16.52,17.19 15.96,16.5,17.11 8355840,8372224,8224768 2573,2573,2573 489,489,489 19.5,21.33,18.83 961.29,1030.58,855.17 14.54,11.08,14.04 36.21,30.46,37.58
rust 100 159.53,162.26,156.33 159.09,162.03,155.91 10813440,10797056,10665984 25523,25523,25523 4899,4899,4899 174.38,150.88,154.17 8724.71,8632.04,7523.12 117.5,152.46,149.25 338.33,318.33,317.5
ruby 1 11.85,13.17,12.01 11.67,13.14,11.94 37027840,37666816,36634624 278,278,278 48,48,48 60.08,1705.92,56.54 1149.58,368.83,1260.79 5.17,7.25,8.29 712.12,459.38,692.46
ruby 10 84.76,83.92,80.82 84.64,83.69,80.69 38764544,38780928,38813696 2573,2573,2573 489,489,489 1180.33,1505.54,1250.42 4035.29,4072.88,3801.67 33.71,45.04,45.04 1258.29,1142.29,1075.75
ruby 100 761.52,754.07,714.47 760.47,752.99,712.72 41762816,42090496,40943616 25523,25523,25523 4899,4899,4899 5230.5,4924.92,4809.21 26651.5,26206.42,24099.46 656.79,2273.88,543.0 8718.71,8693.75,10606.38
npm 1 17.35,16.18,16.25 30.02,28.28,28.21 71286784,71450624,71172096 278,278,278 48,48,48 248.5,261.0,251.04 1037.79,938.42,1219.29 77.63,78.25,77.54 101.79,115.13,105.71
npm 10 52.32,52.7,52.92 76.55,76.97,76.72 75005952,74809344,75268096 2573,2573,2573 489,489,489 682.33,971.25,856.67 2202.0,2283.67,2285.92 73.58,87.21,74.88 271.29,273.04,301.08
npm 100 362.31,355.5,353.22 499.26,494.02,489.96 92700672,100057088,108314624 25523,25523,25523 4899,4899,4899 1107.96,1166.71,1028.71 16592.5,16741.04,16197.5 898.58,1070.79,1189.25 1270.83,1365.83,984.42
proof 2026-12-17T16:47:09Z to 2026-12-17T16:47:18Z
rust 1 3.35,2.2,2.57 3.33,2.2,2.56 7946240,7995392,7946240 278,278,278 48,48,48 11.33,6.08,8.08 165.92,102.62,133.29 6.62,2.83,2.67 11.25,10.25,5.54
rust 10 17.92,16.83,19.28 17.77,16.72,19.08 8404992,8388608,8437760 2573,2573,2573 489,489,489 26.42,19.42,19.38 1094.88,1185.79,1097.38 16.96,14.29,13.33 31.67,33.92,33.12
rust 100 153.99,165.58,166.09 153.12,165.03,165.55 10485760,11173888,10993664 25523,25523,25523 4899,4899,4899 153.04,167.54,148.42 7860.92,8606.0,8569.75 130.21,142.42,207.88 351.96,338.62,384.29
ruby 1 13.99,13.65,15.31 13.95,13.48,14.81 37961728,37634048,36765696 278,278,278 48,48,48 1704.29,1417.75,105.58 447.62,805.12,1606.88 10.96,8.04,6.71 370.62,397.17,1000.0
ruby 10 88.88,87.77,97.58 88.57,87.56,97.11 38928384,39075840,39043072 2573,2573,2573 489,489,489 1370.38,1906.08,1437.17 4807.67,3871.67,4480.21 58.88,60.71,41.75 1293.29,1196.96,1010.58
ruby 100 748.9,769.3,764.63 745.3,767.25,763.07 42352640,42614784,40992768 25523,25523,25523 4899,4899,4899 4870.29,5054.62,5020.71 27656.17,27039.46,27206.33 695.83,892.38,680.12 9017.0,9552.75,9514.75
npm 1 15.33,16.39,15.35 27.47,28.73,27.8 71286784,71696384,71319552 278,278,278 48,48,48 237.71,324.88,233.25 754.75,874.79,830.08 85.46,83.83,82.88 99.04,106.83,98.5
npm 10 47.9,48.27,49.18 73.08,73.88,75.46 75104256,75169792,75382784 2573,2573,2573 489,489,489 922.92,988.79,926.29 1907.0,2037.0,2210.58 76.96,69.04,70.5 276.21,307.21,390.38
npm 100 323.86,365.07,331.35 467.03,508.48,475.07 90996736,90193920,90259456 25523,25523,25523 4899,4899,4899 1025.54,933.96,2092.67 15040.58,18353.96,15130.75 1196.04,966.92,1148.25 1064.58,924.63,1040.04
repeat 2026-12-17T16:49:12Z to 2026-12-17T16:49:21Z
rust 1 3.43,2.21,2.94 3.37,2.21,2.93 7962624,7929856,7962624 278,278,278 48,48,48 8.83,5.79,11.46 302.25,101.88,191.54 6.25,2.58,2.88 6.96,6.04,9.21
rust 10 15.59,15.92,15.53 15.56,15.88,15.51 8404992,8404992,8372224 2573,2573,2573 489,489,489 19.5,19.54,22.71 752.88,910.96,828.42 16.29,14.67,11.71 34.75,35.12,77.67
rust 100 151.81,164.92,157.68 151.31,164.62,157.3 10960896,11026432,10829824 25523,25523,25523 4899,4899,4899 163.5,192.38,161.83 8030.83,8336.38,7749.71 155.54,122.08,120.88 351.54,343.12,315.79
ruby 1 11.37,14.55,11.11 11.35,14.1,11.09 37535744,37781504,37404672 278,278,278 48,48,48 61.08,2036.92,52.83 433.92,289.17,337.54 7.96,11.21,10.67 1047.25,394.58,934.96
ruby 10 82.98,83.9,84.5 82.78,83.82,84.38 38535168,38699008,38879232 2573,2573,2573 489,489,489 1437.79,1802.75,1305.08 3766.29,4270.58,4487.75 160.71,168.29,64.21 937.29,1193.5,1130.5
ruby 100 716.0,754.78,738.57 714.1,753.56,737.33 41107456,41844736,41664512 25523,25523,25523 4899,4899,4899 4826.79,4990.54,5050.46 24964.04,26342.12,26119.75 569.92,798.42,605.46 10751.62,9153.54,9424.38
npm 1 15.09,15.56,15.46 26.98,27.63,27.75 71172096,71401472,71319552 278,278,278 48,48,48 239.75,241.04,249.13 739.5,1275.29,877.46 82.42,85.25,83.0 97.96,95.58,125.88
npm 10 45.57,47.24,47.4 70.62,73.12,71.24 75300864,75317248,75251712 2573,2573,2573 489,489,489 693.75,675.92,765.92 1717.46,1908.42,2353.71 78.63,85.29,78.42 264.0,248.21,291.21
npm 100 292.63,313.29,302.93 428.69,453.08,438.49 90062848,90112000,100401152 25523,25523,25523 4899,4899,4899 1013.29,908.13,979.25 12691.63,13641.58,14451.29 979.33,988.96,1014.29 846.67,995.29,1026.71
final 2026-12-17T16:52:54Z to 2026-12-17T16:53:02Z
rust 1 2.79,2.36,2.77 2.75,2.3,2.71 7979008,7946240,7979008 278,278,278 48,48,48 9.12,7.88,5.88 132.79,204.79,294.96 3.21,5.83,7.79 6.83,5.21,9.25
rust 10 15.18,14.3,15.25 15.09,14.26,15.23 8437760,8355840,8404992 2573,2573,2573 489,489,489 19.5,20.25,19.29 941.08,756.21,970.58 16.67,15.12,14.79 36.83,36.04,37.67
rust 100 145.89,163.37,152.74 145.49,162.36,152.49 10436608,11255808,10420224 25523,25523,25523 4899,4899,4899 148.83,152.5,155.79 7456.79,8732.25,7426.08 136.08,136.38,116.5 354.38,319.17,327.83
ruby 1 11.94,12.34,11.93 11.91,12.3,11.92 36913152,37109760,36929536 278,278,278 48,48,48 60.88,54.25,51.79 1134.46,1505.21,1095.33 6.62,7.38,5.92 786.75,733.71,1287.42
ruby 10 82.01,85.12,84.92 81.82,84.43,84.78 38715392,38977536,38977536 2573,2573,2573 489,489,489 1284.79,2354.38,1671.75 4654.83,4600.42,4178.38 264.17,186.58,249.04 944.79,1230.21,1246.17
ruby 100 751.62,765.87,762.74 745.55,763.45,760.94 41762816,42074112,42401792 25523,25523,25523 4899,4899,4899 5039.29,4984.25,5187.54 26283.79,27670.21,27469.67 596.08,594.0,600.46 9029.88,8983.62,11322.42
npm 1 16.07,15.84,14.91 28.12,28.13,26.56 71581696,71434240,71401472 278,278,278 48,48,48 382.42,260.67,253.67 1283.75,1132.13,985.63 92.75,89.13,92.71 102.04,97.21,105.17
npm 10 45.14,45.71,45.82 68.59,70.14,71.82 75104256,75333632,75563008 2573,2573,2573 489,489,489 624.83,760.33,753.13 1699.0,2099.29,2319.71 71.29,73.75,144.33 280.63,355.5,372.75
npm 100 291.76,315.07,307.85 426.58,455.66,446.98 89964544,100663296,89866240 25523,25523,25523 4899,4899,4899 1034.75,994.04,1086.21 13651.5,14172.21,13414.92 896.33,1016.63,1118.75 804.54,899.5,840.46
```

The final run exceeded these limits.

- rust at 1, `peak_rss_bytes` 7979008 over 4371252.
- rust at 1, `resolve_p95_us` 204.79 over 114.
- rust at 10, `wall_ms` 15.18 over 13.
- rust at 10, `cpu_ms` 15.09 over 13.
- rust at 10, `peak_rss_bytes` 8404992 over 5143757.
- rust at 10, `resolve_p95_us` 941.08 over 807.
- ruby at 10, `wall_ms` 84.92 over 84.
- ruby at 10, `cpu_ms` 84.43 over 84.
- ruby at 10, `peak_rss_bytes` 38977536 over 38097716.
- npm at 10, `wall_ms` 45.71 over 42.

Seven of the eight baseline violations recurred in all three later runs. Node CPU at ten packages passed only on the final run. Rust single-package resolve exceeded the limit in all three later runs. Ruby single-package RSS and ten-package CPU and elapsed time crossed their limits intermittently. Keep the special-file and lock validation checks. The samples do not isolate their cost. No ceiling or runtime changed.

### December 18. Compatibility follow-up

Revision 739c52d plus local changes, Darwin arm64, rustc 1.99.1, Ruby 4.0.7 and Node 22.14.0. Release profile on the checkout host. No concurrent test suite during sampling. The host was shared. `top -l 2 -n 0` showed 50.64 and 51.17 percent idle before the ladder. Do not treat this as an idle reference run. Network is `not_in_scope` for local fixtures. CPU time is the energy proxy. Storage figures count fixture inputs and rendered outputs. RSS is `process_lifetime`.

`ruby scripts/pressure-bench.rb --self-test` passed (9.5, 100584.04, 20, 4714.04 us). Built with `cargo build --locked --release -p pray-bench --example compat_bench --example resolve_probe`. With `LC_ALL=C TZ=UTC`, `PRAY_BENCH_PACKAGES=10 PRAY_BENCH_ITERATIONS=15 PRAY_BENCH_WARMUP=5 target/release/examples/compat_bench` returned parse 21.25, resolve 829.79, render 12.46 and lock 36.71 us p95, wall 15.10 ms, CPU 15.08 ms. The output digest matched the ladder.

`PRAY_BENCH_PACKAGES=N PRAY_BENCH_ITERATIONS=1 PRAY_BENCH_WARMUP=0 /usr/bin/time -l target/release/examples/compat_bench` needed host metrics access. Order 0,1,10,10,1,0,1,0,10. External peak bytes at 0 were 6356992, 6373376, 6356992 (validation exit before fixture). At 1 they were 7356416, 7405568, 7405568. At 10 they were 8011776, 7962624, 7995392. Even the early exit exceeded both Rust RSS ceilings. External termination peaks and in-process peak readings are different observations.

`target/release/examples/resolve_probe` three times, default 10 packages, 15 iterations, 5 warmups. The [probe](../../crates/pray-bench/examples/resolve_probe.rs) shares fixture construction and timing with compat. It checks parsed package equality and tree hashes. Discovery scans 10 directories, raw reads load 21 known files, in-memory parsing covers the manifest and 10 specs, hashing covers the 10 export sets. These independent loops do not sum to guarded resolution. Warm filesystem, no cold-cache claim. Observed p95 microseconds in that order, then full resolve.

```text
336.00 391.96 42.83 4.58 1061.46
262.21 605.46 44.21 4.58 777.54
247.50 449.12 68.92 4.67 1208.92
```

The first December 18 ladder reported ten failures. Rank filesystem reads and discovery first, then parser work and package bookkeeping. Keep path validation and the digest as controls. Primary for each independent trial 1 through 10 is Rust ten-package `resolve_p95_us` against 807 us. Keep the existing stricter budgets. No proposal or write. Rebuild one candidate at a time, compare with the same unchanged executable in alternating order and restore the local source after each trial. Reject regressions and unconfirmed gains.

### Gates and controls

`LC_ALL=C TZ=UTC PRAY_BENCH_ITERATIONS=15 PRAY_BENCH_WARMUP=5 PRAY_PRESSURE_SAMPLES=3 PRAY_PRESSURE_LOADS=1,10,100 make --silent pressure-bench PRESSURE_ARGS='--json --gate'` ran before the trials and after restoration. The separate runs used the same command with `PRAY_PRESSURE_IMPLS=rust`, `PRAY_PRESSURE_IMPLS=ruby` or `PRAY_PRESSURE_IMPLS=npm` before `make`. Each returned make status 2. The final run included a clarification to the local package conflict message. Load 100 has no ceiling. Failures below give implementation, packages, series, observed median and unchanged ceiling.

```text
baseline 2026-12-18T05:41:57Z to 2026-12-18T05:42:06Z (10 failures)
  rust 1 peak_rss_bytes 7897088 4371252
  rust 1 resolve_p95_us 120.75 114
  rust 10 wall_ms 15.38 13
  rust 10 cpu_ms 15.35 13
  rust 10 peak_rss_bytes 8388608 5143757
  rust 10 resolve_p95_us 857.25 807
  ruby 1 peak_rss_bytes 37896192 37513626
  ruby 10 peak_rss_bytes 39026688 38097716
  npm 10 wall_ms 47.01 42
  npm 10 cpu_ms 72.04 71
rust 2026-12-18T05:42:06Z to 2026-12-18T05:42:07Z (6 failures)
  rust 1 peak_rss_bytes 7962624 4371252
  rust 1 resolve_p95_us 134.96 114
  rust 10 wall_ms 18.5 13
  rust 10 cpu_ms 18.21 13
  rust 10 peak_rss_bytes 8437760 5143757
  rust 10 resolve_p95_us 1129.21 807
ruby 2026-12-18T05:42:07Z to 2026-12-18T05:42:12Z (3 failures)
  ruby 1 peak_rss_bytes 37830656 37513626
  ruby 10 wall_ms 84.58 84
  ruby 10 peak_rss_bytes 38748160 38097716
npm 2026-12-18T05:42:13Z to 2026-12-18T05:42:16Z (2 failures)
  npm 10 wall_ms 67.72 42
  npm 10 cpu_ms 85.0 71
final 2026-12-18T05:51:07Z to 2026-12-18T05:51:15Z (7 failures)
  rust 1 peak_rss_bytes 7946240 4371252
  rust 10 wall_ms 14.11 13
  rust 10 cpu_ms 14.06 13
  rust 10 peak_rss_bytes 8339456 5143757
  rust 10 resolve_p95_us 824.58 807
  ruby 10 peak_rss_bytes 38813696 38097716
  npm 10 wall_ms 44.02 42
```

All runs matched the output SHA-256 for each load. Input and output bytes followed by digest.

```text
1 278 48 sha256:5742e01bbf663d1d2f04c3562126ec6fd494cba46d081239fa216c3be39237a5
10 2573 489 sha256:78095a5bec525652cda466b95faeea29d35790ea4053da0a0674d1eaca53c020
100 25523 4899 sha256:49d47968373283b34a91e99149d1f773eb3d5e5b050152a3881535b9cf5fb285
```

### Paired resolve trials

Scratch commands `ruby tmp/p0/trials.rb` and `ruby tmp/p0/repeat.rb`. The control was a copy of the release compat executable. Each candidate used `cargo build --locked --release -p pray-bench --example compat_bench` and `cargo test --locked -p pray-core --test source_symlink --test package_tree_hash --test conformance_resolve --test conformance_render` (15 passes per candidate). Run both binaries with `LC_ALL=C TZ=UTC PRAY_BENCH_PACKAGES=10 PRAY_BENCH_ITERATIONS=15 PRAY_BENCH_WARMUP=5`. Require the ten-package digest on each run. Alternate first executable by round and trial number. A scratch escaping error stopped the first build of trial 7. Restored source, fixed the scratch substitution and resumed at 7. No sample from the failed build.

Five initial unchanged runs ranged from 737.58 to 1435.71 us. Trials 1 through 10 used three pairs each. Repeat trials below 807 us with lower resolve median and no higher wall, CPU or peak RSS using nine pairs. Values below are medians, control to candidate, in microseconds.

1. `source_path.rs` stdlib buffered bounded read. 792.96 to 1117.75.
2. `source_path.rs` reserve descriptor size capped at 64 KiB. 803.5 to 922.83.
3. `source_path.rs` borrow validated path components. 856.88 to 824.88.
4. `paths.rs` join only matching directory entries. 1066.79 to 844.21.
5. `source_path.rs` use a smaller initial read buffer. 885.0 to 905.88.
6. `literal.rs` skip quote scan on comment-free lines. 841.92 to 751.88.
7. `literal.rs` slice string literals without escapes. 849.62 to 813.71.
8. `resolve_queue.rs` size map for known packages. 835.38 to 788.42.
9. `resolve_queue.rs` reserve declared queue entries. 836.12 to 890.12.
10. `package_spec_hash.rs` batch hex bytes before hash update. 710.38 to 913.38.
11. `literal.rs` skip quote scan on comment-free lines. 743.17 to 795.08.
12. `resolve_queue.rs` size map for known packages. 774.0 to 777.67.

Raw process samples in run order. Each row gives run, implementation, packages, then comma-separated observations per series. The first four series are p95 microseconds. The final three are wall and CPU milliseconds and peak RSS bytes.

```text
run implementation packages parse_p95_us resolve_p95_us render_p95_us lock_p95_us wall_ms cpu_ms peak_rss_bytes
baseline rust 1 6.83,5.79,7.21 120.75,129.92,95.0 2.75,2.67,3.29 6.0,5.42,7.08 2.5,2.43,2.06 2.5,2.43,2.06 7897088,7897088,7880704
baseline rust 10 41.42,36.54,17.96 783.33,869.04,857.25 12.21,13.71,12.46 37.0,32.5,32.17 15.13,17.98,15.38 15.06,17.95,15.35 8388608,8421376,8306688
baseline rust 100 151.58,152.71,155.46 7786.54,8401.21,12791.75 161.79,244.21,131.67 302.33,332.29,302.17 160.52,161.61,212.18 160.06,160.84,208.85 11010048,10797056,11157504
baseline ruby 1 1614.33,1395.29,1474.5 485.29,274.21,407.46 8.54,7.92,7.92 388.12,543.17,406.33 13.15,12.66,12.92 13.13,12.59,12.9 37765120,37896192,38125568
baseline ruby 10 1467.92,1399.29,1863.29 4141.75,3664.67,4098.58 43.04,45.25,229.58 1001.42,1048.12,1146.58 84.33,83.42,82.48 84.05,83.18,82.21 39026688,39043072,38895616
baseline ruby 100 4777.21,4690.5,15747.08 27604.42,25753.83,27005.46 762.17,610.62,778.88 9084.83,9442.92,9021.0 749.99,741.03,825.13 748.29,738.66,803.6 41697280,41091072,41877504
baseline npm 1 234.58,246.0,252.79 980.79,1154.92,1268.92 83.96,82.71,91.13 99.63,110.33,98.54 16.02,16.43,16.4 28.58,28.66,28.98 71352320,71548928,71516160
baseline npm 10 697.21,824.33,278.46 1789.67,2064.29,1920.58 81.29,84.29,72.92 293.88,306.67,263.71 45.92,47.69,47.01 72.04,72.64,71.83 75186176,75005952,75431936
baseline npm 100 1014.67,1009.71,964.54 15164.96,17423.0,18768.96 1040.79,1089.33,1003.54 1350.88,952.46,1375.13 303.76,323.78,360.8 443.24,467.01,510.96 98877440,90079232,99090432
rust rust 1 6.58,6.42,7.17 132.08,134.96,169.12 2.83,3.0,7.79 5.88,6.88,8.5 2.37,2.57,2.57 2.35,2.57,2.56 7880704,7979008,7962624
rust rust 10 19.92,20.96,47.42 1129.21,952.29,1523.92 16.21,14.04,12.38 33.42,33.21,34.71 18.5,16.64,20.73 18.21,16.62,20.53 8421376,8486912,8437760
rust rust 100 188.79,152.71,155.5 11249.96,10254.25,10303.0 122.46,135.29,1049.92 377.33,340.42,315.12 186.5,185.94,184.5 185.16,183.91,181.85 11124736,11239424,11010048
ruby ruby 1 1601.58,56.08,1442.75 400.5,1391.54,457.79 9.79,6.62,7.67 421.38,841.62,389.62 13.51,12.49,13.02 13.46,12.48,12.93 37879808,37126144,37830656
ruby ruby 10 1320.33,1273.58,1822.25 3490.12,4030.79,4622.12 49.12,43.21,173.58 1122.33,1057.29,1108.04 84.58,84.01,84.77 84.26,83.82,82.81 38748160,38666240,39141376
ruby ruby 100 4736.58,4869.79,4746.96 27802.46,34372.12,46744.54 740.29,630.42,669.38 9353.04,8596.67,8727.75 758.85,797.22,819.61 755.82,775.63,795.31 41435136,41664512,41861120
npm npm 1 244.0,247.08,248.0 1078.54,1031.46,953.75 82.33,87.21,116.54 94.79,101.54,108.08 16.68,16.8,16.02 29.21,30.28,29.97 71581696,71712768,71860224
npm npm 10 798.58,328.25,245.88 1940.46,6972.5,2321.46 75.83,129.17,363.29 375.21,286.08,285.67 47.1,67.72,70.89 72.5,85.69,85.0 75333632,75399168,75137024
npm npm 100 1477.13,1190.46,1108.54 19389.58,21669.92,19370.92 1410.21,1253.38,1110.0 1570.63,1209.38,1161.63 357.31,385.48,365.43 501.15,515.46,503.38 92405760,90669056,99958784
final rust 1 8.88,7.38,6.0 89.88,93.17,94.58 2.79,2.29,2.71 6.58,6.38,5.21 2.03,1.93,2.05 2.03,1.93,2.05 7979008,7946240,7897088
final rust 10 26.46,19.62,24.08 989.96,824.58,713.25 11.92,12.0,12.79 31.67,34.25,33.12 15.61,13.76,14.11 15.6,13.7,14.06 8339456,8257536,8470528
final rust 100 151.83,150.25,160.54 8393.12,6611.92,7590.71 117.25,128.71,119.62 392.88,322.75,400.46 143.88,129.59,147.39 143.28,128.97,147.22 11042816,11010048,10944512
final ruby 1 55.5,58.25,58.92 1331.58,1106.67,595.67 5.88,6.38,13.38 930.83,665.17,1425.5 12.28,10.99,11.91 12.26,10.98,11.87 36995072,36978688,37666816
final ruby 10 1349.42,1262.46,1628.25 3232.46,3963.58,3669.08 50.54,40.71,175.21 1113.83,1006.71,1256.12 81.52,77.88,79.17 81.38,77.56,79.04 38764544,38813696,39485440
final ruby 100 4714.0,4571.54,4939.92 24392.0,23481.88,25125.42 651.62,573.46,709.08 8907.04,9193.54,8984.96 701.9,693.58,722.04 698.94,691.17,720.73 41304064,43204608,41992192
final npm 1 246.5,233.33,228.33 1035.17,976.54,1091.42 91.67,138.08,90.25 94.75,124.88,95.13 15.66,15.39,15.94 27.79,27.48,27.8 71286784,71729152,71794688
final npm 10 794.42,666.75,735.08 1842.5,2003.88,1863.79 152.29,77.63,72.88 307.21,281.71,300.63 44.0,44.02,44.28 69.28,68.02,68.41 75055104,75300864,75366400
final npm 100 1168.42,972.96,999.21 12660.54,12689.67,12529.17 1069.96,901.67,910.46 911.42,923.75,951.63 288.94,288.83,291.46 423.41,424.24,427.81 90423296,90341376,90210304
unchanged rust 10 19.92,22.29,20.92,20.38,20.17 737.58,1435.71,1311.42,1230.88,1008.83 12.21,12.21,11.92,14.12,13.12 33.42,32.54,34.12,32.92,53.54 14.93,16.15,17.93,18.53,17.73 14.91,16.12,17.86,18.5,17.7 8454144,8355840,8470528,8503296,8486912
1-base rust 10 19.75,19.12,23.42 792.96,757.83,1347.42 36.5,25.21,11.67 31.54,31.92,37.96 14.62,14.89,17.25 14.6,14.83,17.22 8306688,8486912,8290304
1-trial rust 10 20.58,19.08,17.92 1117.75,1406.25,823.17 13.79,13.54,13.62 31.88,32.42,33.21 16.72,18.05,17.58 16.68,18.03,17.56 8437760,8355840,8388608
2-base rust 10 20.96,54.12,19.92 868.12,803.5,803.0 15.67,13.33,13.0 39.46,39.25,37.17 17.53,15.26,15.87 17.51,15.22,15.85 8372224,8454144,8486912
2-trial rust 10 19.62,19.5,19.5 998.75,724.54,922.83 12.33,24.12,17.42 34.04,37.96,52.92 15.67,15.11,16.01 15.66,15.1,15.97 8454144,8454144,8421376
3-base rust 10 22.67,18.83,20.33 856.88,851.29,1115.17 17.29,12.04,12.08 33.46,47.33,47.75 15.06,15.19,18.03 14.85,15.17,18.0 8486912,8355840,8404992
3-trial rust 10 20.29,23.58,20.5 818.88,1123.42,824.88 25.29,13.71,13.42 36.75,31.58,61.88 15.39,15.62,15.01 15.35,15.59,14.99 8470528,8404992,8486912
4-base rust 10 21.0,19.58,21.46 838.54,1066.79,7986.0 12.54,13.33,14.0 37.92,45.88,34.17 16.53,17.3,27.28 16.27,17.23,17.83 8470528,8454144,8470528
4-trial rust 10 20.08,20.04,19.71 835.96,844.21,1726.71 35.71,12.5,23.46 33.0,33.92,34.21 14.99,16.93,23.95 14.94,16.92,20.35 8437760,8388608,8437760
5-base rust 10 20.29,19.83,19.75 1153.58,800.38,885.0 17.25,14.96,13.25 40.83,34.08,36.88 17.94,14.99,15.87 17.52,14.97,15.84 8437760,8388608,8454144
5-trial rust 10 20.92,19.33,25.29 905.88,1025.29,793.42 15.83,13.08,13.67 39.21,37.96,36.71 16.36,17.47,15.4 16.34,17.45,15.38 8421376,8355840,8404992
6-base rust 10 20.29,20.12,19.46 853.62,841.92,699.0 12.08,13.0,11.75 33.46,30.08,30.58 16.83,14.83,14.78 16.35,14.82,14.76 8454144,8454144,8404992
6-trial rust 10 18.62,22.04,18.21 751.88,795.62,711.5 12.38,12.29,12.25 34.67,60.04,33.58 15.17,14.43,14.2 15.14,14.41,14.12 8339456,8372224,8437760
7-base rust 10 20.08,19.29,18.88 849.62,807.75,1320.08 15.04,12.21,11.88 39.58,36.0,43.04 15.95,15.35,17.82 15.72,15.31,17.77 8454144,8355840,8437760
7-trial rust 10 18.83,18.67,20.0 813.71,1077.04,747.75 12.5,15.5,13.62 33.25,33.17,35.12 14.88,16.59,15.19 14.86,16.55,15.18 8503296,8486912,8470528
8-base rust 10 19.42,39.5,20.25 986.79,796.42,835.38 59.96,12.83,13.21 52.54,32.25,38.79 16.75,15.09,15.89 16.69,15.05,15.86 8454144,8454144,8454144
8-trial rust 10 31.96,22.46,23.38 821.08,788.42,747.67 12.12,13.62,14.04 37.38,36.54,37.12 15.31,15.02,15.85 15.29,14.98,15.82 8372224,8421376,8388608
9-base rust 10 20.29,23.62,20.38 807.29,836.12,1232.88 13.67,17.12,12.0 31.92,33.79,32.67 15.92,14.64,17.14 15.58,14.61,17.07 8503296,8355840,8470528
9-trial rust 10 19.46,19.62,20.08 890.12,1016.67,752.92 13.67,13.54,14.08 32.58,34.33,59.38 15.5,14.63,14.36 15.34,14.62,14.31 8404992,8372224,8372224
10-base rust 10 21.0,20.04,20.58 697.96,710.38,890.25 14.79,15.5,15.21 33.62,34.58,32.83 14.29,14.52,14.9 14.02,14.49,14.8 8421376,8421376,8454144
10-trial rust 10 20.29,20.96,24.29 913.38,986.38,825.38 13.92,33.46,13.92 33.46,33.83,32.83 13.77,14.94,14.51 13.75,14.84,14.47 8388608,8454144,8388608
11-base rust 10 20.79,19.54,19.5,18.62,19.88,45.08,22.17,19.42,24.33 743.17,1087.62,714.67,1225.5,709.42,685.96,707.42,860.04,837.67 11.75,15.12,12.67,12.33,12.12,12.04,12.88,11.75,12.83 34.71,33.5,32.21,35.67,38.83,38.88,37.04,30.46,35.67 14.03,14.93,13.76,16.04,13.89,14.48,14.26,13.74,14.97 13.46,14.92,13.75,16.02,13.85,14.42,14.23,13.72,14.79 8323072,8454144,8454144,8486912,8339456,8470528,8503296,8372224,8486912
11-trial rust 10 18.29,29.38,19.5,17.88,19.42,18.17,25.88,23.17,19.79 717.33,883.96,1114.54,795.08,928.25,790.08,767.12,843.5,602.25 13.25,12.42,13.46,13.62,15.92,13.25,13.62,31.88,13.04 31.42,37.92,31.83,35.08,33.21,34.79,55.83,36.17,32.08 13.65,15.43,15.91,14.11,15.95,13.96,13.84,14.43,13.24 13.64,15.39,15.9,14.09,15.93,13.91,13.8,14.38,13.22 8388608,8372224,8372224,8470528,8470528,8421376,8404992,8404992,8404992
12-base rust 10 19.54,20.62,19.71,19.33,19.58,24.46,20.21,23.75,19.92 675.88,863.83,901.29,715.71,719.12,603.75,889.83,774.62,774.0 21.71,47.38,11.88,17.71,12.58,13.46,83.67,11.96,12.54 30.21,33.58,31.42,31.04,45.62,32.96,32.04,34.08,34.21 14.84,14.21,14.18,14.34,13.94,13.15,14.05,14.66,13.79 14.56,14.17,14.17,14.28,13.93,13.15,13.97,14.56,13.74 8339456,8454144,8470528,8323072,8486912,8454144,8486912,8306688,8454144
12-trial rust 10 21.79,24.46,19.75,22.0,21.21,21.67,20.79,20.5,19.46 790.12,850.58,671.38,606.5,777.67,802.17,832.5,660.92,712.21 15.42,13.08,19.46,13.96,13.79,13.75,13.33,17.38,14.67 36.58,31.96,32.79,93.04,31.79,56.58,34.29,34.88,42.88 15.53,15.18,14.16,13.34,14.51,14.03,13.9,14.3,13.74 15.48,15.16,14.16,13.3,14.51,14.01,13.86,14.29,13.74 8421376,8437760,8421376,8421376,8421376,8454144,8404992,8404992,8454144
```

### Disposition

Reject trials 1, 2, 5, 9 and 10 because the primary median rose. Trials 3, 4 and 7 stayed above the ceiling. Trial 3 also raised wall, CPU and RSS. Trial 7 raised RSS. The apparent gains in 6 and 8 reversed against paired controls in 11 and 12. Restored every performance candidate, retained all safety checks and the diagnostic probe. No change to dependencies or ceilings.

Stop this episode after ten independent changes and two repeats. The control spread exceeds the apparent wins. The final ladder failed seven ceilings. Rust one-package resolve, Ruby one-package RSS and Node ten-package CPU passed only in the last combined run. The Ruby ten-package elapsed breach occurred in the separate run. Keep these intermittent results visible. The final count does not establish a speedup.

### December 19. Guarding budgets and separating startup costs

Checkout 739c52d with local changes, Darwin arm64, rustc 1.99.1, Ruby
4.0.7, Node 22.14.0. Local fixtures, no network series. The host was
shared. No parallel test suite during the ladder. CPU time is the energy
proxy. Process RSS includes startup. The 100-package load has no gate.
The [selection model](../selection-model.md#compare-costs) describes how
to compare two reports. Keep the 15-iteration and default 50-iteration
workloads separate. Total elapsed and CPU times depend on the count.

`ruby scripts/pressure-bench.rb --self-test` passed. A Ruby-only
`--gate --propose --write` with an unreachable one-byte RSS limit in a
temporary copy previously replaced the file even on failure and erased
the other implementations. Repeating the failure preserved the file.
The self-test now checks failed and successful writes, a skipped load,
a skipped implementation and the existing upper bound. No checked-in
limit changed.

`PRAY_PRESSURE_SAMPLES=3 PRAY_BENCH_ITERATIONS=15 ruby scripts/pressure-bench.rb --gate --json`
ran before and after the Ruby change. Replacing 15 with 50 tests the
default workload. All three implementations agreed on the output digest
at each load. Each invocation returned 1. Below are medians, as elapsed
ms, CPU ms, peak bytes, resolve p95 us, then failed series for that row.

```text
baseline n=3 iterations=15 warmup=5 breaches=5
rust 1 1.83 1.82 7962624 95.75 peak_rss_bytes
rust 10 12.96 12.96 8355840 688.21 peak_rss_bytes
rust 100 143.78 143.54 10977280 8011.04 -
ruby 1 10.72 10.7 37339136 366.04 -
ruby 10 76.32 75.35 38649856 3581.25 peak_rss_bytes
ruby 100 698.4 694.52 42221568 23504.5 -
npm 1 15.83 28.07 71417856 1384.29 resolve_p95_us
npm 10 45.2 70.31 75005952 2162.96 wall_ms
npm 100 292.0 432.33 99024896 15206.5 -
final15 n=3 iterations=15 warmup=5 breaches=6
rust 1 2.07 2.07 8044544 96.83 peak_rss_bytes
rust 10 14.4 14.36 8388608 719.54 wall_ms,cpu_ms,peak_rss_bytes
rust 100 149.44 149.03 10944512 8123.79 -
ruby 1 10.78 10.74 32604160 1329.75 -
ruby 10 72.44 72.32 33718272 2455.5 -
ruby 100 694.47 692.22 36929536 25296.17 -
npm 1 15.65 28.03 71532544 1015.92 -
npm 10 47.51 72.47 75366400 1926.96 wall_ms,cpu_ms
npm 100 297.63 438.99 93306880 14632.88 -
final50 n=3 iterations=50 warmup=5 breaches=17
rust 1 5.73 5.73 7995392 128.33 wall_ms,cpu_ms,peak_rss_bytes,resolve_p95_us
rust 10 43.6 43.38 8454144 901.42 wall_ms,cpu_ms,peak_rss_bytes,resolve_p95_us
rust 100 422.94 421.62 11206656 7864.79 -
ruby 1 32.11 31.78 33193984 979.62 wall_ms,cpu_ms
ruby 10 211.43 210.94 33751040 4697.92 wall_ms,cpu_ms,resolve_p95_us
ruby 100 1957.7 1944.68 36749312 25374.5 -
npm 1 27.29 45.61 71843840 693.46 wall_ms,cpu_ms
npm 10 107.92 174.99 84836352 2149.17 wall_ms,cpu_ms
npm 100 803.82 1076.91 112410624 15113.67 -
complete n=3 iterations=15 warmup=5 breaches=8
rust 1 2.14 2.14 7995392 92.96 peak_rss_bytes
rust 10 15.57 15.56 8372224 988.67 wall_ms,cpu_ms,peak_rss_bytes,resolve_p95_us
rust 100 172.4 172.01 10960896 9293.21 -
ruby 1 11.57 11.56 32669696 1282.83 -
ruby 10 82.13 78.54 33914880 3156.46 -
ruby 100 711.8 708.78 36929536 27059.58 -
npm 1 17.19 29.76 71467008 1130.63 wall_ms
npm 10 49.47 76.55 75202560 2145.0 wall_ms,cpu_ms
npm 100 320.59 462.47 100319232 15192.17 -
```

The complete run after the recovery changes failed five Rust and three
Node limits. All Ruby medians met the short ladder's limits. At ten
packages Ruby peak RSS fell from 38649856 to 33914880 bytes (12.25 percent).
The 38097716-byte limit stayed unchanged. The earlier 50-iteration run
exceeded 17 limits. No conclusion about a release slowdown follows from
comparing workloads with different operation counts.

The first 15-iteration comparison returned a Ruby ten-package change of
-4931584 peak bytes, -3.88 ms elapsed and -3.03 ms CPU. The observed parse,
render and lock p95 medians rose by 404.91, 232.75 and 30.04 us. The comparison
refused the 50-iteration report. The later check/preview changes concern
transaction entry, outside the local resolution benchmark.

### Process startup

Build with `cargo build --locked --release -p pray-bench --example compat_bench`.
Run the following on Darwin with Python 3.9 or later from the repository root.
It measures external termination peaks in bytes. The Rust probe rejects
zero packages before constructing a fixture. The minimal program is an
independent control. Neither observation isolates a library or measures
retained allocations. Do not subtract these peaks to estimate stage costs.

```sh
python3 - <<'PYTHON'
import os, statistics, subprocess, tempfile
with tempfile.TemporaryDirectory() as work:
    stub = work + "/empty"
    subprocess.run(["rustc", "-O", "-", "-o", stub], input=b"fn main() {}", check=True)
    rust = "target/release/examples/compat_bench"
    probes = {
        "empty": [stub], "rejected": [rust], "rust10": [rust],
        "ruby": ["ruby", "-e", "exit"],
        "loaded": ["ruby", "-rtmpdir", "-rfileutils", "-rfiddle/import", "-rrbconfig",
                   "-r./rubygems/pray-cli/lib/pray", "-e", "exit"],
        "ruby10": ["ruby", "rubygems/pray-cli/benchmarks/compat_bench.rb"],
    }
    peaks = {name: [] for name in probes}
    for i in range(5):
        for name in (list(probes) if i % 2 == 0 else list(probes)[::-1]):
            env = dict(os.environ, PRAY_BENCH_PACKAGES="0" if name == "rejected" else "10",
                       PRAY_BENCH_ITERATIONS="15", PRAY_BENCH_WARMUP="5")
            with subprocess.Popen(probes[name], env=env, stdout=subprocess.DEVNULL) as child:
                _, status, usage = os.wait4(child.pid, 0)
                child.returncode = os.waitstatus_to_exitcode(status)
                assert child.returncode == int(name == "rejected")
                peaks[name].append(usage.ru_maxrss)
    for name, samples in peaks.items():
        print(name, statistics.median(samples), samples)
PYTHON
```

Baseline median bytes in that order were 1949696, 6340608, 8519680,
19595264, 36552704 and 38731776. The rejected Rust process alone exceeded
both RSS limits of 4371252 and 5143757 bytes. This leaves an open
measurement and startup question even if resolution becomes faster.

After the fixes the same external measurement returned 1933312, 6340608, 8454144, 19611648, 31145984, 33456128 bytes in the same order.

### Paired trials at ten packages

Five control/candidate pairs per change, fresh process each time, order
alternating, 15 measured iterations and five warmups. Each output digest
matched the ten-package reference. Each change started from the control.
The Node probe ran on copies of the built modules. Primary measure was
elapsed ms against 42. For each experiment below the first value is the
control median and the second is the candidate median.

1. Skip second normalization of absolute node paths. 44.52 to 45.24 ms.
2. Skip catalog maps for initial lock. 44.67 to 46.12 ms.
3. Reuse non-streaming UTF-8 decoder. 47.03 to 45.87 ms.
4. Node built-in hash for package file bytes and tree serialization. 44.85 to 45.43 ms.
5. Fast path for strings without escapes. 44.85 to 44.18 ms.
6. Single pass for fragment and file role candidates. 41.98 to 42.51 ms.
7. Skip async option construction without an upstream. 44.43 to 44.76 ms.
8. Avoid async catalog retry wrapper on ordinary installs. 45.37 to 45.80 ms.
9. Reuse checked path for ordinary leaf reads. 46.24 to 44.01 ms.
10. Validate parents and use `O_NOFOLLOW` for final regular leaf on Unix. 45.90 to 43.80 ms.

No candidate met the target. Reject all ten. The control crossed the
target once. Keep the path checks. No change to the npm resolution path.

Ruby primary measure was process peak bytes against 38097716. Delaying
HTTP imports alone reduced the median from 38699008 to 37027840. Deferring
OpenSSL until signing and using the existing Digest provider for streamed
span checksums reduced 38748160 to 33898496. Combining both changes reduced
38551552 to 31162368. Keep the second change alone. It meets the budget
without changing HTTP loading. Its paired wall medians were 75.65 and
73.52 ms, CPU 75.34 and 73.41 ms. Raw peak bytes by pair follow.

```text
control   39124992 39010304 38420480 38748160 38502400
candidate 33947648 33898496 33767424 33423360 33914880
```

### Node warmup control

After building npm core, run
`PRAY_BENCH_PACKAGES=10 PRAY_BENCH_ITERATIONS=15 PRAY_BENCH_WARMUP=5 node npmjs/pray-cli/scripts/compat-bench.mjs`
and repeat with 20 iterations and zero warmups. Alternate the order
for five pairs, check output digests and compare medians. The probe
already resolves the fixture once. Both runs do 20 operations per stage
inside the elapsed and CPU timers. Stage p95 excludes warmups, so the
two stage samples have different populations. This is a sensitivity
check only. Do not mix the two workloads for a regression gate.

- 0 warmups, 20 measured iterations. Elapsed 46.62 ms, CPU 72.59 ms, resolve p95 3282.54 us.
- 5 warmups, 15 measured iterations. Elapsed 48.94 ms, CPU 73.85 ms, resolve p95 2047.58 us.

### December 19. Host hashing and linked frameworks

Use the same Darwin arm64 host, 15 measured iterations, five warmups
and package counts 1, 10 and 100. The primary Node.js measure was
ten-package elapsed time against 42 ms. Alternate the control and each
candidate on the same fixtures, reject any output digest mismatch,
and take medians of independent processes. Initial experiments used
copies of the compiled package and five pairs per change. Run
`PRAY_BENCH_PACKAGES=10 PRAY_BENCH_ITERATIONS=15 PRAY_BENCH_WARMUP=5 node npmjs/pray-cli/scripts/compat-bench.mjs`
from each tree. Rebuild with `npm --prefix npmjs/pray-core run build`
when changing TypeScript. All pairs matched the control digest.

A separate profile with `PRAY_BENCH_ITERATIONS=200 PRAY_BENCH_WARMUP=5 PRAY_BENCH_PACKAGES=10 node --cpu-prof --cpu-prof-interval=200 npmjs/pray-cli/scripts/compat-bench.mjs`
showed self samples in open (212), lstat (162), readdir (154) and
SHA-256 (115). These counts suggest experiments. They do not measure
the number of calls or predict elapsed time.

- Skip comment scan for lines without a hash mark. 46.91 to 47.01 ms.
- Avoid sorting empty optional lists. 46.41 to 47.62 ms.
- Stop constructing exception objects for absent files. 47.10 to 48.44 ms.
- Direct concatenation for a single POSIX component. 48.70 to 46.79 ms.
- Bounded small file read using descriptor metadata and EOF check. 46.45 to 47.19 ms.
- `O_NOFOLLOW` for single-component Unix paths. 46.03 to 45.14 ms.
- Filter suffix before classifying each directory entry. 46.37 to 47.11 ms.
- Use native SHA-256 for all Node.js hashing calls. 46.86 to 37.51 ms.
- Reuse platform text encoder. 45.83 to 45.51 ms.
- Use `Buffer` hex formatting when present. 47.86 to 46.28 ms.

The eighth experiment would introduce a Node.js import into the
portable parser. Keeping all manifest hashing portable missed the
target in nine pairs (45.89 ms for streaming and 43.70 ms for
one-shot hashing). Split the host manifest hash from the portable
entry point and share the canonical input. Nine pairs with
`createHash` reduced median wall time from 45.69 to 37.26 ms, CPU from
71.86 to 56.45 ms and peak RSS from 75677696 to 73990144 bytes.
The one-shot variant with fallback measured 43.73 to 35.99 ms.
Kept the single streaming API. The parser graph, manifest identity
and byte subview tests guard the split.

`PRAY_PRESSURE_IMPLS=npm PRAY_BENCH_ITERATIONS=15 PRAY_PRESSURE_SAMPLES=5 ruby scripts/pressure-bench.rb --gate --json`
passed. Median wall and CPU milliseconds were 10.61 and 16.88 at one
package, 38.07 and 57.98 at ten and 286.10 and 423.03 at 100. Only
the first two sizes have ceilings.

#### Rust controls

`cargo tree --locked -p pray-bench -i security-framework-sys` and
`cargo tree --locked -p pray-bench -i core-foundation-sys` show the
platform verifier through reqwest. `otool -L target/release/examples/compat_bench`
confirms the linked frameworks. This independent control measures
termination peaks on Darwin using Python 3.9 or later.

```sh
python3 - <<'PYTHON'
import os, statistics, subprocess, tempfile
with tempfile.TemporaryDirectory() as work:
    probes = {"minimal": [], "iconv": ["-Wl,-needed-liconv"]}
    for name in ("CoreFoundation", "Security"):
        probes[name] = ["-Wl,-needed_framework," + name]
    peaks = {name: [] for name in probes}
    for name, options in probes.items():
        binary = work + "/" + name
        args = ["rustc", "-O", "-", "-o", binary]
        for flag in options:
            args += ["-C", "link-arg=" + flag]
        subprocess.run(args, input=b"fn main() {}", check=True)
        subprocess.run(["otool", "-L", binary], check=True)
    for i in range(7):
        for name in list(probes)[::(-1 if i % 2 else 1)]:
            with subprocess.Popen([work + "/" + name]) as child:
                _, status, usage = os.wait4(child.pid, 0)
                child.returncode = os.waitstatus_to_exitcode(status)
                assert child.returncode == 0
                peaks[name].append(usage.ru_maxrss)
    for name, samples in peaks.items():
        print(name, statistics.median(samples), samples)
PYTHON
```

Median peak bytes on repeat were 1933312 for the minimal program,
1949696 with iconv, 5439488 with CoreFoundation and 5914624 with
Security. Each framework by itself exceeded both limits (4371252 and
5143757). These peaks are process-wide and cannot be added or
subtracted to obtain the resolver's memory use.

Compare ordinary release builds with each variant over nine alternating
pairs, using the same ten-package settings as Node.js and the
`target/release/examples/compat_bench` executable. Repeat at one
package for memory. All digests matched.

- `cargo rustc --release --locked -p pray-bench --example compat_bench -- -C link-arg=-Wl,-dead_strip_dylibs`
  dropped only iconv. Peak RSS stayed at 7995392 bytes for one package
  and went from 8355840 to 8372224 at ten. Rejected.
- Skipping a manifest clone when its five collections were already
  sorted increased median elapsed time from 13.00 to 13.69 ms and
  resolve p95 from 699.08 to 754.62 us at ten. Rejected.

#### Final pressure checks

`ruby scripts/pressure-bench.rb --self-test` passed. Capture JSON stdout
from `PRAY_PRESSURE_SAMPLES=3 PRAY_BENCH_ITERATIONS=15 ruby scripts/pressure-bench.rb --gate --json`
before and after the change. Both runs exited 1.
`ruby usr/reports/pressure-delta.rb tmp/atomic/before.json tmp/atomic/after.json`
accepted the workload and matching digests. The final ladder followed
completion of the test suites. The host was shared.

- Rust had five breaches before and six after. At one package RSS was
  8011776 bytes and resolve p95 was 116.83 us against 114. At ten
  packages elapsed time was 14.46 ms and CPU was 14.40 ms against 13
  each, RSS was 8339456 bytes and resolve p95 was 941.83 us against 807.
- `PRAY_PRESSURE_IMPLS=rust PRAY_BENCH_ITERATIONS=15 PRAY_PRESSURE_SAMPLES=5 ruby scripts/pressure-bench.rb --gate --json`
  exited 1. Both resolve medians passed on repeat (91.67 and 777.58 us).
  The remaining four failures were RSS at both loads (7946240 and
  8388608 bytes), elapsed time (13.29 ms) and CPU (13.26 ms) at ten.
  No Rust improvement is established.
- Node.js had four breaches in the fresh baseline and zero after.
  At one package wall and CPU fell from 17.07 and 30.23 ms to 10.26
  and 16.14 ms. At ten they fell from 45.83 and 73.04 ms to 35.18
  and 53.03 ms. Ruby passed both times.
- `PRAY_PRESSURE_SAMPLES=3 ruby scripts/pressure-bench.rb --gate --json`
  used the separate default of 50 iterations and exited 1. Six Rust,
  four Ruby and three Node.js limits failed. All three Node.js failures
  were totals (17.76 ms elapsed at one, 85.72 ms elapsed and 141.50 ms
  CPU at ten). Do not compare these totals with 15 iterations. The
  100-package stress outputs matched across all runs. `git diff --exit-code HEAD -- scripts/pressure-ceilings.json`
  passed. The limits remain unchanged.

## Next

- Record iteration and warmup counts with each ceiling set and check
  them before comparing totals. Decide the reference workload before
  changing harness defaults. The default 50-iteration run still fails.
- Preserve the limits and digest checks. Compare the Rust startup
  probes with the host used to set the ceilings before changing any
  platform or TLS configuration. Keep peak RSS as a separate measure
  from stage latency.
- Count filesystem operations in guarded resolution separately from
  direct reads. Recheck timing variance on an idle host.

## Source

- [Destination review](20261217162435_pray-destination-review-and-pressure.md)
- [Existing ceilings](../../scripts/pressure-ceilings.json) and [previous pressure work](20261217151932_pray-lock-pressure.md)
