# Git update progress and repeated refreshes

## Participants

Andrei Makarov

## Decisions

Show the operation in progress on terminal stderr and with `-v`. Keep progress out of quiet and JSON output. Keep the write report on stdout after the journal commits. A failed operation may show progress and an error. It must not report a successful write.

Budget one successful tip refresh per used Git URL and reference per command. A new clone supplies its own tip. Separate subdirectories share the commit but each needs its own fresh catalog. Missing locked objects, filter fallback and fork base recovery are separate work. Offline operation must make zero remote requests.

The remote supplies the selected commit. The lockfile supplies existing pins. The shared bare store and project catalogs can be rebuilt from the remote when the commit is available. The command remembers only exact revisions and which catalog paths it rebuilt. It checks trust again on reuse. A later command selects afresh. Losing the cache offline can prevent installation.

## Effects

Reproduced on Rust 1.31.0 at `16a2dd9` with local repositories. All findings below were observed with high confidence.

- Medium. A missing origin caused 20 fetch attempts for ten packages. GitSourceSet now remembers a failed checkout for the pass. One filtered attempt and one compatibility fallback remain. A new command succeeded after restoring the origin.
- Medium. The latest and major commands selected a tip twice. Git forks independently selected a branch twice. A moving source could invalidate a choice between passes. Keep a single selection across discovery, upstream planning and resolution. Skip the second resolution when neither constraints nor fork planning require it. A regression moves the shared cache between passes and checks both pins and the next command.
- Medium. The write check looked for the default catalog prefixes even with a declared subdirectory. A shared-tip experiment also left a damaged second catalog in place. Check the same prefixes used for extraction and rebuild each distinct catalog once.
- Medium. The final report was the first output on a successful write. Dry-run and verbose output also missed the first fetch. Emit resolution, transfer, lock wait, preparation and application progress at their actual boundaries. The Git trace and CLI stderr share an append-only test stream so late notices fail the check.

At 40 terminal columns the stage lines fit without animation. No source URL, local path or revision is included in progress. Existing reports can wrap. Checked changed, unchanged, preview, offline, contention and failure runs. A mismatched plan ID stopped before application and left stdout empty. No service, worker, account lifecycle, browser, deployment or model inference is involved in this command. No external service or assistive technology was tested.

### Pressure runs

From 2026-12-22 15:03 to 15:16 UTC on macOS arm64. Three samples per load, one command at a time. Network was out of scope. The local Git probe used a debug CLI, a 40-column pseudo-terminal, a monotonic timer from spawn, Git trace2 start events and wait4 process-lifetime RSS. CPU time is an energy proxy. Cache growth is the fixture file size delta. No ship-size claim. The first changed run populates new artifacts. Subsequent runs reset the manifest and lock. Background compilation and tests overlapped some samples.

The temporary driver used `bash tmp/update-audit/measure tmp/update-audit/before 10 warm change preview verbose cold majorchange plain offline plan outdated` for the control. Iterations used `bash tmp/update-audit/measure target/debug/pray 10` followed by the case names below. It published sample packages at 1.0.0, installed from one file origin and published 2.0.0 for constraint changes. The fork variant added a branch source. The failure variant moved the origin away. The busy variant held the cache lock for 250 ms. The final comparison used `bash tmp/update-audit/compare` with copies of `cargo build -p pray-cli` before and after the patch, switching build order for the changed case.

Each iteration targeted one count or time. Retained all ten changes at ten packages. The first-output budget is event order before the first transfer, independent of host timing.

1. Unchanged update fetch count fell from two to one in each run by using the first resolution.
2. Cold fetch count after cloning fell from two to zero.
3. Changing constraints required one tip fetch instead of two in latest and major runs.
4. Checking the selected revision reduced catalog archives from two to one on changed runs.
5. The fork case went from four fetches to two, one for each reference.
6. Failed origin attempts fell from 20 to two per command.
7. Resolution notices brought first output below 28 ms in all warm, verbose preview and offline runs.
8. Each Git transfer had a notice before it started, including remote plan and outdated checks.
9. Each contended acquisition printed one wait notice across repeated lock attempts.
10. Each write reported preparation and application once. Previews reported preparation only.

### Local observations

