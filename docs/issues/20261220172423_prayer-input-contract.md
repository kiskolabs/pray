# Prayer input contract

## Participants

Andrei Makarov

## Decisions

Implement [Experimental RFC 0127](../../rfcs/0127-prayer-input-contract.md) in the three reference clients. Keep the existing source and destination hash meanings, verify paths and exit classes. Validate the publisher's whole schema at resolution. Check consumer values at the selected placeholder, after scope selection. This lets two prayers use the same project key with different types. Require a publisher manifest for project commands as before. No consumer arguments are needed to package or publish.

Use signed 32-bit Int, a portable full-match pattern subset and `((literal:pray:key))` for literal output. Local overrides are strings. An explicitly strict project requires a publisher contract even for a local placeholder. Identical repeated package binds are allowed. Conflicting values fail. Tree filters apply after the publisher's scan.

Keep the published budgets unchanged. The two benchmark fixtures have different work per package. Use the same fixture for each before and after comparison.

## Effects

Worktree on main at 1677202 plus local changes. Claimed 0127 and updated the five related RFCs, both JSON schemas, README and man page. Implemented parsing, data-only type checks, defaults, binding, selection, formatting, fork refresh, plan origins and destination verification. No new dependency or lock format.

### Read-only engineering review

Reviewed the path from the literal readers through package resolution, selection, substitution, destination ownership and verification after the first green three-client `inputs` matrix. Checked the render-only library API separately. The review used local fixtures. Each confirmed finding below got a failing executable case before remediation. The observations describe the worktree at the time of each probe.

- High impact, high confidence. Removing a block with a comment on its closing line removed a following package in all three clients. The `input-removal` matrix checks both call forms and preservation of the other package. Normalize statement syntax and reparse the remainder before writing.
- High impact, high confidence. A spec-only default change in a path fork was lost on refresh in all three clients. The `input-fork` check uses identical source files in a clean and an edited fork. Compare input maps and export lists with the previous upstream version and preserve local divergence.
- High impact, high confidence. Full library rendering accepted a missing input in an exclusive file. All three direct API tests failed first. Check planned file and tree bytes during render. Check-only rendering had also accepted stale bytes. The `input-contract` matrix now checks refusal, lock and destination preservation, and verify. Rust and Ruby reported lock drift before frozen output drift. Check expected output first.
- Medium impact, high confidence. All three parsers silently overwrote duplicate fields. Shared invalid schemas now cover duplicated input and type keys. Unknown export fields fail. An independent check of TypeScript names `__proto__`, `constructor` and `toString` found no type bypass with integer and quoted-string probes.
- Medium impact, high confidence. Resolution converted invalid defaults to resolution failures. Preserve parse and render errors. TypeScript also returned 3 on missing locked state. It now returns 6. A malformed placeholder lacked package and export context in TypeScript. The new publisher case verifies both.
- Medium impact, high confidence. Plan omitted local origins. Formatting a selected file among two files discarded the choice and the next plan failed with 3. Count all compatible exports when deciding whether selection can be inferred. Three clients also tried to bind an excluded folder leaf. Validate and report only the actual selected bodies. The `input-selection` and `input-leaves` checks cover these boundaries, invalid filters, environment selection, legacy bytes, post-substitution byte limits and binary leaves.
- Medium impact, high confidence. Rust vendor wrote under the invoking directory with `--path`. The test copy was identified by its fixture spec and moved out of the checkout. Ruby vendor returned unsupported. Use the project root and validate vendored package identity and tree. The matrix runs vendor twice and moves the registry cache away before offline install and a bad Boolean bind.

The authoritative inputs are the manifest and the actual package spec and files selected by the existing resolver. The lock pins source selection and checksums. Registry summaries cannot declare types. Verification recomputes expected provisioned bytes. Lock-only span inspection cannot prove type safety. No persistent argument cache, host lookup, network validator, telemetry or executable pattern. Ruby retains at most one rendered replacement per distinct key in one body. Pattern execution has bounded state per atom and work proportional to pattern length times scalar count. A large substituted body still costs memory before the compose size check. A full file render can read a leaf again during status and verify. The composition benchmark does not measure that I/O.

