# Fork provenance, merge reporting, and update preview

## Participants

- Andrei Makarov

## Decisions

Keep the Git declaration in packaged prayspecs. Keep it out of catalog metadata and restrict origin fetches to path-owned forks. Describe conflicting text within fixed output limits and report paths changed by line merges after update. Specify update previews in Experimental RFC 0125.

## Effects

### Reproduced behavior

- Medium severity, high confidence. The Rust, Ruby, and TypeScript pack regressions all observed a missing Git declaration in the unpacked prayspec. The packers now preserve the prayspec bytes. Cold-cache consumer installs succeeded with the origin removed, registry rows without Git fields, and consumer locks without a Git upstream table.
- High severity, high confidence. Keeping the original declaration makes the package archive a publication boundary for its URL. The three parser regressions reached Git with a synthetic credential-shaped URL and a transport policy allowing only local files. The parsers now reject credentials, queries, and fragments on network Git URLs before opening the origin cache or including the value in an error.
- Medium severity, high confidence. Conflict diagnostics initially omitted edit text and listed every conflicting path. The shared merge reports now keep ranges, show escaped excerpts, and count omitted entries. Git conflict tests check that dry-run and update preserve the fork, prayspec, lock and rendered output.
- High severity, high confidence. The Ruby package-fork regression wrote the combined export and then attempted to merge it again against the previous lock. The duplicate refresh generated a conflict on independent edits. The update now passes the selected fork into the refresh performed by materialization.
- Medium severity, high confidence. The selected Git update regressions observed merged bytes with no path report. The human-readable output now groups actual line merges. The Git fixture includes a whole-file replacement and the package-fork fixture includes a local-only file. Both paths stay out of the line-merge group.

The CLI assessment covered the successful update, no-op output, conflicting update, and quiet output. Paths identify the affected file next to the package and each excerpt is labeled by side. Bounded escaped excerpts keep the diagnostic readable in a narrow terminal or captured output. The failure exit and unchanged project state let the caller inspect the conflict and retry. The audited path runs in the local CLI between the project files, cache and upstream source.

The Git snapshot is verified against the locked commit and tree hash. Path maintainers can refill cache objects from the origin or recover the exact base from a local repository or bundle. A packaged consumer rebuilds its cache from the catalog artifact. The lock and the local fork are durable inputs. The conflict message sends text to the local caller's diagnostic stream. The comparison used synthetic text and only local fixtures.

### Pressure runs

The direct merge probe ran on macOS arm64 with Rust 1.99.1, Ruby 4.0.7 and Node 22.14.0 at revision `af58004` plus the working changes, from 12:03:49 to 12:06:53 EET on 2026-12-17. Each file has three distinct UTF-8 versions of a long line containing a synthetic terminal escape. Each sample verified the capped diagnostic, warmed up three times and timed 30 merges. Load rose from 20 to 200 files. Child-process elapsed time and `wait4` wall, CPU, and peak RSS are separate. RSS is process-lifetime. The probe makes no network requests and uses in-memory fixtures. It has no energy meter.

The ladder samples below give elapsed, wall and CPU milliseconds, followed by RSS bytes. The two loads had 1,967,140 and 19,671,400 input bytes. At 200 files the diagnostic occupied 7,819 bytes in Rust and Node and 7,864 bytes in Ruby, including Ruby's error prefix.

```text
rust  20  50.03 278.79 59.27 5734400 | 49.48 60.70 58.65 5799936 | 49.13 59.79 58.10 5734400
ruby  20  92.45 267.01 177.28 21905408 | 91.00 206.50 157.26 21626880 | 91.56 203.61 159.62 22118400
node  20  242.53 466.56 357.78 53936128 | 238.48 357.05 319.69 53477376 | 240.46 363.03 323.36 53608448
rust 200  470.76 539.87 537.49 32522240 | 470.98 539.16 536.10 32522240 | 473.96 543.22 540.11 32538624
ruby 200  745.52 946.36 899.27 21823488 | 771.84 974.42 923.50 21970944 | 766.56 964.95 919.94 21413888
node 200  2321.63 2724.47 2696.33 61571072 | 2290.75 2690.97 2665.15 61390848 | 2280.80 2680.26 2654.69 61669376
```