The comparison below lists median first output and elapsed milliseconds. Each condition used three runs per build. The baseline made two fetches and the patch made one in every run.

    packages case     first before/after   elapsed before/after
           1 warm     324.0/21.0           324.6/174.6
           1 preview  160.5/16.2           327.6/150.4
           1 change   351.1/21.2           351.8/281.4
          10 warm     307.7/20.9           308.9/179.6
          10 preview  151.6/16.4           278.8/145.8
          10 change   387.3/22.0           387.9/278.8

Warm is an unchanged write. Preview adds `--dry-run`. Change rewrites version constraints. Rows below group the three samples with slashes and show identical values once. Times are milliseconds. RSS and the signed storage delta are bytes.

    run      case           n clone fetch archive git first wall cpu rss delta
    before   warm           1 0 2 2 31 333.1/324.0/293.8 335.0/324.6/294.4 287.4/279.5/253.4 16203776/16285696/16203776 950/0/0
    before   preview        1 0 2 2 28 155.6/176.0/160.5 336.1/327.6/299.0 268.6/283.1/259.3 16236544/16203776/16269312 950/0/0
    before   change         1 0 2 2 37/31/31 418.8/345.5/351.1 420.3/346.1/351.8 329.3/259.3/263.8 17350656/16646144/16728064 7020/-330/0
    before   warm          10 0 2 2 31 307.7/301.6/317.1 308.9/302.2/317.6 265.1/258.3/270.0 16908288/16891904/16744448 -2017/0/0
    before   preview       10 0 2 2 28 151.6/154.9/143.5 278.8/289.1/271.3 240.9/250.9/236.3 16760832/16826368/16760832 -2017/0/0
    before   change        10 0 2 2 91/31/31 990.9/387.3/379.3 992.4/387.9/380.0 840.4/298.9/291.9 17842176/17367040/17252352 41319/-3293/0
    after    warm           1 0 1 1 17 19.7/21.7/21.0 173.3/174.6/188.4 142.8/143.5/156.0 16236544/16351232/16203776 950/0/0
    after    preview        1 0 1 1 14 16.2/15.2/16.3 145.3/150.4/178.8 121.2/126.4/148.4 16171008/16302080/16302080 950/0/0
    after    change         1 0 1 1 26/20/20 20.4/21.5/21.2 349.8/265.8/281.4 264.7/187.1/198.8 17154048/16515072/16777216 6196/497/0
    after    warm          10 0 1 1 17 20.9/21.7/19.2 179.6/177.4/217.2 148.5/145.6/184.3 16728064/16842752/16646144 -2017/0/0
    after    preview       10 0 1 1 14 16.4/16.3/16.8 147.2/143.1/145.8 122.6/120.1/122.0 16580608/16580608/16695296 -2017/0/0
    after    change        10 0 1 1 80/20/20 21.7/22.0/24.5 902.8/262.2/278.8 763.9/183.4/197.4 17874944/17252352/17285120 43232/-5433/0
    baseline verbose       10 0 2 2 28 147.5/152.1/145.7 283.0/288.5/265.9 246.6/251.6/230.0 16875520/16875520/16891904 -2017/0/0
    baseline cold          10 1 2 2 69 660.0/644.0/671.4 661.2/644.4/672.1 592.3/577.3/601.4 17514496/17465344/17481728 57515
    baseline majorchange   10 0 2 2 64/31/31 676.2/343.5/343.8 677.4/344.2/344.5 568.3/261.8/260.0 17842176/17285120/17235968 34405/-330/0
    baseline offline       10 0 0 0 3 52.7/52.0/56.7 53.8/52.5/57.3 35.1/36.2/39.7 16056320/16023552/16039936 0
    failure  fork          10 0 4 2 57 597.0/576.0/602.0 598.6/576.6/602.6 524.5/505.3/526.8 17465344/17383424/17350656 -2017/0/0
    failure  failure       10 0 20 0 70 601.9/659.8/616.3 603.2/660.4/616.8 521.0/563.9/515.9 14696448/14696448/14647296 0
    red9     busy          10 0 1 1 17 27.6/28.3/20.6 459.1/443.2/426.3 143.7/147.8/140.6 16859136/16842752/16809984 -2017/0/0
    c1       warm          10 0 1 1 17 167.5/165.3/172.3 168.8/165.8/172.9 139.0/137.8/144.4 16613376/16596992/16646144 -2017/0/0
    c2       cold          10 1 0 1 46 441.0/461.8/453.5 442.5/462.4/454.1 394.5/394.4/407.3 17432576/17367040/17334272 59532
    c3       change        10 0 1 2 82/22/22 848.2/283.0/266.6 850.1/283.6/267.3 716.5/207.0/194.6 17842176/17465344/17530880 40161/-2137/0
    c4       change        10 0 1 1 80/20/20 1016.0/268.2/258.1 1017.6/268.8/258.7 865.6/191.4/184.1 18022400/17301504/17481728 43459/-5433/0
    c5       fork          10 0 2 1 42 399.1/424.7/454.1 400.9/425.4/454.5 346.9/369.9/392.5 17432576/17465344/17465344 -2017/0/0
    c6       failure       10 0 2 0 7 77.7/73.9/75.1 78.9/74.3/75.6 57.9/53.5/53.7 14352384/14385152/14352384 0
    c7       warm          10 0 1 1 17 19.8/19.7/27.7 168.7/167.3/176.9 139.1/136.6/140.3 16842752/16760832/16957440 -2017/0/0
    c8       preview       10 0 1 1 14 15.8/15.8/16.6 145.1/134.1/141.7 121.6/112.1/117.9 16711680/16793600/16728064 -2017/0/0
    c9       busy          10 0 1 1 17 20.3/19.6/18.9 454.2/468.5/452.7 172.7/182.1/172.6 16924672/16891904/16826368 -2017/0/0
    c10      change        10 0 1 1 80/20/20 21.5/22.3/21.7 800.0/260.7/263.9 666.6/185.3/188.5 17891328/17170432/17268736 43469/-5433/0