If both process state and local caches disappear, restore the pinned artifact and catalog from the configured source or use a retained vendor tree with the required selection metadata. An offline run without those materials may fail. No cold recovery time or source load ceiling was measured. No service, database, queue, browser or model request changed.

The person-facing surfaces are CLI output, README and the man page. A temporary copy of the input fixture with `COLUMNS=48 PRAY_NO_VERSION_CHECK=1 target/debug/pray --path "$root" plan` showed nine named origins, file and lock actions and a summary. Replacing false with a quoted Boolean exited 5 with the package, export, destination, input and type. Scope lines fit. Longer diagnostics wrap and repeat the error category in Rust. An empty set adds no origin lines. No new interactive or loading state. The matrix exercised correction and completion. Human review of terminal wrapping and documentation wording remains useful.

### Reproduction and checks

Commands below run from the workspace root. The full suites need local loopback listeners. Sandbox denial of local binds and a fixture Git signing failure preceded the successful runs. The environment override only disables signing for test repositories in the child process. One Rust registry test initially reported a missing file during a concurrent run. The focused run passed all six cases. The cause was not established.

```sh
cargo test -p pray-core --test prayer_inputs
cargo test -p pray-core --lib input_contract
cargo test -p pray-core --test schema_validation input_contract
cargo test -p pray-core --test schema_validation
(cd rubygems/pray-cli && bundle exec rspec spec/pray/prayer_inputs_spec.rb)
(cd npmjs/pray-core && ../node_modules/.bin/tsc -p tsconfig.test.json && node --test dist-test/prayer-inputs.test.js)
make -C rubygems/pray-cli properties
cargo build -p pray-cli
npm run build --prefix npmjs/pray-cli
ruby usr/scripts/lock-matrix.rb inputs
ruby usr/scripts/lock-matrix.rb input-contract
ruby usr/scripts/lock-matrix.rb input-selection
ruby usr/scripts/lock-matrix.rb input-removal
ruby usr/scripts/lock-matrix.rb input-fork
ruby usr/scripts/lock-matrix.rb input-leaves
ruby usr/scripts/lock-matrix.rb input-leaves input-selection input-contract input-fork inputs input-removal compose-fragment provisioned
cargo fmt --check
cargo clippy
(cd rubygems/pray-cli && bundle exec rubocop --cache false --format simple $(git ls-files -m -o --exclude-standard lib spec benchmarks))
npm run lint --prefix npmjs/pray-core
npm run lint --prefix npmjs/pray-cli
make loc-check
git diff --check
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false
cargo test -p pray-core --test registry
cargo test
(cd rubygems/pray-cli && bundle exec rspec)
npm test --prefix npmjs/pray-core
npm test --prefix npmjs/pray-cli
```

A sandboxed test run also needed a writable RuboCop cache. The recorded check disables caching. The first contract cases failed on unrecognized policy syntax. Focused API suites passed 3 Rust, 3 Ruby and 4 TypeScript tests after fixes. Rust and TypeScript use seed 127 for 48 trials each. Ruby seed 1 passed 550 property checks including 41 input cases and eight invariant checks with 200 state transitions. A final schema probe accepted an out-of-range length. After adding the same length ceiling and printable ASCII rule as the clients, the focused case and all 11 schema tests passed. The combined matrix passed 24 cases, including cross-reading each writer's lock and comparing destination bytes. The added malformed-token case passed in all three clients. A final `ruby usr/scripts/lock-matrix.rb inputs` run also checked RFC 0125 plan IDs. Changing a shadowed prayer binding changed the preview ID even though the export still won. All three readers agreed on both IDs for every writer.

In an exploratory TypeScript run, switching from registry cache to a vendor tree with `--offline --frozen` returned 3 on a proposed lock change. Comparing locks before and after a normal offline vendor install showed different path and artifact fields. The vendor regression checks an offline install and rejection of an invalid bind after removing the registry cache from the lookup path. It makes no claim that changing the source location preserves a previously frozen lock.

The full suites passed 744 Rust tests (12 ignored), 517 Ruby examples, 299 TypeScript core tests and 101 TypeScript CLI tests. The Ruby allocation test initially failed because it used the earlier tree helper signature. Updating the caller kept the same 1,000-leaf allocation limit. The focused command was `(cd rubygems/pray-cli && bundle exec rspec spec/pray/lockfile_performance_spec.rb:54)`. The earlier Ruby source fixture now uses the documented export field `type` and the TypeScript missing-lock assertions expect 6. Formatting, Clippy, both npm lint and import cycle checks, RuboCop on 41 changed Ruby files and the whitespace check passed. The line-count check reported 173 warnings and zero failures.