Ten paired comparisons at 200 files alternated variant order across five samples. The first nine measured elapsed time with one change per pair. Comparison 10 measured peak RSS with one conflict per 20 files and whole-file updates on the others. All pairs matched diagnostic bytes. The timing ceiling proposal for each pair is the observed maximum times 1.15. The RSS proposal uses the median times 1.15. These measurements do not change the checked-in compatibility ceilings.

1. Rust, generate excerpts only for entries eligible for display. Elapsed median moved from 490.81 to 477.85 ms.
2. Ruby, generate excerpts only for entries eligible for display. Elapsed median moved from 895.81 to 764.07 ms.
3. Node, generate excerpts only for entries eligible for display. Elapsed median moved from 2,412.79 to 2,343.47 ms.
4. Rust, copy only the prefix. Elapsed median moved from 481.12 to 481.46 ms. Keep the allocation bound.
5. Ruby, join only the prefix. Elapsed median moved from 839.90 to 782.31 ms.
6. Node, assemble only the prefix. Elapsed median moved from 2,343.41 to 2,352.31 ms. Keep the allocation bound.
7. Rust, format only displayed entries. Elapsed median moved from 481.66 to 480.85 ms. Treat the difference as noise.
8. Ruby, format only displayed entries. Elapsed median moved from 764.59 to 767.20 ms. Treat the difference as noise.
9. Node, format only displayed entries. Elapsed median moved from 2,318.63 to 2,324.77 ms. Treat the difference as noise.
10. Rust, stop cloning selected file bytes and clear staged merge results after a conflict. Peak RSS median moved from 57,212,928 to 32,391,168 bytes. The smallest before sample was larger than the largest after sample. Retained after confirming that a clean replacement between conflicting paths does not end conflict collection.

Raw primary samples before and after each change follow.

```text
 1  483.28 495.26 495.11 486.24 490.81  |  483.24 474.82 475.02 477.85 480.43
 2  855.67 893.72 895.81 905.07 900.55  |  766.09 786.88 764.07 754.57 756.56
 3  2404.50 2400.03 2412.79 2455.97 2424.01  |  2354.77 2343.47 2332.44 2378.63 2339.54
 4  479.88 475.18 482.19 481.12 505.52  |  477.39 483.94 481.46 484.77 477.36
 5  839.90 848.19 825.13 828.88 862.56  |  805.40 785.30 782.31 762.89 777.50
 6  2387.31 2391.12 2343.41 2326.87 2341.93  |  2357.34 2356.79 2336.08 2352.31 2346.61
 7  481.59 481.66 478.92 483.86 481.96  |  480.85 485.11 486.51 480.80 477.42
 8  763.38 821.47 769.87 764.59 757.41  |  777.16 767.20 752.01 754.16 784.16
 9  2320.33 2324.36 2315.38 2301.81 2318.63  |  2297.93 2339.67 2324.05 2324.77 2351.70
10  44679168 44613632 57212928 57262080 57245696  |  32407552 32391168 32489472 32391168 32374784
```

The final Rust source was rebuilt into the same probe and sampled five more times at 200 files. Peak RSS was 32,309,248, 32,292,864, 32,358,400, 32,309,248 and 32,309,248 bytes, below the scratch ceiling of 37,249,844 bytes. The diagnostic matched the comparison byte for byte.

### Validation

