# Resolution and publication regressions

**Hold release on timing.** The functional checks and package sizes pass. The original and final five-sample runs exceeded 14 and 13 timing limits respectively. The final shorter run exceeded four.

## Participants

Andrei Makarov

## Decisions

Start at f885926. Keep the existing size and pressure gates. Run local fixtures only. No dependency changes, remote publication or changes to installed guidance. The [formal audit](20261223082850_formal-description-validation.md) records the original observations. This note tracks remediation.

## Effects

Read-only pass across Rust, Ruby and npm traced manifest and catalog parsing, package selection, cache hits, archive verification, lock writes, preview, publication and analysis. Severity and priority follow observed impact. The following findings have high confidence from the audit witnesses.

1. High. Root resolution drops the verified artifact identity before lock construction. Carry it on cold, warm and vendored registry reads and tarball paths. Rebuild unpacked entries from named distribution bytes on loss. Offline HTTP metadata loss must remain a refusal.
2. High. Legacy order, wildcard prereleases and ambiguous lock owners allow a different selection or output to pass a check. Exercise both orders, stable and prerelease pins and malformed keys through each CLI.
3. Medium. Calendar normalization, numeric conversion and descriptor repair change publication metadata. Check dates before normalization and separate byte identity from descriptor availability.
4. Medium. The moving average changes at exact half ties. Accumulate window numerators by denominator and compare against an independent rational reference.
5. High for delivery. Gem bytes and npm entries exceed limits. Measure shipped files and consolidate redundant work without dropping public subpaths or runtime checks.

For pressure, prioritize Ruby process CPU time at 100 local path packages. The workload repeatedly parses manifests and specifications, checks paths, visits files and builds the dependency graph. Each is at least linear in the fixture size. Use a call-count profile and separate stage measurements. Secondary measurements cover the same local path fixture in Rust and npm. No network, server, background jobs, database, external telemetry, new identifiers, UI or model training in these flows. Cache retention is optional. No stale-read tolerance for a different selected artifact.

### Regression evidence

The first run of `ruby usr/scripts/resolution-contracts.rb` produced 47 failed assertions. After rebuilding all three clients it passed. Subsequent passes captured new failures before each fix. The final script runs under `make model-check` and also passed separately after extending the negative cases. It creates temporary workspaces and never publishes to a remote.