### Pressure episode

Darwin arm64. Three processes per language and load, five warmup iterations and 50 measured iterations each. RSS class `process_lifetime`, CPU time as energy proxy and network `not_in_scope`. Input mode uses one custom scalar, one integer list and one Boolean, 32 placeholders with three distinct names per fragment. Baselines include the initial feature implementation. They measure the optimization episode only.

```sh
ruby scripts/pressure-bench.rb --self-test
PRAY_BENCH_INPUTS=1 PRAY_BENCH_PACKAGES=1 PRAY_BENCH_ITERATIONS=50 PRAY_BENCH_WARMUP=5 ruby rubygems/pray-cli/benchmarks/compat_bench.rb
PRAY_PRESSURE_SAMPLES=3 make pressure-bench PRESSURE_ARGS="--gate --json"
PRAY_BENCH_INPUTS=1 PRAY_PRESSURE_SAMPLES=3 make pressure-bench PRESSURE_ARGS="--gate --json"
PRAY_BENCH_INPUTS=1 PRAY_BENCH_PACKAGES=100 PRAY_BENCH_ITERATIONS=50 PRAY_BENCH_WARMUP=5 ruby rubygems/pray-cli/benchmarks/compat_bench.rb
PRAY_BENCH_INPUTS=1 PRAY_PRESSURE_SAMPLES=3 make pressure-bench PRESSURE_ARGS="--gate --json"
PRAY_PRESSURE_SAMPLES=3 make pressure-bench PRESSURE_ARGS="--gate --json"
```

The self-test separated parse, resolve, render and lock p95 at 9.5, 100584.04, 20 and 4714.04 us. Calibration on one Ruby package gave 102.96, 688.42, 536.58 and 125.58 us, 42.46 ms elapsed, 42.36 ms CPU, 33587200 bytes RSS, 1010 input bytes and 206 output bytes.

The four ladder commands returned make status 2. Legacy went from 14 to 12 misses. Input mode went from 15 to 15. The existing version 2 gate covers loads 1 and 10 only. Preserve all misses below. No limit was written. Proposed headroom remains 1.15 times the maximum timing and 1.15 times median RSS.

The primary series for every cycle was Ruby render p95 at 100 packages. An isolated temporary driver (`python3 inputs-cooker.py`, outside the checkout) applied one candidate at a time, ran the 100-package command three times and restored rejected edits. Require unchanged input size and output digest, maximum at most 18474.796 us (baseline maximum times 1.15), and median below 95% of the last accepted median. The median fell from 14195.58 to 3512.92 us in cycle 1 and to 3299.33 us in cycle 3. Subsequent code and process variation are included in the independent final run.

- Rust input render p95 at 100 packages, median of three in us, went from 841.67 to 803.0.
- Ruby input render p95 at 100 packages, median of three in us, went from 14195.58 to 4894.29.
- npm input render p95 at 100 packages, median of three in us, went from 2282.0 to 2092.13.

All three clients produced identical output digests at each load for each fixture. Each before and after pair retained the same input and output sizes and digest. Samples below give parse, resolve, render and lock p95 in us, elapsed and CPU in ms, then RSS in bytes. A slash separates processes. The individual timing series are independent of CLI startup and network activity.