- `cargo test --locked --workspace -- --test-threads=1` passed 674 tests with 11 ignored. The test run allowed loopback sockets. `cargo test --locked -p pray-cli --test git_path_fork --test package_upstream` later passed all 32 focused tests, including the added quiet update case. `cargo test --locked -p pray-core --test rfc_ids` passed all five checks.
- With Ruby 4.0.7 and the same locked bundle, `bundle exec rspec` passed 419 examples, `bundle exec rubocop --cache false` inspected 232 files without offenses, and `bundle exec rbs -I sig validate` exited successfully.
- `npm --prefix npmjs/pray-core test` passed 281 tests and `npm --prefix npmjs/pray-cli test` passed 85. Both packages' `npm run lint` checks passed.
- `cargo clippy --workspace --all-targets -- -D warnings`, `cargo fmt --all --check`, `make loc-check` and `git diff --check` passed. The line-count check reported 153 warnings and zero failures.
- `ruby scripts/pressure-bench.rb --self-test` verified distinct stage values. `PRAY_BENCH_PACKAGES=10 PRAY_BENCH_ITERATIONS=15 PRAY_BENCH_WARMUP=5 target/release/examples/compat_bench` reported parse, resolve, render, and lock p95 at 18.38, 886.21, 12.54, and 34.50 microseconds and aggregate CPU and wall at 14.12 and 14.56 ms.
- The two compatibility runs used `LC_ALL=C TZ=UTC PRAY_BENCH_ITERATIONS=15 PRAY_BENCH_WARMUP=5 PRAY_PRESSURE_SAMPLES=3 PRAY_PRESSURE_LOADS=1,10,100 make --silent pressure-bench` with `PRESSURE_ARGS=--json` before and `PRESSURE_ARGS='--json --gate'` after. The output hashes matched at all three loads across the ports and revisions. The current gate reports 12 ceiling failures. Applying the same ceilings to the baseline samples finds 17 failures, including all 12 current failures.
- `make size-check` measured a 9,263,280-byte Rust binary against its 9,500,000-byte limit. It stopped at the 134,144-byte Ruby gem against the 131,072-byte limit. `gem build pray-cli.gemspec --output pray-cli.gem` in an isolated baseline copy produced a 133,120-byte gem.
- Independent `npm pack --dry-run --json --ignore-scripts` runs after building `pray-core` measured 153,974 packed bytes, 653,518 unpacked bytes, and 369 entries at the baseline. The working tree produced 155,100 packed bytes, 657,289 unpacked bytes, and 369 entries. All three limits, 150,000 packed bytes, 650,000 unpacked bytes, and 360 entries, were already exceeded on the baseline.

### RFC 0125 vector review

The empty and actions cases in [update-preview](../../fixtures/update-preview/) cover nulls, all actions, UTF-8 order including a supplementary character, required escapes and raw JSON without a final newline. The Rust, Ruby and npm encoders matched the independently generated bytes and SHA-256 prefixes before CLI work.

### RFC 0125 implementation and regression audit

The three update commands now resolve the selected Git and package forks, merge in memory, and use the same staged bytes for the plan, rendering and apply. The plan binds the input lock, original and proposed manifest and spec bytes, selections and per-path digests. Source caches can fill during preview. Cache loss requires the matching catalog artifact or the verified Git base from the origin or a recovery source. The local lock and fork alone cannot recreate missing upstream bytes.

- High severity, reproduced. With an unchanged Git upstream, Rust accepted a reviewed ID after an edit. All three ports also missed a change to an extra file declared by the fork. The plan now covers retained files, local-only files and retained deletions. The regression exercises stale IDs with the same upstream pin.
- High severity, reproduced. A concurrent lock edit during apply disappeared on all three ports. An edit to the manifest or a retained input left the edit intact but still committed the batch. The journal now compares the original manifest and lock bytes at replacement. Update checks the local inputs before writing and verifies the planned result in the transaction before success. A non-cooperating writer can still race the final check.
- To reproduce, install the Git path fixture, commit 75 new mapped files named f000 through f074, preview and start an update with the matching ID. As soon as f000 appears, append a line to the lock, manifest or retained SKILL.md in separate runs. The nine runs initially exited 0. After the fixes each returned a failure, preserved the external edit and removed f000. The Ruby destination tests inject the edits synchronously after rendering and check the rollback.
- Medium severity, reproduced. A populated fork without a lock lost the proposed upstream constraint under `--latest`. Each port now preserves the local files and applies the reviewed constraint. The Ruby CLI also accepts dry-runs for projects without a Git upstream.
- Medium severity, reproduced. The omission notice took a nearly full diff over 65,536 bytes. The formatter now drops complete diffs until the count fits. Sparse edits around a large unchanged line remain visible. Ruby and npm also used to omit a one-line edit between two sections of 70,000 unchanged lines. They now trim common context before limiting the line arrays.