- All three resolvers now carry the archive digest to the package, preview and lock. Strict verification compares both identities. A lock with the tree digest in place of the archive digest fails frozen replay without a write. Ordinary install repaired the local registry fixture. Existing upstream checks still reject a mismatched pinned identity.
- A second experiment changed only the registry artifact digest to all zeroes after a successful install. All three clients initially accepted the warm tree. They now require a matching digest recorded during staged extraction and a valid tree. A miss requires verified distribution bytes or an offline refusal. Restoring the original metadata after a failed fill permits frozen offline replay. See the [migration steps](../selection-model.md#resolution-checks-and-existing-locks). The digest file records a prior extraction in a trusted local cache. It cannot authenticate a cache rewritten by another local writer. The reserved filename conflicts with an archive member of the same name. The Rust and Ruby vendor writers also record it. The npm vendor command is outside the tested registry cache path.
- Replacing the extracted note of a direct tarball broke frozen replay on all three clients. They now extract the archive to a fresh directory, check the prayspec and replace the cached tree. The regression checks recovery of the original bytes with the lock unchanged. Each resolution pays for extraction. No repeated-tarball cost budget was measured here.
- Exact prerelease pins and the RFC 0010 opted-in beta line work. Tests exclude wildcard beta, missing opt-in on the dotted shorthand, an earlier alpha and the next major. The partial comparator convention follows the existing Rust and npm clients on release triples. The numeric test reaches the largest exact safe integer component supported by Node. No general equivalence of RubyGems and SemVer is claimed.
- Reversing two roots now changes the legacy manifest digest and the destination. Both legacy and scoped cases require strict verification, drift and frozen install to reject stale output. The schema and readers agree on 8 to 16 lowercase ASCII letters or digits. A repeated target and marker ID is ambiguous even with another owner. A Ruby hash round trip also lost the environment. `cd rubygems/pray-cli && bundle exec rspec spec/pray/lockfile_spec.rb` failed 1 of 14 examples before repair. With `spec/pray/registry_spec.rb` added, all 30 passed after repair.
- Calendar checks reject invalid leap days and date rollover. Node checks numeric tokens before binary64 conversion. Adding a missing torrent descriptor to an existing verified release preserves its original publication time. The publication fixture tests second 123 and compares independent archive bytes.
- For MATTR, reversing 130 tokens exposed order-dependent accumulation. Grouping by width alone still rounded 323/640 to 0.504687 in Rust and Node. For W windows and sum S of distinct counts divided by window widths, the integer result in millionths is floor((2000000 S + W)/(2 W)) for W positive. Zero windows give zero. Ruby uses Rational, Node uses BigInt and Rust carries the bounded fractional sum by long division. With n distinct widths, each at most 10000, a nonzero distance to an integer is at least 1/10000^n. After n+1 base-10000 digits the remaining error is smaller because n is at most 512. The unresolved boundary is therefore equality. Small denominators are cross-checked by multiplication. CLI cases cover both half ties and mixed widths. All clients now return 5 with no output for 33 analysis cases, after returning 2 before the fix. The 32-case control succeeds.
- The npm build shares one empty ESM file among six type-only subpaths while retaining their declarations. It fails if one gains runtime code. Ruby lock rows now follow struct order. The fixture and cross-reader tests check emitted bytes. The first fix added a public Rust registry field. [Release preparation](../changelogs/20261223114320_prepare-1-33-0-release.md#rust-compatibility) restored the original struct and kept the digest internal.

### Checks

- `cargo fmt --check && cargo clippy && make loc-check && cargo test --workspace --locked --no-fail-fast` passed. The line check reported 239 warnings and no failures. Rust ran 802 passing tests with 12 ignored by default.
- `cargo test --release --locked -p pray-core --lib shared_dependency_four_parents -- --ignored --nocapture` found 38,032 feasible assignments per 262,144 rows in each of four blocks. There were zero misses and at most 112 lookups. `cargo test -p pray-bench --no-fail-fast -- --ignored --nocapture --test-threads=1` passed ten scaling checks. `cargo test -p pray-core --test git_source_fetch_bytes -- --ignored --nocapture` passed with a 706-byte clone at both loads and zero additional fetch bytes.
- `make test-rb` passed RuboCop over 274 files, RBS, five RSpec shards over 86 paths, 550 property checks and eight invariant checks. The state trace executed 200 steps, including six expected refusals.
- `make test-ts` passed 322 core and 109 CLI tests. `npm --prefix npmjs/pray-core run typecheck`, `npm --prefix npmjs/pray-core run lint` and `npm --prefix npmjs/pray-cli run typecheck` passed. The linter reported 35 informational diagnostics. An intermediate circular import between manifest types and binds was removed. Local listener tests initially failed with EPERM in the sandbox. The full suites passed with loopback access.
- `make test-release` passed 27 examples. `make size-check` passed with Rust 9,174,208/9,500,000 bytes, gem 147,456/147,456 bytes and npm 156,424/163,840 packed bytes, 475,972/700,000 unpacked bytes and 397/400 entries. The macOS linker warned that older systems ignore delay-init. `cargo test -p pray-core --test rfc_ids` passed five checks. Local `npm pack --ignore-scripts` plus ESM imports from the extracted archive checked all six subpaths and declaration files. `gem build pray-cli.gemspec` followed by local unpack and `pray version` printed 1.32.0.
- `ruby usr/scripts/lock-matrix.rb pressure` passed 27 cold and frozen offline pairs across three clients and three loads. At 100 parents the respective median cold/frozen times in ms were Rust 458.60/50.42, Ruby 3114.35/337.75 and npm 4224.84/278.51. This functional check overlapped other tests and includes process startup. Use the separate compatibility measurements below for the timing gates.
- `cargo test --locked -p pray-cli sync_index_since_is_exclusive --bin pray` and `cargo test --locked -p pray-cli --bin pray` passed (one focused, then all 46). The HTTP boundary test publishes metadata twice at second 123. A request at 122 returns both rows, while a request at 123 returns none. The existing strict time filter cannot provide a lossless cursor.
- `git diff --check` passed. The CLI and the Markdown migration instructions are the person-facing surfaces. Reviewed diagnostics, failure exits, unchanged output on refusal, heading order and relative links in source. No graphical interface, loading state or responsive controls changed. Rendered narrow-screen documentation remains unverified.

- `make model-check` passed the meter self-test, builds, four property tests, ten shared dependency checks, the Ruby choice workload, write recovery, 195 selections, four transition groups, resolution checks and 46 matrix cases per client. The long four-parent enumeration ran separately. The matrix ran across the edits. The expanded `ruby usr/scripts/resolution-contracts.rb` was rerun on the final builds including tarball repair, mixed widths and both prerelease opt-in states.

### Pressure measurements

Revision f885926 and the working tree on macOS arm64, Ruby 4.0.7, Cargo 1.99.1, Node 22.14.0. The compatibility fixture uses local path packages. Network is `not_in_scope`. RSS is `process_lifetime`. No stage-specific RSS attribution. The CLI registry workload above is separate.

`ruby scripts/pressure-bench.rb --self-test` passed. The synthetic parse, resolve, render and lock p95 values were 9.5, 100584.04, 20 and 4714.04 us. `ruby rubygems/pray-cli/benchmarks/compat_bench.rb` with 20 warmups and 500 iterations at load 1 measured 147.83, 806.21, 7.96 and 15.04 us respectively, 242.03 ms wall, 229.35 ms CPU and 35,667,968 bytes RSS. A separate TracePoint count of one profiled resolution and two repeats at 100 packages saw 107,580 equality calls in literal.rb and 26,124 calls to peek in literal_parser.rb.

All compatibility runs use the same local fixture and five warmups.

- `base`, `candidate5` and `end` use `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS='--gate --json'` with 50 measured iterations on the original checkout, the first corrected version and the final version respectively.
- `0` is the three-sample optimization baseline after initial corrections, using `PRAY_PRESSURE_SAMPLES=3 make -s pressure-bench PRESSURE_ARGS='--gate --propose --json'`. The three-sample follow-up (`candidate3`) omits `--propose`. Like `candidate5`, it precedes the final serializer change.
- `guide` and `short` use `PRAY_BENCH_ITERATIONS=15 PRAY_BENCH_WARMUP=5 PRAY_PRESSURE_SAMPLES=3 make -s pressure-bench PRESSURE_ARGS='--gate --json'` before and after the final serializer change. Their process totals only compare to other 15-iteration measurements.

The checked-in ceilings cover loads 1 and 10 only. For the isolated Ruby loop the temporary load-100 ceilings used 1.15 times the observed maximum rounded up, except median RSS with the same margin. CPU was tightened from the proposed 1787 ms to 1485 ms. Other limits were 2330 ms wall, 43542938 bytes RSS, 29352/5634 input/output bytes and 25006/46594/1016/1332 us for parse/resolve/render/lock p95. No checked-in ceiling changed.

```sh
cd rubygems/pray-cli && bundle exec rspec spec/pray/{literal,statement_surface,parser,format_manifest,manifest_json,package_spec_render,deprecation,required_dependencies,optional_dependencies,conformance_fixtures}_spec.rb
```

The 153 examples passed before and after each of the first eleven incremental changes. From the repository root each measurement used `PRAY_PRESSURE_SAMPLES=3 PRAY_PRESSURE_LOADS=100 PRAY_PRESSURE_IMPLS=ruby PRAY_PRESSURE_CEILINGS="$D/limits.json" make -s pressure-bench PRESSURE_ARGS='--gate --json'` with the temporary limits above. The loop ran from 09:10:29 to 09:12:23 UTC on 2026-12-23. Each of these cycles targeted `cpu_ms`. Adjacent deltas are noisy. Retention for shared logic or packaging does not establish a timing gain.

| Run | Change | CPU median ms | Temporary limits exceeded | Disposition |
| --- | --- | ---: | --- | --- |
| pre | Corrected baseline | 1402.34 | None | Reference |
| 1 | Skip an absent separator | 1407.85 | None | Folded into 10 |
| 2 | Native whitespace search | 1467.53 | Lock | Reverted in 7 |
| 3 | Parse simple quoted literals directly | 1400.94 | None | Retained |
| 4 | Drop duplicate segment trimming | 1359.20 | Render | Retained for simplicity |
| 5 | Reuse the path object for component checks | 1335.75 | None | Retained |
| 6 | Skip empty deprecation reports | 1359.70 | None | Retained |
| 7 | Restore the whitespace loop | 1613.39 | CPU | No evidence to replace original loop |
| 8 | Defer lock lookup for path packages | 1464.15 | None | Retained |
| 9 | Share the continuation reader | 1607.96 | CPU, resolve, render, lock | Retained for shared parsing |
| 10 | Share top-level delimiter scanning | 1513.97 | CPU | Retained for shared parsing |
| 11 | Share brace and parenthesis matching | 1496.43 | CPU | Retained for shared parsing |

The 148,992-byte gem still exceeded its budget after the loop. Consolidating lock conversion, registry resolution, spec assignments, staging and repeated serialization brought it down to the measured limit. The earlier checkout built a 148,480-byte gem and 402 npm entries. The gem has zero margin at the measured size. Do not ratchet based on this run.

### Lock serialization follow-up

The first five-sample comparison showed a rise in Ruby lock p95 at load 100 from 946.75 to 1192.33 us. Cycle 12 targeted `lock_p95_us`. In a temporary copy, `PRAY_BENCH_PACKAGES=100 PRAY_BENCH_WARMUP=15 PRAY_BENCH_ITERATIONS=200 ruby rubygems/pray-cli/benchmarks/compat_bench.rb --profile-stage=lock` ran five alternating pairs per candidate. Each pair starts with the same general value-based writer.

| Writer | Lock p95 us by run | CPU ms by run | Gem bytes |
| --- | --- | --- | ---: |
| Control A | 1813.00, 1238.33, 1290.46, 1170.92, 1226.50 | 233.31, 213.95, 210.35, 199.90, 207.30 | 147456 |
| Dispatch by field name | 1744.12, 1173.58, 1134.00, 1442.67, 1136.38 | 223.07, 200.29, 197.81, 206.56, 196.17 | 147456 |
| Control B | 1618.62, 1318.62, 1500.71, 1391.88, 1098.50 | 221.46, 215.14, 217.94, 216.57, 205.53 | 147456 |
| Dedicated package formatter | 1662.46, 1900.83, 1480.88, 2570.21, 1633.67 | 210.58, 207.27, 198.14, 208.80, 195.62 | 147968 |

Kept dispatch by the record field. Rejected the dedicated formatter because of the size and p95 results. `cd rubygems/pray-cli && bundle exec rspec spec/pray/{lockfile,lockfile_performance}_spec.rb` passed 20 examples including allocation checks. Both the individual stage and the aggregate workflow need measurement. A lower median in this isolated sample cannot certify a sustained improvement.

The load-100 rerun (12) ran from 09:36:41 to 09:36:46 UTC. It passed the temporary limits with a 1256.46 us median lock p95 against 1332 us and 1435.33 ms CPU against 1485 ms. `make test-rb`, `make size-check`, `ruby usr/scripts/resolution-contracts.rb` and `ruby usr/scripts/lock-matrix.rb compose-fragment provisioned inputs registry-distribution tarball-package git-distribution` passed again. These 18 writer/fixture checks run every reader against each output. The full model suite preceded this last change.

### Samples

Each row groups runs in execution order. Each slash separates samples. Time is in ms, RSS in bytes and stage p95 in us. Input and output bytes are constant across each row. Times are UTC.

- `base` ran 2026-12-23T08:34:07Z to 2026-12-23T08:34:29Z.
- `0` ran 2026-12-23T08:59:49Z to 2026-12-23T09:00:07Z.
- `candidate5` ran 2026-12-23T09:32:57Z to 2026-12-23T09:33:20Z.
- `candidate3` ran 2026-12-23T09:33:21Z to 2026-12-23T09:33:33Z.
- `guide` ran 2026-12-23T09:33:34Z to 2026-12-23T09:33:41Z.
- `end` ran 2026-12-23T09:36:48Z to 2026-12-23T09:37:10Z.
- `short` ran 2026-12-23T09:37:11Z to 2026-12-23T09:37:19Z.

```text
run client load input/output wall cpu rss parse resolve render lock
base rust 1 278/48 5.95/6.32/6.56/5.46/7.3 5.72/6.3/6.36/5.43/7.1 4358144/4325376/4308992/4390912/4358144 4.88/5.83/5.25/4.92/5.67 176.75/131.33/175.83/90.67/247.04 1.71/1.67/2.0/1.75/1.75 5.38/5.42/5.79/5.46/5.71
base ruby 1 278/48 20.82/24.65/26.58/25.62/26.51 20.78/24.5/26.41/24.96/25.98 33816576/33570816/33783808/33538048/33800192 114.71/145.88/117.33/193.38/146.79 405.46/801.0/919.17/477.08/1123.04 6.83/6.96/13.08/7.17/7.46 16.0/15.71/16.33/14.75/17.71
base npm 1 278/48 18.0/20.97/24.72/19.62/24.38 29.18/32.17/35.7/32.17/37.81 70778880/71172096/70680576/70877184/71401472 89.13/93.58/96.33/107.17/93.13 367.08/391.58/542.96/329.63/560.21 21.75/58.29/27.21/25.04/25.79 77.08/94.5/115.04/79.63/109.92
base rust 10 2573/489 40.72/37.91/42.15/38.79/44.77 40.47/37.85/42.06/38.7/43.24 4767744/4767744/4767744/4718592/4800512 16.29/15.96/16.46/16.29/15.88 916.71/782.71/855.0/893.38/1190.29 15.58/15.5/13.79/15.62/25.88 35.92/35.38/33.71/39.54/32.58
base ruby 10 2573/489 148.27/133.78/159.37/156.34/150.04 146.3/133.2/155.22/148.38/146.41 35602432/35684352/35733504/34930688/35815424 988.29/908.29/1059.21/1678.0/1319.58 2625.75/2473.58/3482.83/2765.25/2525.75 86.79/109.58/86.08/111.54/99.46 172.96/120.62/170.67/124.96/137.54
base npm 10 2573/489 93.87/84.65/220.01/88.63/97.03 148.71/138.12/180.01/142.45/151.9 80871424/84819968/80805888/84426752/85000192 216.83/302.83/585.17/219.04/244.38 1780.04/1691.25/4027.29/1889.5/1967.67 46.79/57.0/225.13/44.0/195.04 166.75/226.71/2703.83/175.88/256.46
base rust 100 25523/4899 411.42/392.98/423.88/411.79/436.12 404.89/391.97/418.94/408.35/415.91 7536640/7733248/7569408/7684096/7733248 142.04/135.38/123.21/133.92/143.12 8473.88/7217.21/7739.58/7866.5/13173.08 154.33/146.5/126.29/126.0/247.38 339.83/348.54/336.42/325.75/337.25
base ruby 100 25523/4899 1293.49/1384.16/1362.05/1383.83/1437.91 1287.2/1347.9/1342.95/1367.57/1342.36 40976384/37666816/39534592/40697856/39665664 2958.29/6083.88/3309.92/3001.25/3055.38 22504.08/25339.42/24883.54/25215.92/25840.54 936.21/678.0/638.0/912.38/728.42 946.75/911.54/925.75/990.92/970.71
base npm 100 25523/4899 616.33/720.05/720.79/695.61/656.21 889.99/997.23/973.27/959.43/941.04 111984640/112623616/111149056/111673344/111017984 824.13/1535.25/764.08/766.75/1326.33 10507.46/14920.88/15259.17/14402.0/11323.42 248.88/297.08/473.67/253.67/239.08 952.0/1271.5/991.88/960.21/1097.63
0 rust 1 278/48 12.74/5.42/5.45 10.71/5.41/5.44 4407296/4423680/4390912 4.21/4.79/4.46 646.54/101.29/88.42 1.75/1.79/1.71 5.67/5.67/5.83
0 ruby 1 278/48 28.67/24.91/29.64 28.16/24.59/28.68 33947648/33816576/33603584 202.75/142.42/236.75 587.21/557.0/1070.58 7.67/8.88/7.42 16.21/18.62/18.92
0 npm 1 278/48 22.91/22.45/22.03 36.96/32.69/35.8 71041024/70909952/70860800 98.96/182.83/96.96 529.33/377.25/717.54 30.0/65.38/26.21 82.46/100.33/79.58
0 rust 10 2573/489 64.21/48.88/46.13 61.78/47.57/44.17 4734976/4734976/4734976 17.46/16.12/15.96 2151.29/1365.58/1388.5 27.12/34.33/24.38 74.88/38.04/31.75
0 ruby 10 2573/489 225.19/172.62/163.77 170.01/166.1/159.4 35422208/35160064/35651584 2243.17/1277.62/1503.88 4704.46/3831.92/3298.46 94.67/107.08/117.75 287.12/111.54/190.12
0 npm 10 2573/489 210.47/158.48/113.71 221.88/181.59/175.22 84262912/81379328/77905920 865.46/233.71/317.92 6615.71/4916.21/2851.88 521.96/59.71/56.58 1082.33/178.17/141.96
0 rust 100 25523/4899 666.05/496.64/598.03 575.97/473.7/574.95 7864320/7962624/7897088 341.62/188.21/136.0 16229.17/11429.25/14609.83 231.38/148.62/123.42 4324.04/640.33/309.12
0 ruby 100 25523/4899 2025.55/1545.79/1474.09 1553.23/1485.67/1443.42 37863424/37175296/38305792 21744.17/3392.25/3072.08 40515.96/36752.12/25960.54 882.71/675.75/648.71 1157.71/938.29/993.62
0 npm 100 25523/4899 1465.48/897.5/783.46 1252.58/1115.1/1049.54 110182400/111394816/111149056 9932.88/976.21/957.63 75732.67/25408.04/16624.21 641.54/249.13/539.33 1748.42/1532.0/1178.25
pre ruby 100 25523/4899 1434.24/1373.59/1452.84 1410.8/1365.38/1402.34 37158912/36847616/37224448 3066.04/3235.83/3078.33 26137.12/25054.21/32171.58 628.75/579.04/620.67 1014.21/851.96/939.33
1 ruby 100 25523/4899 1414.09/1427.99/1458.12 1392.94/1407.85/1411.61 37339136/37699584/37781504 3060.92/3487.71/3054.83 25957.33/25914.17/27661.42 616.42/626.0/630.08 1065.38/1284.5/890.71
2 ruby 100 25523/4899 1447.53/1600.94/1578.87 1414.07/1467.53/1501.52 38649856/43073536/38289408 3126.75/3877.12/3250.0 25784.54/46562.21/31503.17 679.33/680.38/1452.04 1516.12/1148.21/1985.5
3 ruby 100 25523/4899 1456.41/1376.17/1854.05 1408.82/1353.34/1400.94 37863424/38436864/38305792 3227.88/2691.21/2787.83 26817.96/24432.88/75198.62 2682.5/646.54/709.96 1012.12/889.92/985.83
4 ruby 100 25523/4899 1614.73/1362.94/1365.15 1427.38/1324.21/1359.2 43139072/37814272/39993344 10690.67/3289.33/2629.67 28998.21/23118.62/23886.62 1165.46/609.08/1051.54 1028.04/867.83/949.79
5 ruby 100 25523/4899 1342.81/1345.74/1339.15 1335.75/1338.46/1323.83 37896192/37863424/37535744 2907.42/2643.5/2860.46 23977.25/23391.25/23109.88 637.88/718.42/718.46 909.54/1050.71/909.46
6 ruby 100 25523/4899 1402.61/1383.76/1371.74 1380.77/1359.7/1348.13 37863424/40271872/38273024 2679.21/3978.62/2603.5 27420.67/24471.29/25259.71 775.54/748.21/641.29 926.0/999.04/1014.08
7 ruby 100 25523/4899 2019.06/1976.42/1656.78 1613.39/1631.39/1467.86 36257792/36241408/39714816 5253.33/3549.17/11734.79 64546.42/43655.71/29634.67 1688.96/778.46/739.88 2341.08/1040.0/996.38
8 ruby 100 25523/4899 1613.35/1485.88/1569.63 1483.86/1428.95/1464.15 36962304/40353792/39452672 5025.04/3202.5/4784.54 33608.96/30089.71/35186.62 676.0/932.54/783.04 1051.67/1265.04/1151.79
9 ruby 100 25523/4899 1934.75/2541.47/1624.58 1607.96/1813.92/1505.0 37093376/36438016/39288832 3036.46/8532.04/3161.17 51933.83/92560.67/38460.33 2086.54/2833.75/1760.54 2879.12/1569.25/1157.0
10 ruby 100 25523/4899 1708.52/1747.97/1537.56 1513.97/1553.5/1471.45 36192256/36618240/39370752 2947.75/4377.75/3096.79 49626.21/38855.04/30562.17 1666.21/880.75/808.08 1346.25/1301.96/1177.29
11 ruby 100 25523/4899 1564.64/1578.94/1637.7 1471.54/1496.43/1521.58 39452672/39157760/37093376 3091.83/3684.75/3552.21 31656.29/29196.83/37186.38 837.67/1091.17/747.17 1443.96/976.0/1106.33
candidate5 rust 1 278/48 6.26/5.73/5.75/6.33/6.1 6.24/5.73/5.74/6.19/6.04 4276224/4276224/4177920/4276224/4308992 4.92/4.83/4.92/9.96/4.75 123.5/106.71/104.42/142.83/127.5 2.0/1.71/1.92/1.71/1.75 4.54/5.29/4.5/6.75/4.62
candidate5 ruby 1 278/48 30.86/26.67/23.99/28.91/26.1 27.19/26.52/23.74/28.35/25.99 33587200/33685504/33275904/33849344/33292288 162.75/47.96/115.54/50.83/71.42 690.38/897.62/744.71/912.92/709.17 34.75/8.42/9.0/24.92/14.33 16.75/17.38/16.29/30.21/18.25
candidate5 npm 1 278/48 23.44/22.88/22.66/20.59/21.42 35.88/34.27/35.09/33.38/33.86 71385088/71401472/71401472/71417856/71450624 97.5/96.04/94.63/95.63/91.79 517.71/627.92/870.92/415.63/616.38 27.17/24.96/59.42/27.5/25.63 79.5/31.79/33.96/31.75/32.71
candidate5 rust 10 2573/489 46.96/44.75/40.37/47.7/42.58 46.87/44.59/40.19/47.06/42.08 4751360/4718592/4538368/4767744/4587520 15.46/16.42/16.29/16.08/15.88 948.75/988.96/720.54/1112.58/1120.67 12.71/13.0/12.62/13.04/13.12 33.62/32.71/31.67/90.92/34.96
candidate5 ruby 10 2573/489 155.94/141.15/183.25/149.76/140.86 151.07/140.48/150.18/148.61/140.02 34947072/35438592/34832384/34242560/35094528 1298.21/804.04/916.12/1006.92/1254.0 3050.75/2532.92/2970.04/2543.96/2723.71 95.88/123.29/92.75/94.79/117.75 340.54/196.0/168.21/188.88/149.33
candidate5 npm 10 2573/489 104.19/95.18/128.57/100.99/89.15 160.67/151.14/168.84/161.74/145.09 84983808/84754432/84688896/84606976/85393408 399.04/433.0/599.88/261.92/290.13 2192.0/1863.96/2639.08/2175.63/1850.42 41.25/39.75/69.0/40.42/46.75 164.54/169.13/156.42/174.0/133.75
candidate5 rust 100 25523/4899 471.15/469.46/422.9/435.14/432.92 466.3/464.47/421.92/433.86/431.57 7421952/7471104/7241728/7438336/7798784 138.83/139.79/127.75/122.67/121.83 8982.5/8719.04/7726.71/8886.92/10219.92 145.71/150.83/152.29/140.21/123.12 377.0/331.58/333.46/346.54/326.38
candidate5 ruby 100 25523/4899 1344.99/1430.09/1373.53/1341.89/1295.88 1333.67/1383.46/1363.22/1337.47/1290.72 40337408/40124416/39632896/39518208/39157760 2979.5/3014.71/2861.5/2855.46/2730.96 23908.58/26284.96/24689.79/23589.21/23222.08 1175.71/829.58/693.54/743.96/814.25 1191.58/1192.33/1213.88/1138.83/1208.79
candidate5 npm 100 25523/4899 828.15/706.81/695.74/719.93/697.23 1099.44/990.3/975.25/995.12/956.4 110657536/113098752/114917376/112967680/112345088 1134.46/882.13/897.38/916.21/902.63 16993.71/12530.79/12342.92/15272.92/13543.54 338.17/243.0/245.25/282.0/832.38 1023.0/1411.21/1035.08/1042.96/2280.33
candidate3 rust 1 278/48 5.75/5.48/5.27 5.73/5.45/5.24 4276224/4276224/4276224 7.88/4.88/5.46 126.25/106.33/122.92 3.25/1.71/2.04 4.79/5.46/4.58
candidate3 ruby 1 278/48 23.61/22.96/22.52 23.44/22.94/22.46 33357824/33603584/33472512 117.88/118.67/101.92 667.25/454.83/620.79 8.12/8.83/8.25 21.83/17.42/16.96
candidate3 npm 1 278/48 20.87/20.92/19.53 32.61/33.23/31.04 70975488/71254016/71106560 91.5/93.58/115.71 490.21/463.25/408.5 29.04/26.38/23.54 54.17/31.5/30.29
candidate3 rust 10 2573/489 42.34/43.92/39.69 42.18/43.81/39.63 4636672/4702208/4538368 17.67/17.33/16.12 1078.08/955.38/943.42 15.46/12.67/15.5 37.38/37.04/42.58
candidate3 ruby 10 2573/489 138.07/134.22/136.85 137.32/132.48/136.47 34996224/35110912/35176448 862.58/802.0/862.75 2708.17/2321.54/2821.25 84.04/79.46/124.04 157.29/169.75/148.58
candidate3 npm 10 2573/489 91.23/96.38/86.56 146.71/151.21/141.37 85032960/84983808/85032960 277.21/289.63/255.42 1695.58/1879.75/1785.54 38.29/38.79/39.08 170.33/140.25/176.96
candidate3 rust 100 25523/4899 451.76/422.15/403.4 449.84/419.67/399.06 7258112/7421952/7553024 128.0/129.42/302.58 8786.38/8418.92/7289.92 140.04/125.33/125.92 369.92/335.42/318.12
candidate3 ruby 100 25523/4899 1299.04/1361.72/1324.43 1294.83/1329.06/1310.28 39485440/38830080/39124992 2796.88/2826.38/2799.0 22486.79/26787.79/28014.04 700.42/656.04/863.21 1227.33/1183.38/1121.83
candidate3 npm 100 25523/4899 769.8/654.78/649.44 1024.16/931.35/927.72 111984640/110870528/113033216 872.21/837.29/853.17 16842.58/11771.58/11950.33 2211.63/367.29/224.75 1484.29/1013.54/1054.38
guide rust 1 278/48 2.18/1.93/2.11 2.17/1.93/2.11 4210688/4227072/4177920 4.83/4.79/5.08 146.12/93.54/95.67 2.88/3.46/2.67 5.96/9.38/5.54
guide ruby 1 278/48 9.15/9.12/8.79 9.14/9.1/8.78 32948224/33046528/33357824 49.92/1904.25/1745.88 1840.5/465.04/451.21 9.0/20.25/16.71 17.46/23.25/22.04
guide npm 1 278/48 11.32/11.5/11.44 18.37/18.31/18.39 69779456/69697536/69910528 236.92/235.0/269.83 714.33/855.54/846.04 90.17/90.46/102.17 104.75/108.54/104.63
guide rust 10 2573/489 14.33/16.57/15.69 14.29/16.54/15.64 4702208/4620288/4538368 16.62/28.46/15.54 772.71/964.12/1078.83 29.67/15.58/15.5 33.5/65.67/34.42
guide ruby 10 2573/489 49.63/56.61/49.56 49.54/56.46/49.46 34504704/34504704/34193408 1151.12/1260.88/1163.38 2586.38/5401.5/3189.54 95.17/122.04/89.79 335.54/100.04/500.92
guide npm 10 2573/489 36.7/38.73/39.29 53.37/55.37/57.69 78413824/79101952/78692352 262.67/616.13/239.04 1709.63/2095.71/1724.63 69.96/68.21/70.13 537.08/500.46/523.33
guide rust 100 25523/4899 157.35/148.75/157.4 157.0/147.97/152.46 7421952/7208960/7831552 125.29/161.46/132.75 7418.62/7755.17/11424.21 126.88/120.25/192.92 328.21/460.67/306.46
guide ruby 100 25523/4899 503.36/483.1/467.74 493.52/481.86/465.86 37715968/38240256/38141952 2964.0/2912.83/2725.38 35918.17/24913.58/21789.08 1659.25/634.54/1493.62 1275.58/1292.29/1784.5
guide npm 100 25523/4899 269.18/258.78/277.06 422.67/410.63/429.92 89849856/90570752/90849280 885.08/912.63/926.0 15426.75/14625.08/16375.04 254.29/284.29/325.71 989.29/1018.83/1007.92
12 ruby 100 25523/4899 1491.7/1442.26/1487.05 1452.92/1424.08/1435.33 39976960/41091072/38928384 2934.08/2814.42/3510.75 30327.58/25996.96/28109.21 764.75/961.29/778.12 1298.96/1245.46/1256.46
end rust 1 278/48 5.46/6.31/5.14/5.04/5.35 5.46/6.25/5.14/5.04/5.34 4276224/4292608/4243456/4259840/4276224 5.0/4.38/4.96/4.46/5.17 111.12/173.17/91.5/85.79/98.88 1.71/1.79/2.92/3.04/2.08 4.46/4.67/4.5/4.42/4.5
end ruby 1 278/48 24.22/24.36/25.07/24.22/28.54 24.15/23.95/24.92/24.1/27.67 33669120/33456128/34078720/33488896/33554432 111.96/124.0/50.5/116.96/116.17 527.08/545.25/887.04/475.5/983.88 7.88/8.29/8.38/8.21/80.46 15.71/16.0/28.79/16.42/62.12
end npm 1 278/48 20.34/21.58/20.18/23.72/22.75 33.01/33.49/32.81/36.32/35.6 71204864/71335936/71434240/71254016/71516160 100.79/91.25/96.79/147.79/103.42 565.42/540.42/560.04/622.08/551.92 25.42/30.54/25.83/30.79/25.54 31.42/34.29/33.21/32.17/86.21
end rust 10 2573/489 45.56/49.33/39.67/44.8/48.17 44.99/44.42/39.56/44.24/45.51 4718592/4653056/4653056/4521984/4636672 15.71/16.29/16.33/15.67/18.04 1126.58/1155.0/767.54/1074.67/1197.67 12.83/12.96/15.12/13.08/12.75 31.88/31.38/39.5/34.79/32.12
end ruby 10 2573/489 149.91/152.1/147.08/142.34/164.63 146.82/150.19/143.24/142.04/158.78 34816000/35127296/35028992/35012608/34668544 1203.67/1511.83/849.79/1250.79/1235.25 2697.54/2819.79/3758.17/2520.62/3838.04 104.79/100.75/132.75/110.83/122.21 141.83/146.42/146.17/150.21/146.46
end npm 10 2573/489 104.12/98.64/98.61/94.17/92.48 161.4/157.46/148.71/154.25/149.75 84983808/84836352/84819968/84869120/85262336 491.42/255.42/296.58/242.0/294.46 2263.54/2057.67/2098.88/1895.88/1956.5 48.71/46.21/46.25/71.46/49.29 171.29/196.33/170.79/186.96/171.79
end rust 100 25523/4899 431.62/467.23/441.81/455.42/505.35 428.0/460.13/438.18/452.69/494.32 7946240/7733248/7602176/7503872/7471104 269.83/140.08/122.75/137.88/149.71 8630.71/9547.04/9068.92/8418.46/11032.96 177.79/151.96/132.33/134.71/169.46 323.0/344.58/351.96/345.29/476.04
end ruby 100 25523/4899 1346.44/1318.26/1376.4/1481.09/1414.31 1330.94/1310.31/1349.73/1400.39/1396.78 39256064/39927808/40222720/39452672/39469056 2761.58/2731.08/2749.58/4949.67/3095.46 23730.04/22439.0/26754.88/31766.62/25996.33 672.21/988.54/682.79/712.88/848.29 1127.33/1256.83/1109.08/1198.88/1163.17
end npm 100 25523/4899 715.19/728.04/713.27/712.53/738.81 1003.76/993.69/978.43/997.09/1015.02 111919104/113311744/113164288/110903296/111624192 1077.92/891.46/1138.21/846.04/903.21 14378.42/18169.08/12989.21/12625.42/15655.42 451.79/248.92/300.33/273.5/458.96 1271.54/1062.08/1070.79/1045.42/1154.5
short rust 1 278/48 2.26/2.29/2.4 2.26/2.27/2.39 4243456/4243456/4243456 6.21/7.04/5.42 110.12/114.12/224.12 3.21/3.29/3.42 7.12/8.08/7.25
short ruby 1 278/48 10.69/8.6/8.79 10.42/8.59/8.77 32964608/33374208/32997376 48.33/1843.67/51.75 2681.88/263.58/1998.79 8.92/18.21/10.83 16.5/24.83/17.71
short npm 1 278/48 12.99/12.0/13.13 20.15/19.36/20.41 70139904/70123520/69550080 249.04/258.13/250.79 1124.92/920.04/837.58 93.63/90.42/106.79 108.42/118.96/117.13
short rust 10 2573/489 16.05/14.56/13.81 15.8/14.55/13.8 4538368/4718592/4587520 16.0/17.33/18.5 1238.33/684.21/784.12 15.5/12.75/13.75 66.33/35.54/39.42
short ruby 10 2573/489 54.52/51.56/57.28 54.24/51.17/57.06 34390016/34390016/34603008 1928.71/1856.96/1451.54 2745.67/3322.58/3068.54 98.79/130.83/97.08 336.04/314.42/389.79
short npm 10 2573/489 42.87/73.33/57.84 61.52/73.06/68.84 79069184/78741504/78807040 286.08/8663.42/1176.29 2209.04/3749.75/2262.83 72.83/76.54/78.0 492.58/595.17/511.29
short rust 100 25523/4899 158.68/153.61/151.17 156.2/152.68/149.99 7569408/7340032/7176192 123.96/126.29/162.29 8090.96/7550.17/9111.67 137.92/126.75/142.12 376.17/445.88/352.67
short ruby 100 25523/4899 545.13/546.1/526.25 531.88/503.12/516.63 36683776/37126144/38584320 3289.21/3376.17/3202.96 26830.17/44913.33/28654.25 689.12/1376.92/1170.5 1549.25/1037.88/1475.92
short npm 100 25523/4899 306.42/303.89/286.85 466.39/457.68/444.05 91209728/90750976/90275840 1125.29/952.54/1781.96 16358.13/16198.21/16191.33 266.21/421.92/287.04 1490.96/1312.17/1008.92
```

Gate failures use the median of the runs. Each entry gives the measured value and limit.

- `base` (14) rust/1 wall_ms 6.32/3, rust/1 cpu_ms 6.3/3, rust/1 resolve_p95_us 175.83/114, rust/10 wall_ms 40.72/13, rust/10 cpu_ms 40.47/13, rust/10 resolve_p95_us 893.38/807, ruby/1 wall_ms 25.62/16, ruby/1 cpu_ms 24.96/16, ruby/10 wall_ms 150.04/84, ruby/10 cpu_ms 146.41/84, npm/1 wall_ms 20.97/17, npm/1 cpu_ms 32.17/30, npm/10 wall_ms 93.87/42, npm/10 cpu_ms 148.71/71.
- `0` (15) rust/1 wall_ms 5.45/3, rust/1 cpu_ms 5.44/3, rust/1 peak_rss_bytes 4407296/4371252, rust/10 wall_ms 48.88/13, rust/10 cpu_ms 47.57/13, rust/10 resolve_p95_us 1388.5/807, ruby/1 wall_ms 28.67/16, ruby/1 cpu_ms 28.16/16, ruby/10 wall_ms 172.62/84, ruby/10 cpu_ms 166.1/84, npm/1 wall_ms 22.45/17, npm/1 cpu_ms 35.8/30, npm/10 wall_ms 158.48/42, npm/10 cpu_ms 181.59/71, npm/10 resolve_p95_us 4916.21/3039.
- `candidate5` (14) rust/1 wall_ms 6.1/3, rust/1 cpu_ms 6.04/3, rust/1 resolve_p95_us 123.5/114, rust/10 wall_ms 44.75/13, rust/10 cpu_ms 44.59/13, rust/10 resolve_p95_us 988.96/807, ruby/1 wall_ms 26.67/16, ruby/1 cpu_ms 26.52/16, ruby/10 wall_ms 149.76/84, ruby/10 cpu_ms 148.61/84, npm/1 wall_ms 22.66/17, npm/1 cpu_ms 34.27/30, npm/10 wall_ms 100.99/42, npm/10 cpu_ms 160.67/71.
- `candidate3` (14) rust/1 wall_ms 5.48/3, rust/1 cpu_ms 5.45/3, rust/1 resolve_p95_us 122.92/114, rust/10 wall_ms 42.34/13, rust/10 cpu_ms 42.18/13, rust/10 resolve_p95_us 955.38/807, ruby/1 wall_ms 22.96/16, ruby/1 cpu_ms 22.94/16, ruby/10 wall_ms 136.85/84, ruby/10 cpu_ms 136.47/84, npm/1 wall_ms 20.87/17, npm/1 cpu_ms 32.61/30, npm/10 wall_ms 91.23/42, npm/10 cpu_ms 146.71/71.
- `guide` (3) rust/10 wall_ms 15.69/13, rust/10 cpu_ms 15.64/13, rust/10 resolve_p95_us 964.12/807.
- `end` (13) rust/1 wall_ms 5.35/3, rust/1 cpu_ms 5.34/3, rust/10 wall_ms 45.56/13, rust/10 cpu_ms 44.42/13, rust/10 resolve_p95_us 1126.58/807, ruby/1 wall_ms 24.36/16, ruby/1 cpu_ms 24.15/16, ruby/10 wall_ms 149.91/84, ruby/10 cpu_ms 146.82/84, npm/1 wall_ms 21.58/17, npm/1 cpu_ms 33.49/30, npm/10 wall_ms 98.61/42, npm/10 cpu_ms 154.25/71.
- `short` (4) rust/1 resolve_p95_us 114.12/114, rust/10 wall_ms 14.56/13, rust/10 cpu_ms 14.55/13, npm/10 wall_ms 57.84/42.

### Decision on performance

Stop the Ruby optimization loop after twelve cycles. The last isolated run passed the temporary limits for 100 packages. The repository has no gate at that load. The five-sample runs at 1 and 10 packages exceeded wall and CPU limits for all three clients both before and after the fixes. Rust also exceeded the resolve p95 limit at 10 packages in the final run. Even with 15 iterations the Rust and npm results exceeded limits.

`ruby usr/reports/pressure-delta.rb "$D/base.json" "$D/end.json"` accepted the matching workloads, byte counts and output digests. At 100 packages median CPU time rose from 408.35 to 452.69 ms in Rust, 1342.95 to 1349.73 ms in Ruby and 959.43 to 997.09 ms in npm. The Ruby median lock p95 remained above the original value at 1163.17 versus 946.75 us. The spread between runs and the different stage results do not establish a sustained improvement or isolate the cost of a single change. Keep the ceilings and profile the failing loads on a controlled host before release.

## Next

Review timing budgets against the workload that produced them. Keep the existing limits until repeatable measurements support a change. Revisit same-second federation replay and optional lock verification fields separately. No remote publication, release approval or claim of unrestricted solver completeness.

## Source

[Regression script](../../usr/scripts/resolution-contracts.rb), [selection model](../selection-model.md), [pressure harness](../../scripts/pressure-bench.rb), [ceilings](../../scripts/pressure-ceilings.json).