```text
legacy before 2026-12-20T15:40:37Z to 2026-12-20T15:40:49Z
1 sha256:5742e01bbf663d1d2f04c3562126ec6fd494cba46d081239fa216c3be39237a5
1 rust 278 in 48 out  4.21,91.58,1.54,5.12,4.81,4.81,8011776 / 4.42,99.58,1.62,4.21,5.15,5.15,8093696 / 4.21,77.62,1.54,4.25,4.59,4.59,8077312
1 ruby 278 in 48 out  91.71,526.25,88.38,129.83,27.01,26.97,33193984 / 107.08,648.71,14.25,141.92,29.06,29.04,33800192 / 88.75,593.58,6.5,133.12,25.78,25.76,33669120
1 npm 278 in 48 out  95.58,341.38,24.96,81.75,18.09,29.39,70909952 / 90.79,387.38,23.42,81.83,18.57,29.13,70746112 / 89.88,342.75,21.83,77.83,16.8,26.5,70647808
10 sha256:78095a5bec525652cda466b95faeea29d35790ea4053da0a0674d1eaca53c020
10 rust 2573 in 489 out  15.12,828.04,13.67,35.54,37.88,37.87,8421376 / 14.92,810.38,12.0,34.88,37.62,37.59,8437760 / 14.54,624.33,11.54,36.21,36.21,36.17,8503296
10 ruby 2573 in 489 out  680.96,2214.21,83.17,1013.75,180.17,179.91,34062336 / 675.83,2435.75,83.29,1114.79,188.07,187.89,34422784 / 654.46,2165.88,77.04,977.38,175.01,174.86,33652736
10 npm 2573 in 489 out  288.0,1543.21,49.29,129.29,84.28,141.26,79364096 / 253.71,1761.17,51.25,146.92,87.58,144.31,84131840 / 248.21,1403.04,40.38,148.58,81.72,134.25,76038144
100 sha256:49d47968373283b34a91e99149d1f773eb3d5e5b050152a3881535b9cf5fb285
100 rust 25523 in 4899 out  121.88,6368.71,124.92,365.88,357.67,357.35,10780672 / 121.21,7307.71,121.21,308.21,382.0,381.73,11075584 / 124.92,6592.12,116.62,294.88,341.11,341.04,11124736
100 ruby 25523 in 4899 out  5238.0,21938.79,629.21,9205.58,1812.88,1811.45,36831232 / 3354.21,19038.58,546.38,8386.75,1662.32,1661.0,36290560 / 3683.92,20571.58,524.25,8111.21,1672.24,1669.97,36061184
100 npm 25523 in 4899 out  714.04,10929.83,232.79,872.46,642.71,894.01,110428160 / 747.42,9757.08,287.17,853.75,587.08,816.01,109805568 / 752.0,10245.96,219.5,819.96,593.96,837.97,110313472
gate misses (measured/ceiling)
1 rust wall_ms 4.81/3
1 rust cpu_ms 4.81/3
1 rust peak_rss_bytes 8077312/4371252
10 rust wall_ms 37.62/13
10 rust cpu_ms 37.59/13
10 rust peak_rss_bytes 8437760/5143757
10 rust resolve_p95_us 810.38/807
1 ruby wall_ms 27.01/16
1 ruby cpu_ms 26.97/16
10 ruby wall_ms 180.17/84
10 ruby cpu_ms 179.91/84
1 npm wall_ms 18.09/17
10 npm wall_ms 84.28/42
10 npm cpu_ms 141.26/71

inputs before 2026-12-20T15:40:50Z to 2026-12-20T15:41:09Z
1 sha256:02e7758ba73e1a6a9ed2252eae19a2afec3283e40c8b198410f72ceaa099a917
1 rust 1010 in 206 out  4.92,122.62,11.0,6.71,7.31,7.31,8142848 / 4.58,86.79,8.29,4.29,5.33,5.33,8192000 / 3.54,88.17,8.92,5.33,5.4,5.4,8142848
1 ruby 1010 in 206 out  94.04,515.42,471.0,119.67,41.3,41.3,33341440 / 106.58,633.04,542.83,109.62,44.36,44.33,34111488 / 105.54,493.92,456.08,113.38,41.13,41.1,33718272
1 npm 1010 in 206 out  83.75,305.83,122.13,51.42,24.13,39.88,71680000 / 84.29,367.29,109.58,36.63,23.35,39.82,72105984 / 86.79,360.08,115.13,31.96,23.89,39.65,71909376
10 sha256:cadaee1f65f217326dcc8cec1fa6135a5bb95a774521187e2e8b8fa786d2adfc
10 rust 9893 in 2069 out  14.92,660.62,82.17,35.79,41.19,41.18,8699904 / 13.75,660.88,91.25,30.25,41.67,41.65,8667136 / 13.33,670.08,90.92,32.46,42.38,42.35,8732672
10 ruby 9893 in 2069 out  609.67,3528.62,2669.88,944.62,330.61,330.29,36143104 / 637.21,4265.75,2762.96,985.04,339.04,338.9,36405248 / 690.62,3651.42,1522.79,941.38,325.59,325.23,34734080
10 npm 9893 in 2069 out  195.42,1801.75,506.67,158.58,115.61,219.65,89014272 / 174.13,1971.33,471.79,134.5,114.14,217.06,89505792 / 154.42,1933.08,440.42,131.46,113.81,216.43,89374720
100 sha256:794faa8bbf01460ef02c37aaa9b5bd09e14b01b2f3eea6587578d596de9108e6
100 rust 98723 in 20699 out  120.04,7030.12,843.83,312.5,409.12,407.5,11665408 / 127.29,6536.92,809.08,303.33,415.65,415.5,12173312 / 117.21,8000.75,841.67,296.54,429.6,429.38,12435456
100 ruby 98723 in 20699 out  3354.46,35049.71,14195.58,9090.0,3212.65,3209.49,42057728 / 3746.21,39397.0,16065.04,8765.12,3437.63,3435.43,39878656 / 3402.29,34845.21,13977.79,8287.46,3206.24,3203.74,41041920
100 npm 98723 in 20699 out  705.25,12678.46,2154.0,827.04,832.15,1129.28,110133248 / 693.29,13217.46,2425.83,831.21,846.47,1143.78,110919680 / 690.42,12656.0,2282.0,822.13,831.22,1107.21,109674496
gate misses (measured/ceiling)
1 rust wall_ms 5.4/3
1 rust cpu_ms 5.4/3
1 rust peak_rss_bytes 8142848/4371252
10 rust wall_ms 41.67/13
10 rust cpu_ms 41.65/13
10 rust peak_rss_bytes 8699904/5143757
1 ruby wall_ms 41.3/16
1 ruby cpu_ms 41.3/16
10 ruby wall_ms 330.61/84
10 ruby cpu_ms 330.29/84
1 npm wall_ms 23.89/17
1 npm cpu_ms 39.82/30
10 npm wall_ms 114.14/42
10 npm cpu_ms 217.06/71
10 npm peak_rss_bytes 89374720/87801856

inputs after 2026-12-20T16:03:01Z to 2026-12-20T16:03:18Z
1 rust 1010 in 206 out  8.88,174.42,12.71,8.17,9.08,9.08,8192000 / 3.25,90.12,9.42,5.79,5.37,5.37,8273920 / 4.75,86.83,8.62,5.04,5.38,5.38,8224768
1 ruby 1010 in 206 out  78.71,501.33,255.42,136.79,36.44,36.42,33046528 / 103.42,619.0,67.54,387.04,36.28,36.26,33161216 / 76.54,624.38,363.67,152.67,36.74,36.71,33308672
1 npm 1010 in 206 out  88.25,339.04,116.29,30.96,24.12,40.32,71892992 / 93.75,406.04,117.42,30.17,25.07,40.5,72040448 / 86.58,390.79,115.83,30.96,23.92,40.64,71958528
10 rust 9893 in 2069 out  13.67,864.58,82.08,30.29,43.78,43.77,8732672 / 15.46,646.17,85.21,32.12,41.53,41.53,8765440 / 20.92,668.0,80.21,34.08,42.28,42.25,8798208
10 ruby 9893 in 2069 out  768.33,3612.92,506.5,957.54,265.47,264.88,36814848 / 576.96,3623.0,780.5,1055.96,269.92,269.72,36208640 / 899.58,3947.67,480.83,1031.08,272.91,272.75,36454400
10 npm 9893 in 2069 out  170.63,1908.33,451.46,162.42,114.12,216.03,89653248 / 176.58,1958.13,475.33,131.92,112.32,214.55,90161152 / 169.46,2064.71,400.21,150.17,113.07,214.26,89309184
100 rust 98723 in 20699 out  118.96,6411.5,803.0,359.17,405.33,405.19,11911168 / 131.25,7824.83,804.75,306.33,421.28,421.04,12713984 / 121.46,6412.33,784.62,309.21,403.78,403.71,11911168
100 ruby 98723 in 20699 out  3380.46,34230.83,4894.29,8566.88,2570.99,2570.08,46350336 / 3663.96,38383.71,5467.96,8511.62,2723.01,2721.93,46333952 / 3390.04,34698.88,3271.96,8070.58,2593.05,2590.81,46743552
100 npm 98723 in 20699 out  701.29,12610.71,2092.13,828.71,805.65,1089.33,109756416 / 648.04,12528.08,2153.63,830.0,818.74,1097.62,110428160 / 653.25,12457.92,2086.5,827.71,803.32,1083.1,109395968
gate misses (measured/ceiling)
1 rust wall_ms 5.38/3
1 rust cpu_ms 5.38/3
1 rust peak_rss_bytes 8224768/4371252
10 rust wall_ms 42.28/13
10 rust cpu_ms 42.25/13
10 rust peak_rss_bytes 8765440/5143757
1 ruby wall_ms 36.44/16
1 ruby cpu_ms 36.42/16
10 ruby wall_ms 269.92/84
10 ruby cpu_ms 269.72/84
1 npm wall_ms 24.12/17
1 npm cpu_ms 40.5/30
10 npm wall_ms 113.07/42
10 npm cpu_ms 214.55/71
10 npm peak_rss_bytes 89653248/87801856

legacy after 2026-12-20T16:03:19Z to 2026-12-20T16:03:31Z
1 rust 278 in 48 out  6.42,120.46,2.0,6.88,6.45,6.45,8159232 / 4.54,76.88,1.5,4.75,4.59,4.59,8110080 / 3.96,80.67,1.62,5.04,4.58,4.58,8126464
1 ruby 278 in 48 out  102.25,613.54,11.46,129.33,25.86,25.84,33570816 / 95.04,617.79,6.54,139.79,25.83,25.78,32702464 / 94.67,740.71,6.79,130.0,25.75,25.73,32571392
1 npm 278 in 48 out  90.67,405.46,23.71,27.92,17.06,26.64,70647808 / 86.58,435.5,21.63,27.79,16.98,26.72,70369280 / 95.25,403.92,20.58,29.46,16.95,26.48,70221824
10 rust 2573 in 489 out  14.33,632.75,11.75,33.33,35.29,35.29,8454144 / 15.5,578.29,11.58,33.79,33.95,33.94,8552448 / 14.58,743.71,15.25,29.88,35.62,35.61,8601600
10 ruby 2573 in 489 out  558.88,2133.92,98.79,965.33,176.47,176.42,34029568 / 671.12,2118.79,85.92,961.71,173.32,173.3,33914880 / 712.08,2098.92,88.54,1017.92,173.93,173.87,34209792
10 npm 2573 in 489 out  285.5,1510.25,38.54,126.63,81.38,133.12,83820544 / 264.46,1395.0,36.25,140.63,79.11,131.1,83689472 / 259.54,1423.33,40.96,136.25,79.51,131.42,83771392
100 rust 25523 in 4899 out  119.54,5657.0,128.17,311.21,326.56,326.46,10649600 / 121.29,5478.33,113.42,298.42,329.24,329.22,10633216 / 119.29,5895.42,126.12,305.75,332.58,332.5,10780672
100 ruby 25523 in 4899 out  3554.08,20673.21,556.33,7928.92,1653.45,1652.84,38928384 / 3430.54,20253.46,586.79,8506.08,1660.08,1659.86,37224448 / 3740.0,20952.83,559.54,8367.5,1684.92,1684.63,37896192
100 npm 25523 in 4899 out  747.13,10717.38,206.46,812.42,591.44,831.05,110084096 / 749.92,9859.33,303.38,804.25,594.29,832.17,110018560 / 719.96,9843.33,242.25,910.71,590.05,825.55,112541696
gate misses (measured/ceiling)
1 rust wall_ms 4.59/3
1 rust cpu_ms 4.59/3
1 rust peak_rss_bytes 8126464/4371252
10 rust wall_ms 35.29/13
10 rust cpu_ms 35.29/13
10 rust peak_rss_bytes 8552448/5143757
1 ruby wall_ms 25.83/16
1 ruby cpu_ms 25.78/16
10 ruby wall_ms 173.93/84
10 ruby cpu_ms 173.87/84
10 npm wall_ms 79.51/42
10 npm cpu_ms 131.42/71

Ruby input trials, 100 packages, 98723 input bytes, 20699 output bytes
1 2026-12-20T15:42:18.983658+00:00 keep reuse each typed replacement in one body
3473.46,37199.88,3648.42,8548.25,2677.77,2675.67,48726016 / 3592.96,36525.46,3512.92,8861.96,2679.56,2678.04,46923776 / 3552.79,34891.75,3339.96,8693.83,2670.44,2668.65,46399488
2 2026-12-20T15:42:27.688357+00:00 discard build ASCII range as bit mask
3397.67,34258.0,3362.5,8341.46,2547.81,2545.48,48119808 / 3411.92,34300.17,3378.83,8692.33,2569.34,2567.75,48332800 / 3471.92,38749.58,3726.88,9060.12,2694.0,2692.07,47366144
3 2026-12-20T15:42:36.492380+00:00 keep short circuit scope lookups
3674.46,36362.88,3270.58,8564.75,2660.39,2658.67,46514176 / 3344.71,34508.29,3299.33,8522.42,2583.18,2581.44,48365568 / 3411.54,36602.25,3922.33,9199.33,2655.43,2653.8,47202304
4 2026-12-20T15:42:45.261576+00:00 discard skip rendered element array for JSON lists
3592.5,37678.92,3767.38,8726.79,2666.35,2665.1,48316416 / 3883.71,38107.0,3387.38,8483.92,2645.81,2643.6,46678016 / 3413.04,34213.62,3333.29,8089.62,2565.1,2562.8,47955968
5 2026-12-20T15:42:54.320870+00:00 discard bypass inline list regexp on scalars
3384.12,38442.58,3912.38,8638.33,2689.18,2687.32,46071808 / 3718.21,39874.67,3840.54,8684.83,2807.91,2804.08,45514752 / 3941.5,36881.71,3346.08,8575.38,2640.86,2637.04,48496640
6 2026-12-20T15:43:03.151575+00:00 discard single atom pattern fast path
3474.88,34051.46,3322.38,8165.92,2562.08,2558.91,48054272 / 3390.58,38421.71,3865.83,8831.71,2736.54,2732.64,47857664 / 3735.33,36792.29,3804.33,8884.29,2623.27,2621.58,45711360
7 2026-12-20T15:43:11.891272+00:00 discard avoid per-token captures array
3912.75,35813.21,3198.92,8106.58,2612.15,2609.94,47644672 / 3480.5,34648.62,3202.75,8381.92,2584.6,2582.19,46694400 / 3478.08,36799.71,3642.92,8918.29,2643.58,2641.6,47579136
8 2026-12-20T15:43:20.721929+00:00 discard skip unused-key walk for default-only projects
3763.0,36657.79,4037.88,8729.0,2668.17,2666.78,47742976 / 3679.88,35784.71,3284.25,8521.79,2609.59,2608.19,47693824 / 3359.71,36829.38,3287.54,8436.88,2626.94,2624.65,47923200
9 2026-12-20T15:43:29.636510+00:00 discard validate single scalar without temporary arrays
3414.25,38701.92,4003.38,8509.67,2672.11,2669.94,48529408 / 3641.46,37817.62,3346.29,8524.29,2675.25,2673.56,48103424 / 3625.88,37317.67,3604.79,8762.75,2660.92,2659.39,48447488
10 2026-12-20T15:43:38.469545+00:00 discard one lookup for non-nil cached text
3435.25,34587.92,3337.29,8536.33,2569.37,2566.83,48463872 / 3472.71,37564.33,3283.17,8782.08,2639.93,2637.43,48168960 / 3754.33,38370.5,3870.88,8849.92,2713.55,2711.74,47513600
```

## Next

Keep the RFC Experimental. Investigate the existing wall time, CPU and RSS misses separately. Include large tree workloads when assessing the cost of file validation. The 100-package render measurements alone cannot establish compliance at other loads.

## Source

- [RFC 0127](../../rfcs/0127-prayer-input-contract.md) and [input fixtures](../../testdata/shared/inputs/)
- [Lock matrix](../../usr/scripts/lock-matrix.rb), [contract](../../usr/scripts/input-contract.rb), [selection](../../usr/scripts/input-leaves.rb) and [refresh and vendor](../../usr/scripts/input-fork.rb)
- [Benchmark](../../scripts/pressure-bench.rb), [input load](../../testdata/shared/inputs/pressure.prayspec) and [published limits](../../scripts/pressure-ceilings.json)