The CLI assessment covered the help, summary, diff and final ID, including empty and quiet runs, conflicts, mismatch recovery, escaped controls, binary content and missing final LF. A quiet success leaves a single copyable ID. Long lines can wrap on narrow terminals. The commands have no interactive loading state. The diff is opt-in and may expose local text in captured output. The checks used synthetic data on local origins. No user or device identifiers, server endpoints or telemetry were added.

In the same checkout, all three ports produced matching IDs on initial import, unchanged input and a line merge. A 25-file case displayed 20 entries including a binary note and reported five omissions. Changing only an omitted file invalidated the reviewed ID. Dry-run verification, conflict and mismatch checks preserved the manifest, prayspec, fork, rendered output and lock. No conflict emitted an ID. The temporary drivers were `python3 parity.py`, `python3 boundaries.py`, `python3 race.py`, `python3 racemanifest.py` and `python3 racekept.py`.

### RFC 0125 preview pressure

The direct probe ran on 2026-12-17 between 13:15 and 15:09 EET. It used the first working implementation as its baseline on macOS arm64 at `0930cd2` plus local changes. It exercised the Ruby and Node action builder, canonical ID and bounded diff with 100 and 1,000 paths. It used the third package from the actions vector, names p00000 onward and 2,048-byte LF-terminated lines of x or y. Local equals base and result equals upstream. Two distinct trees held 409,600 or 4,096,000 bytes. The reference result and two warm-ups preceded six timed iterations per process. Each sample checked the ID and the complete diff against the reference. The probe used no network. CPU is a proxy for work, with no energy measurement. This excludes resolution, project I/O and transaction verification.

The primary series was elapsed milliseconds at 1,000 files. Each trial used three fresh processes and an experimental ceiling of 1.10 times the last retained maximum. Keep a change only when the median did not increase and all results matched. The first ten trials used temporary copies. The next two isolated the cost of the new diff handling after the regressions. Temporary commands were `python3 meter.py`, `python3 cook.py`, `python3 verify.py`, `python3 recheck.py`, `python3 extra.py` and `python3 source.py`.

1. Node used native SHA-256 for the CLI plan.
2. Ruby omitted digests from display-only actions.
3. Node omitted digests from display-only actions.
4. Ruby reused the local digest for identical base bytes.
5. Node reused the local digest for identical base bytes.
6. Ruby reused the result digest for identical upstream bytes.
7. Node reused the result digest for identical upstream bytes.
8. Ruby used ordered path keys.
9. Node used ordered RFC keys.
10. Ruby deferred path sorting to the encoder. Reverted after the median rose from 221.79 to 223.93 ms.
11. Ruby skipped the edit search when each side has at most one line.
12. Ruby split short text directly while keeping the bounded iterator for long text.

After the display corrections the Ruby maximum reached 250.39 and then 253.02 ms, above the 244.32 ms trial limit. Trials 11 and 12 brought it back under that limit. The final source maximum was 232.76 ms in Ruby and 60.55 ms in Node. At 1,000 files the medians moved from 272.37 to 229.94 ms in Ruby and 1,670.33 to 57.76 ms in Node. These results cover the synthetic workload only. Timing improvements from adjacent trials with overlapping samples are uncertain.

Raw samples follow in run order. Each row gives the port, trial, files, then three values each for elapsed ms, process wall ms, CPU ms and process-lifetime peak RSS bytes. The two intermediate integration runs are labeled check and recheck. The source rows use the retained code.

