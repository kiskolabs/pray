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

## Next

Review the test vectors for canonical plan identity before implementing the preview flags.

## Source

- [CLI surface](../../rfcs/0040-cli-surface.md)
- [Package upstream](../../rfcs/0114-package-upstream.md)
- [Git upstreams for path forks](../../rfcs/0123-git-path-fork-upstream.md)
- [Update preview](../../rfcs/0125-update-preview.md)
