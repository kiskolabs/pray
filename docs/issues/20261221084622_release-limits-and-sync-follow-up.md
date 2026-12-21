# Release limits and sync follow-up for 1.31.0

## Participants

Andrei Makarov

## Decisions

Hold the release. The five local size checks and the frozen Deno runs pass. The full compatibility gate still fails. Use its original limits, including lifetime peak RSS. An isolated lock timing has no role in the decision. No commit, tag, publication or change to the checked-in budgets.

This updates [the December 21 queue](../reviews/20261221081037_backlog-review-before-1-31-0.md#next) for A1-A10, B1, B2 and part of B4. Other priorities and conditions remain there.

## Effects

Local working tree based on `4cd45dc`, Darwin arm64, Rust 1.99.1, Ruby 4.0.7, Node 22.14.0, npm 10.9.2. Results apply to this working tree. See the [change record](../changelogs/20261221084225_sync-and-package-limits.md) for user-visible changes and the migration warning.

### Full pressure gate

`ruby scripts/pressure-bench.rb --self-test` passed. `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` exited 2 before changes and on both final runs. The counts were 14, 15 and 15 failures. Five fresh processes per implementation and load, five warmup and 50 measured iterations per operation. `ruby tmp/iteration/final-pressure.rb` checked matching byte counts, workload and output digests.

Both final runs missed wall and CPU time at one and ten packages on all three clients. npm CPU at one package rose from 29.99 ms to 30.51 and 30.54 against 30. Rust also missed both RSS limits and the ten-package resolve p95. The timing changes at ten packages do not establish an overall pass. No checked-in limit at 100 packages.

Each cell gives the initial, first final and confirmation medians followed by the ceiling. Time is in milliseconds except for resolve p95 in microseconds. Peak RSS is in bytes.

```text
tool    n wall_ms                       cpu_ms                         peak_rss_bytes                          resolve_p95_us
rust    1 4.98/5.17/4.99/3              4.97/5.17/4.96/3               8060928/8060928/8060928/4371252         100.58/96.92/87.08/114
rust   10 42.15/39.81/40.92/13          41.92/39.75/40.69/13           8437760/8536064/8486912/5143757         925.54/971.54/868.5/807
rust  100 392.3/404.36/391.68/-         390.87/402.99/390.68/-         11223040/11304960/11403264/-            7598.79/8045.38/7643.58/-
ruby    1 25.23/21.87/22.17/16          25.17/21.66/22.08/16           33439744/33587200/32882688/37513626     747.08/474.79/587.38/2038
ruby   10 150.11/135.79/135.05/84       149.54/135.3/134.43/84         35028992/34045952/34144256/38097716     2650.92/2422.71/2616.12/4672
ruby  100 1483.09/1301.38/1309.62/-     1470.08/1284.09/1301.46/-      40026112/37421056/38813696/-            25788.21/23288.92/22523.21/-
npm     1 19.15/19.58/19.36/17          29.99/30.51/30.54/30           70893568/70762496/70713344/81791386     539.67/445.13/474.5/1320
npm    10 91.04/85.87/86.27/42          148.55/137.75/139.64/71        84262912/80543744/84295680/87801856     1846.67/1612.38/1740.5/3039
npm   100 673.35/625.11/620.7/-         928.42/878.34/879.62/-         112361472/111116288/111509504/-         12595.17/11050.04/10883.21/-
```

### Read and parse measurements

The original profiler could no longer locate statements after minification. `ruby usr/scripts/compat-resolution-profile.rb tmp/iteration/after.json` passed after moving timer insertion ahead of the same packer. It alternated 45 ordinary and 45 instrumented processes. Each instrumented process recorded 55, 550 or 5,500 specification reads and as many parses over 55 resolutions. The fixture showed no extra pass within a resolution. A cross-resolution cache would need an independent freshness contract.

Median total milliseconds per instrumented process. Discovery lists the package directory. The read includes access checks. Parsing starts from the loaded specification. Files covers declared exports. These are separate logical intervals, with the same encoding boundaries as the [earlier measurements](../reviews/20261221075119_resolution-and-release-budgets.md#repeated-resolution).

```text
tool    n discover_ms   read_ms  parse_ms  files_ms
npm     1       1.530     1.367     2.778     1.854
npm    10      12.577    12.279    11.451    15.855
npm   100     118.640   110.420    64.766   146.641
ruby    1       2.056     1.641     4.892     1.993
ruby   10      17.904    15.733    24.259    19.209
ruby  100     204.208   188.101   256.850   234.354
rust    1       0.948     0.767     0.146     0.971
rust   10       9.400     8.202     1.330     9.744
rust  100      98.291    90.617    13.902   107.888
```

In 15 uninstrumented Rust starts, the pre-fixture peak was 6,144,000 bytes. Controls measured median entry peaks of 1,916,928 for a plain process, 5,357,568 with CoreFoundation, 5,799,936 with Security and 5,816,320 with the benchmark's framework linkage. Both individual framework controls already exceeded the larger limit of 5,143,757. These are process observations on this host. They do not assign ownership of specific bytes to a framework.

`ruby tmp/iteration/setup-final.rb` ran 45 additional setup controls with matching workload and digest. At one and ten packages the median setup peaks were 7,143,424 and 7,602,176 bytes for Rust, 32,014,336 and 31,916,032 for Ruby, 67,878,912 and 70,664,192 for Node. Both final full runs stayed within the Ruby and npm RSS limits.

### Packaging and runtime checks

`make size-check` stopped at the Rust failure before changes. The other starting sizes come from the [artifact inventory](../reviews/20261221075119_resolution-and-release-budgets.md#package-sizes). The same command passed all five checks after changes. Units are bytes except for the final count.

```text
artifact             before    after    limit    spare
Rust CLI            9734608  9124752  9500000   375248
Ruby gem             158720   146944   147456      512
npm core packed      181750   154275   163840     9565
npm core unpacked    764143   469291   700000   230709
npm core entries        417      400      400        0
```

- `CARGO_PROFILE_RELEASE_LTO=fat cargo build --release --locked -p pray-cli` produced 9,141,296 bytes before the sync changes. Full link-time optimization trades build work for shipped size. The size check rebuilt the CLI using the updated workspace profile.
- `bash tmp/iteration/packs-final.sh` used `npm pack --ignore-scripts --json` for both packages and `gem build pray-cli.gemspec` followed by `gem unpack`. The extracted clients and release CLI returned 1.31.0. All three produced equal parsed JSON for `analyze --prayspec fixtures/render/inputs/packages/base/base.prayspec --config testdata/shared/analysis/cases.json --format counts`. The npm check linked installed runtime dependencies into the temporary consumer. All 378 prior distribution paths from the local 1.30.0 comparison were present. Imports of both library entries, both parse entries and the analysis entry succeeded.
- In `npmjs/pray-core`, `../node_modules/.bin/tsc --noEmit --ignoreConfig --strict --module nodenext --target ES2022 --types node $(find dist -name '*.d.ts')` passed. `npm --prefix npmjs/pray-core run test:workers-parse` and `npm --prefix npmjs/pray-cli run test:workers-parse` passed. In each copied workspace package, `npx --yes jsr publish --allow-dirty --dry-run` passed serially. The offline tool lookup had failed with ENOTCACHED.
- In a clean copy of `npmjs`, `npm ci --ignore-scripts --no-audit --no-fund --offline`, `npm -w pray-core run test:deno`, `npm -w pray-cli run test:deno`, `npm -w pray-core run test:bun` and `npm -w pray-cli run test:bun` passed. Deno reported 10 tests and 41 steps plus both smoke checks. `cmp npmjs/deno.lock tmp/iteration/final/npmjs/deno.lock` passed. Deno warns that package-level overrides only apply at the workspace root.
- The npm lock adds 27 development entries for esbuild 0.28.2, including 26 optional platform binaries. No existing npm dependency version changed. The Deno lock went from 198 to 116 npm entries, removed madge and aligned semver 7.8.6 and TypeScript 7.0.2 with declared ranges. smol-toml stayed at 1.9.1. Deno and npm resolve some development tools independently.
- `du -sk npmjs/node_modules` changed from 127576 to 138084 KiB. In `npmjs/pray-core`, `/usr/bin/time -l node scripts/runtime-smoke.mjs` reported user/system CPU seconds 0.09/0.08 then 0.08/0.03 and peak RSS 68,583,424 then 67,960,832 bytes. These single local observations include the build changes. They cannot isolate the effect of one dependency.

### Targeted regressions and cost

- `ruby tmp/iteration/compare-parse.rb` alternated six runs per variant with 100 in-memory specifications, five warmup passes and 25 measured passes. Median CPU time per 2,500 parses was 122.00 ms at baseline, 133.04 ms with repeated character conversions and 91.69 ms with literal ASCII byte cases. Allocations fell from 1,234,509 to 625,009 with equal serialized results. The intermediate version lost the gain from the ten initial trials and was discarded. The quoted equals regression failed before the assignment fix.
- `ruby tmp/iteration/compare-node.rb` alternated six pairs of isolated resolution runs. At ten packages the median wall time went from 93.96 to 79.24 ms, CPU from 136.14 to 117.17 ms and peak RSS from 74,563,584 to 81,518,592 bytes. At 100 packages wall went from 703.97 to 600.09 ms and CPU from 885.47 to 795.89 ms. Output digests matched. Treat these as diagnostic measurements during other checks.
- With `PRAY_BENCH_PACKAGES=10 PRAY_BENCH_ITERATIONS=50 PRAY_BENCH_WARMUP=5`, `node --import ./tmp/iteration/fs-count.mjs tmp/iteration/count.mjs --profile-stage=resolve` and the candidate copy `leaf-count.mjs` counted 2,750 then 1,650 calls to lstatSync. Both made 550 directory reads, 1,155 file reads including manifests and 1,100 explicit opens, descriptor checks and closes each. These are Node API calls. Physical disk access can differ. The three source-path tests passed on Node and Deno. [Bun 1.2.9 failed to load node:test](../dependencies/20261221084939_bun-node-test-caller-origin.md) in this extra check. Substituting bun:test in a temporary test copy passed all three. No runner substitution in shipped code.
- Tests first reproduced implicit peer traversal, HTTP redirect following, a changed artifact origin, late rejection of excessive peers, inaccurate peer counts, incomplete and oversized request handling, and unbounded response reads. `cargo test --locked -p pray-cli --test install_sync_discovery --test install_sync --test install_beta_e2e`, `cargo test --locked -p pray-transport --test http_limits --test torrent_piece_fetch` and the full suites passed after fixes. Check existing mirrors before relying on their local peer lists.
- Ruby initially reported a missing tool for invalid compressed data and for a malformed frame after excess output. `bundle exec rspec spec/pray/archive_spec.rb spec/pray/sync_spec.rb` passed 18 examples after fixes. `/usr/bin/time -l ruby -Itmp/iteration/final-ruby/ruby/lib tmp/iteration/expand.rb` and `/usr/bin/time -l ruby -Irubygems/pray-cli/lib tmp/iteration/expand.rb` used 128 concatenated frames of 1 MiB each. Both rejected the payload. Peak process RSS went from 167,329,792 to 143,622,144 bytes. A single large read reduced this to 99,352,576 but took 98,713,600 bytes for 30 small decodes versus 34,734,080 with bounded chunks. The archive limit applies to output bytes. It does not cap total process RSS.

### Verification

- `cargo test --locked --workspace --no-fail-fast` passed 751 tests, 12 ignored. `cargo test --locked --release -p pray-core --lib shared_dependency_four_parents_match_exhaustive_assignments -- --ignored --nocapture`, `cargo test --locked -p pray-core --test git_source_fetch_bytes -- --ignored --test-threads=1` and `cargo test --locked -p pray-bench -- --ignored --test-threads=1` covered the other 12. The exhaustive test found all 152,128 feasible cases with at most 112 lookups.
- In `rubygems/pray-cli`, `bundle exec rspec` passed 532 examples. `npm --prefix npmjs/pray-core test` passed 308 tests and `npm --prefix npmjs/pray-cli test` passed 101. `cargo build --locked -p pray-cli && ruby usr/scripts/lock-matrix.rb` passed 139 checks during the iterations. The matrix started before final parser tuning and sync wording changes. After the last changes, `cargo build --locked -p pray-cli && ruby usr/scripts/lock-matrix.rb inputs compose-fragment provisioned` passed all nine combinations, including strict verification, frozen and locked installs and checks for unintended rewrites.
- `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings`, `npm --prefix npmjs/pray-core run lint`, `npm --prefix npmjs/pray-cli run lint`, `bundle exec rubocop --cache false` in the gem, `git diff --check` and `make loc-check` passed. The line check reported 174 warnings and no failures.
- Temporary scripts under `tmp/iteration` were local probes. The maintained checks are the full pressure harness, resolution profiler, package-size command and regression suites.

## Next

- A1-A2 and A10 remain open. On the release runner, alternate the selected revision with the unchanged control. Compare startup linkage and full RSS before attempting further resolver changes. Preserve certificate validation, process-lifetime measurement and every limit. If the control also fails, establish the runner and workload difference first.
- A3-A4 improved local costs. Next count Rust filesystem operations in discovery and checked reads on large and small directory trees. Compare the cost of directory traversal with one declared file and many. Preserve detection of renamed parents, ambiguous specifications and edits between resolutions. Repeat the Ruby parser comparison with large and invalid specifications, then measure unchanged installs.
- A5-A8 pass locally. Repeat all five size checks, type and packed-consumer checks and both frozen installs from the final commit. Adding even one npm entry would exceed the limit. Measure release build time and memory on the intended platforms.
- A9 remains open. Run Windows install, verify, drift and recovery and the failed tag scenarios on the chosen revision. Repeat the matrix end to end on that revision. Recheck all budgets and dry runs before deciding whether to release.
- B1 operator action. Review existing lists for previously advertised peers. B2 follow-up. Measure server RSS during concurrent slow or incomplete requests and verify the next valid request on each client. B4 follow-up. Compare the same expansion, sparse file, duplicate and link fixtures in all three clients. Check Node's existing subprocess output cap at the boundary. Keep B3 and the other items in the linked queue.

## Source

- [Release issue](20261220212326_prepare-1-31-0-release.md)
- [Limits](../../scripts/pressure-ceilings.json) and [package sizes](../../scripts/check-package-sizes.rb)
- [Resolution measurements](../../usr/scripts/compat-resolution-profile.rb)
- [Sync and package changes](../changelogs/20261221084225_sync-and-package-limits.md)