```text
ruby base    100  32.44 30.65 30.08 | 220.66 142.98 138.31 | 113.47 101.11 99.44 | 23920640 24182784 23740416
node base    100  184.39 177.48 175.76 | 424.58 388.84 385.3 | 388.62 380.51 378.45 | 98385920 97910784 98091008
ruby base   1000  280.26 270.96 272.37 | 525.31 505.8 503.67 | 482.0 464.79 463.8 | 39600128 39862272 38912000
node base   1000  1670.33 1668.43 1703.44 | 2649.37 2649.73 2687.01 | 2765.55 2744.47 2800.15 | 148963328 148471808 149143552
node 1      1000  108.06 98.18 101.58 | 355.08 260.38 276.9 | 328.74 279.66 291.57 | 87736320 87310336 91389952
ruby 2      1000  250.62 244.86 248.25 | 508.76 469.67 473.89 | 442.82 428.71 432.78 | 38174720 38715392 39370752
node 3      1000  73.96 75.06 75.72 | 228.22 228.57 231.17 | 253.65 254.72 256.14 | 87425024 87523328 86949888
ruby 4      1000  241.12 248.06 242.65 | 465.46 475.21 466.74 | 424.47 433.25 424.49 | 38846464 38256640 38109184
node 5      1000  66.71 65.42 65.85 | 215.19 213.32 212.62 | 230.4 230.87 229.15 | 84869120 84574208 84312064
ruby 6      1000  225.76 224.3 225.48 | 454.68 442.58 439.04 | 403.59 397.26 397.32 | 37306368 36651008 36683776
node 7      1000  57.39 59.94 58.46 | 199.16 199.04 200.14 | 211.63 215.16 213.88 | 84426752 84508672 83984384
ruby 8      1000  221.79 222.11 215.0 | 427.22 430.75 419.28 | 387.86 390.66 380.17 | 36896768 37011456 36388864
node 9      1000  56.33 56.5 56.28 | 196.73 199.6 197.21 | 206.98 212.67 208.5 | 85016576 84934656 83673088
ruby 10     1000  214.78 223.93 227.26 | 418.88 427.08 443.92 | 379.52 386.96 400.75 | 36175872 36765696 37076992
ruby check   100  27.33 26.6 27.51 | 175.52 133.48 151.23 | 103.82 94.31 102.34 | 26050560 25165824 25952256
node check   100  8.59 8.26 8.06 | 226.34 116.69 112.86 | 129.84 93.85 91.16 | 63619072 63422464 63471616
ruby check  1000  245.21 249.9 250.39 | 461.41 478.29 477.5 | 422.52 437.2 437.45 | 41910272 42647552 42713088
node check  1000  50.4 56.31 53.93 | 189.22 204.05 198.97 | 209.44 221.97 220.34 | 82706432 83607552 83542016
ruby recheck  100  28.15 28.79 27.88 | 163.47 144.88 154.41 | 105.46 101.69 105.22 | 26263552 28360704 27557888
node recheck  100  8.83 8.61 8.41 | 196.98 125.74 128.49 | 115.83 100.08 99.07 | 63455232 63815680 63897600
ruby recheck 1000  253.02 251.33 251.97 | 504.15 480.04 487.01 | 450.58 437.63 442.26 | 40943616 39321600 39829504
node recheck 1000  59.44 55.08 56.25 | 219.49 211.03 214.3 | 238.25 226.45 238.28 | 83378176 82624512 84180992
ruby 11     1000  242.4 243.2 231.83 | 500.55 487.77 459.44 | 438.39 434.38 411.0 | 42352640 37765120 40992768
ruby 12     1000  225.48 229.96 231.4 | 436.71 465.42 447.22 | 392.83 411.55 400.18 | 35848192 36487168 36896768
ruby source  100  25.5 25.74 25.7 | 155.28 146.32 144.15 | 102.55 98.13 99.51 | 23019520 23691264 23068672
node source  100  9.56 9.52 9.11 | 254.02 141.19 129.7 | 141.63 108.94 102.67 | 63979520 63684608 64143360
ruby source 1000  229.94 229.29 232.76 | 465.02 461.94 471.91 | 413.61 410.49 413.22 | 36765696 36749312 36995072
node source 1000  56.56 57.76 60.55 | 208.71 223.49 233.81 | 227.26 236.35 237.98 | 83329024 83099648 83410944
```