The initial ten-package run is baseline. The failure run includes a separate fork case. Red9 records contention before the wait notice. C1 through C10 are the primary checks for each iteration.

### Verification

- `cargo test -p pray-cli --test update_destinations --test git_path_fork --no-fail-fast` reproduced four failures before fixes. The expanded suites passed all 42 tests.
- `cargo test -p pray-core --test git_source_subdir --test git_source_prepare --test git_source_pinned_fetch --test git_source_offline` passed 11 tests. `cargo test -p pray-core --test git_source_pinned_fetch` passed all three after adding the shared-cache movement case.
- `cargo test -p pray-core --test git_source_fetch_bytes -- --ignored --nocapture` passed with a zero-byte increase in the measured Git object data when unused content grew.
- `cargo test -p pray-bench --test update_scaling --test source_scaling -- --ignored --nocapture` passed all three scaling guards.
- `cargo fmt --check`, `cargo clippy` and `git diff --check` passed. `make loc-check` reported 235 warnings and zero failures.
- `cargo test` first stopped when a local HTTP test could not bind a port in the sandbox. The first run with local port access passed before adding the shared-cache case.
- `python3 tmp/update-audit/streams.py tmp/update-audit/after 1 warm` found byte-identical redirected stdout for write, preview, diff preview and JSON preview. Closing stderr preserved success with verbose write and preview, with and without JSON.
- `cargo clippy -p pray-cli --test update_destinations --test git_path_fork --test revision -p pray-core --test git_source_pinned_fetch --test git_source_subdir` passed.

### Test isolation

Two temporary publish repositories used the operator's Git signer. Six distribution tests and one offline install test also inherited that choice. With the signer unavailable, the distribution group took over a minute to fail. Test commits now disable signing locally. Production signing settings are unchanged.

A temporary Git config required signing and used a signer that always exits with failure. `GIT_CONFIG_GLOBAL="$PWD/tmp/update-audit/signing.gitconfig" cargo test -p pray-cli --test revision publish_` changed from two failures to three passes. `GIT_CONFIG_GLOBAL="$PWD/tmp/update-audit/signing.gitconfig" cargo test -p pray-cli --test install_distribution_point --test install_package --no-fail-fast -- --skip publish_serve_install_and_confess_end_to_end_with_web_surface` changed from seven signing failures to twelve passes with cache access. The HTTP case ran in the full suite.