### RFC 0125 validation

- `cargo test --locked -p pray-core --test update_preview`, `bundle exec rspec spec/pray/update_preview_spec.rb` in the gem and `../node_modules/.bin/tsc -p tsconfig.test.json && node --test dist-test/update-preview.test.js` in npm core matched both independent vectors. The final focused npm run passed five tests including the display cases.
- `GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false cargo test --locked --workspace -- --test-threads=1` passed 683 tests with 11 ignored, including 27 Git path tests and nine package upstream tests. The command disabled commit signing for synthetic Git histories in this process only. The test suites ran with local socket access.
- In `rubygems/pray-cli`, `bundle exec rspec spec/pray/update_destinations_spec.rb spec/pray/update_diff_spec.rb spec/pray/update_preview_spec.rb` passed 14 examples. `bundle exec rspec` passed 429 examples, `bundle exec rubocop --cache false` inspected 238 files without offenses and `bundle exec rbs -I sig validate` exited 0.
- `npm --prefix npmjs/pray-core test` passed 286 tests. `npm --prefix npmjs/pray-cli test` passed 87. `npm --prefix npmjs/pray-core run lint` and `npm --prefix npmjs/pray-cli run lint` passed, including import cycle checks.
- `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings` and `git diff --check` passed. `make loc-check` reported 152 warnings and zero failures.
- `make size-check` passed. The Rust binary used 9,364,240 of 9,500,000 bytes. The gem used 137,728 of 147,456 bytes. npm core used 159,658 of 163,840 packed bytes, 675,020 of 700,000 unpacked bytes and 377 of 400 entries.
- `ruby scripts/pressure-bench.rb --self-test` passed the distinct stage check. `PRAY_BENCH_PACKAGES=10 PRAY_BENCH_ITERATIONS=15 PRAY_BENCH_WARMUP=5 target/release/examples/compat_bench` reported parse, resolve, render and lock p95 of 21.21, 787.79, 31.58 and 36.33 microseconds, wall 13.88 ms, CPU 13.64 ms and peak RSS 8,486,912 bytes.
- Both compatibility runs used `LC_ALL=C TZ=UTC PRAY_BENCH_ITERATIONS=15 PRAY_BENCH_WARMUP=5 PRAY_PRESSURE_SAMPLES=3 PRAY_PRESSURE_LOADS=1,10,100 make --silent pressure-bench` with `PRESSURE_ARGS=--json` before and `PRESSURE_ARGS='--json --gate'` after. The output digests matched across all ports, revisions and samples at each load. The gate failed. Applying `PressureBench.gate_multi` to the baseline found 11 breaches including all nine that remained. No ceiling changed.

The following rows give the implementation, package count, metric, limit, baseline median and final median for every series over its limit in either run.

```text
rust 1 peak_rss_bytes limit 4371252 7929856 7929856
rust 1 resolve_p95_us limit 114 137.79 91.88
rust 10 wall_ms limit 13 14.88 13.46
rust 10 cpu_ms limit 13 14.85 13.44
rust 10 peak_rss_bytes limit 5143757 8372224 8372224
rust 10 resolve_p95_us limit 807 811.92 722.08
ruby 10 wall_ms limit 84 97.58 89.73
ruby 10 cpu_ms limit 84 97.22 89.14
ruby 10 peak_rss_bytes limit 38097716 38699008 38338560
npm 10 wall_ms limit 42 50.0 47.89
npm 10 cpu_ms limit 71 74.74 71.62
```

## Next

Keep RFC 0125 Experimental. Decide whether to expose a full JSON plan before promotion. Interactive conflict resolution and conflict marker files remain separate work. Investigate the existing compatibility ceiling failures independently of the preview probe.

## Source

- [CLI surface](../../rfcs/0040-cli-surface.md)
- [Package upstream](../../rfcs/0114-package-upstream.md)
- [Git upstreams for path forks](../../rfcs/0123-git-path-fork-upstream.md)
- [Update preview](../../rfcs/0125-update-preview.md)