One workspace run returned status 0 instead of 1 for `trust show` with a closed stdout pipe. `cargo test -p pray-cli --test cli_exit_codes` passed all eleven. `ruby tmp/update-audit/pipe.rb` repeated the original test executable twenty times with its concurrent cases and twenty times with the single case. All passed. Cause unconfirmed. Keep the failing assertion and investigate if reproduced.

The [26 December follow-up](20261226071106_client-trust-policy.md#closed-output) reproduced the status during a workspace run, isolated the tests and kept the assertions.

The first `cargo test --no-fail-fast` still ran the two installation suites compiled before their signing fix. The final `cargo test --no-fail-fast` passed with 795 tests and 12 ignored, counting the last summary of each Cargo test target to exclude child-process reruns.

### Separate compatibility workload

`ruby scripts/pressure-bench.rb --self-test` passed with distinct parse, resolve, render and lock p95 values of 9.5, 100584.04, 20 and 4714.04 us. `PRAY_BENCH_PACKAGES=1 target/release/examples/compat_bench` measured 2.38, 161.58, 1.50 and 5.25 us against 54.92 ms wall and 54.71 ms CPU.

`PRAY_PRESSURE_IMPLS=rust PRAY_PRESSURE_SAMPLES=3 make pressure-bench` established the control. `PRAY_PRESSURE_IMPLS=rust PRAY_PRESSURE_SAMPLES=3 make -s pressure-bench PRESSURE_ARGS="--gate --json"` exited 2. Applying the same gate to the control via `ruby tmp/update-audit/check.rb` found six misses before and five after. The rendered digests matched at all three loads. The compatibility fixture exercises local packages without Git. Its existing ceilings were unchanged.

- One package. Median wall and CPU both went from 5.59 to 5.32 ms against 3 ms. Resolution p95 went from 124.67 to 113.75 us against 114 us.
- Ten packages. Median wall went from 38.78 to 36.73 ms and CPU from 38.67 to 36.68 ms against 13 ms. Resolution p95 went from 956.54 to 828.17 us against 807 us.
- Both memory gates passed. The 100-package load has no committed ceiling.

### Compatibility samples

The three values per cell follow run order. Times are milliseconds for wall and CPU, microseconds for stage p95. RSS is in bytes.

    run     n wall cpu rss parse resolve render lock
    before   1 8.63/5.59/4.95 8.62/5.59/4.93 4128768/4145152/4177920 8.79/4.25/4.0 153.21/124.67/87.62 2.71/3.12/1.96 8.79/5.33/5.29
    before  10 43.26/38.7/38.78 42.97/38.67/38.65 4538368/4603904/4554752 22.17/16.29/17.96 1055.71/924.12/956.54 13.71/15.38/11.5 37.92/33.21/38.29
    before 100 379.54/389.06/352.56 377.87/386.99/351.94 7143424/7454720/6979584 123.25/114.71/125.33 6865.04/7707.12/6294.58 130.62/131.38/127.21 339.04/320.67/330.04
    after    1 6.41/4.95/5.32 6.36/4.94/5.32 4210688/4194304/4308992 7.17/4.75/3.88 128.58/96.67/113.75 4.46/2.0/1.58 6.71/5.33/5.75
    after   10 42.15/36.73/36.36 42.11/36.68/36.31 4685824/4636672/4653056 21.67/17.0/15.25 891.38/828.17/778.5 18.83/11.83/11.54 35.17/37.58/38.46
    after  100 351.14/345.99/349.17 350.66/345.6/348.43 7258112/7176192/7192576 124.67/118.5/130.08 6451.58/6034.67/6217.79 129.46/133.33/128.21 329.5/316.88/320.42

### Ruby and TypeScript follow-up

Both 1.31.0 CLIs also fetched twice. Their first output followed discovery. A stale plan in Ruby and a late lockfile failure in TypeScript both printed a constraint change that never took effect. Defer update results until commit. Keep progress independent of stdout. A preview still reports a plan without applying it. Restore Node verbosity and quiet settings after embedded invocations.

Both clients now select once per command, even when another command changes the shared tip. Recheck explicit pins independently. Reuse an extracted catalog only when the requested subdirectory and revision match. An unreachable origin previously caused 20 fetch attempts for ten packages in both clients. It now takes two attempts including filter fallback. A catalog plus a Git fork took four fetches before and two after. A cold cache took one clone and two fetches before and just the clone after. Offline install issued no fetch. Checked progress, failure, empty results and summaries at 40 columns on both clients.

The Ruby `outdated --remote` probe reported all packages current without fetching. Separate fixtures published 1.4.4 and 2.0.0 against a 1.4.3 lock and a `~> 1.4` constraint. The command now distinguishes a permitted update from a blocked version and preserves the lock. Plain `outdated` still uses the local catalog.

Medians of three local runs using the same pseudo-terminal and Git trace method as above. Times in milliseconds include startup. Ruby tests overlapped part of the second measurement. Use event order and transfer counts as the regression criteria.

    client     packages case            first before/after   wall before/after
    Ruby              1 unchanged       433.2/257.9          575.9/406.1
    Ruby             10 rewrite         402.7/268.4          547.3/472.8
    Ruby             10 preview         406.1/254.5          572.2/418.7
    TypeScript        1 unchanged       303.5/169.5          447.4/319.3
    TypeScript       10 rewrite         321.5/175.7          560.1/439.2
    TypeScript       10 preview         312.3/151.9          457.1/302.1

`bash tmp/update-audit/ports` ran the temporary driver for each client with `1 warm verbose cold` and `10 change failure fork busy preview plain offline`, plus `10 majorchange` in Node. Every ordinary warm update and preview fetched and extracted once. `python3 tmp/update-audit/contended.py npmjs/pray-cli/bin/pray.js 10 busy` held the cache lock for one second. Replacing the Node spin loop with a timed wait changed median command CPU from 1162.1 to 327.8 ms and wall time from 1183.0 to 1186.2 ms. The CLI printed one wait notice.

The independent compatibility benchmark uses local path packages. `PRAY_PRESSURE_IMPLS=ruby,npm PRAY_PRESSURE_SAMPLES=3 make -s pressure-bench PRESSURE_ARGS="--gate --json"` exceeded six time ceilings on an isolated archive of `16a2dd9` and seven on the changed tree. Node wall time for one package was 17.18 ms against 17 ms. Repeating with `PRAY_PRESSURE_IMPLS=ruby,npm PRAY_PRESSURE_LOADS=1,10 PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` gave 16.96 ms before and 16.44 ms after. Both trees still failed wall and CPU for Ruby at 1 and 10 and Node at 10. Ruby wall time at 10 was 120.03 ms before and 127.68 ms after. The cause of the timing difference is unconfirmed. Ceilings remain unchanged.

### Follow-up checks

- In `rubygems/pray-cli`, `bundle exec rspec spec/pray/update_latest_spec.rb` initially failed four examples. The nested catalog regression still observed two extractions after eliminating the second fetch. Both new remote checks failed before the final correction. `bundle exec rspec --format progress` with Ruby 4.0.7 and local test sockets passed 580 examples. `bundle exec rubocop --cache false --format simple` and `bundle exec rbs -I sig validate` passed.
- In `npmjs/pray-cli`, `../node_modules/.bin/tsc -p tsconfig.test.json && node --test dist-test/update-progress.test.js dist-test/update-destinations.test.js` initially failed five tests. The nested catalog check reproduced a second extraction here too. `npm run lint && npm test` passed 109 tests.
- In `npmjs/pray-core`, `npm run lint` passed. `npm test` built the suite and passed 319 tests with three localhost bind failures under sandbox restrictions. `node --test 'dist-test/**/*.test.js'` with Node 22.14.0 and local test sockets passed all 322. Both npm linters reported informational suggestions.
- At the workspace root, `make loc-check` reported 238 warnings and zero failures. `git diff --check` passed.

## Next

Recheck write and preview against the released binary on a remote consumer. Track the existing local compatibility budget overruns separately.

## Source

- [Command regressions](../../crates/pray-cli/tests/support/update_progress.rs)
- [Shared cache regression](../../crates/pray-core/tests/git_source_pinned_fetch.rs)
- [Subdirectory regression](../../crates/pray-core/tests/git_source_subdir.rs)
- [Ruby update regressions](../../rubygems/pray-cli/spec/pray/update_latest_spec.rb)
- [TypeScript update regressions](../../npmjs/pray-cli/src/update-progress.test.ts)
- [Compatibility ceilings](../../scripts/pressure-ceilings.json)
