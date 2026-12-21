# Package integrity and release controls for 1.31.0

## Participants

Andrei Makarov

## Decisions

Keep the release on hold. Retain all size and lifetime RSS limits. Use five independent processes per load and client, five warmups and 50 measured iterations per operation. The short historical workload and isolated timings are diagnostic only. No commit, tag or publication.

This updates A1-A3, A5-A10, B4, B5, B9 and E6 of the [working queue](../reviews/20261221081037_backlog-review-before-1-31-0.md#next). The [earlier measurements](20261221084622_release-limits-and-sync-follow-up.md) describe the incoming local working tree, based on `4cd45dc`. Same Darwin arm64 host and toolchains. Commands under `tmp/round2` below identify local experiments. The enduring checks are in the test suites, size script, pressure harness and resolution profiler.

## Effects

### Resolving packages

The explicit path fixture and registry reuse have different costs. Each path resolution still reads and parses its package specifications. In Rust, a cache hit and a vendored hit each did an extra directory search before validation. They now reuse the discovery within that check. The resolver still checks the selected package independently. There is no cross-resolution memoization.

- `ruby tmp/round2/trials.rb` compared 12 combinations including repeated control, filename, suffix and regular file checks, borrowing, capacity, leaf and buffer changes. Seven samples per case, 2,000 lookups for the small tree and 100 for the large one. The 1,026-entry scan medians were 712 µs initially, 410 µs with borrowed extension checks and 474 µs for the repeated original. Small scans took 18.5, 15.1 and 14.7 µs. The controls moved too much to attribute a general speedup. Keep native extension semantics, build a full path only for candidates, check file type, borrow path components and bound the read even after the initial length check.
- `ruby tmp/round2/count.rb` counted Rust filesystem API calls in copies of the final functions, excluding setup. For one 190-byte specification and one two-byte nested export, adding 1,024 unrelated files increased filename checks from 2 to 1,026. Both used one directory read, one file type lookup, two opens, two handle metadata calls, one parent check and four reads including EOF. Reading the specification and all 1,024 empty top-level files instead required 1,025 opens and 1,026 reads. These are library calls, not kernel syscall counts.

### Rust regressions

- `cargo test --locked -p pray-core --lib local_artifact_reads` initially failed twice for linked and oversized artifacts. Local catalog reads now enforce the archive limit and refuse redirected paths before and after Git materialization.
- `cargo test --locked -p pray-cli --bin pray 'materialize::tests::'` exposed changed or redirected inputs, lost output and incorrect destination types. The broader `cargo test --locked -p pray-cli --bin pray 'materialize::'` also exposed a race during preparation. Package and vendor commands verify the exact specification and file bytes they use. An invalid replacement leaves the earlier output in place. The archive writer streams tar data through compression with per-file, count and total limits.
- `cargo test --locked -p pray-core --lib rejected_archive_preserves` first showed that a rejected package replaced an old file. Local, SSH and HTTP registry paths now use the same staged validation before replacement. New archive creation uses a hard link to avoid overwriting a concurrent creation. Existing directories move aside until replacement succeeds. If restoration fails, the error identifies the saved copy.
- `cargo test --locked -p pray-cli --bin pray stored_artifact_with_corrupt` and `cargo test --locked -p pray-cli --bin pray stored_artifact_cannot` reproduced invalid reuse of a broken compressed tail and a linked artifact. Publication and unpacking now share the bounded archive reader. The focused run passed 17 tests after the fixes. The replacement race test moved to core.
- `cargo test --locked -p pray-core --lib package_archive::` first reproduced acceptance of excess decompressed padding and a corrupt frame. `cargo test --locked -p pray-core --lib missing_tar_end` separately exposed acceptance of EOF instead of a zero block. All eight archive tests passed after correction.
- `python3 tmp/round2/parity.py` fed the same ten compressed specimens to the Rust unpacker, Ruby library and built Node core. All 30 final outcomes agreed. A regular file and exactly 67,108,864 expanded bytes passed. Duplicate, escape, hard link, symlink, malformed GNU sparse header, missing tar terminator, corrupt trailing frame and one extra expanded byte failed. Node stopped with a generic decompressor error on excess output. A malformed sparse header alone does not establish coverage of all sparse encodings.
- `cargo test --locked -p pray-cli --test session_migration session_ -- --skip login_upgrades` and `cargo test --locked -p pray-cli --test session_migration unreadable_session` exposed loss of a session at an aliased location, following a redirected legacy directory and overwriting unreadable state. All three new cases passed after correction. The reader uses the existing bounded no-follow text read. Publishing reads identity and fingerprint from one session snapshot.

The replacement checks observe type, size and modification time. They cannot detect all nested changes, edits preserving both size and timestamp, or a rename after the last check. This is not a crash-atomic directory swap. Native Windows behavior and filesystems without hard links remain unverified.

### Source length checks

`ruby tmp/round2/loc-test.rb` exposed missed TypeScript core files and a final line without a newline. All five boundary checks passed after the change, including the warning at 150 lines, the production ceiling, test exclusion and a grandfathered file that grew by one line. `make loc-check` then caught 349 lines in the statement parser and 323 in registry resolution. Delimiter scanning now resides alongside splitting and cache operations alongside installation and cache paths. No extra published modules. Removed 12 obsolete exceptions and tightened the remaining maxima to observed lengths. The final check reported 231 warnings and zero failures.

### Verification before the final line ending change

- `cargo test --workspace --locked --no-fail-fast` first exposed two test directory name collisions under concurrency. Added a process-local sequence to the clock and process ID for parallel fixtures and staging. The next complete run passed 771 tests with 12 normally ignored. Two subsequent publisher regressions failed in `cargo test --locked -p pray-cli --test session_migration`. An imported project session could displace an existing user login. Signing back in to a previously used server could leave another server last. After the ordering fix all five migration tests passed and `cargo test --locked -p pray-cli --no-fail-fast` passed 275 tests. These totals overlap.
- `npm --prefix npmjs/pray-core test` passed 308 tests and `npm --prefix npmjs/pray-cli test` passed 101. `npm --prefix npmjs/pray-core run lint` and `npm --prefix npmjs/pray-cli run lint` passed after formatting the moved helper. Both import cycle checks passed. `npm --prefix npmjs/pray-core run test:workers-parse` and `npm --prefix npmjs/pray-cli run test:workers-parse` passed. In `npmjs/pray-core`, `../node_modules/.bin/tsc --noEmit --ignoreConfig --strict --module nodenext --target ES2022 --types node $(find dist -name '*.d.ts')` passed.
- The first clean npm copy lacked the repository examples. Repeated with examples, fixtures and testdata. In that copy `npm ci --ignore-scripts --no-audit --no-fund --offline`, `npm -w pray-core run test:deno`, `npm -w pray-cli run test:deno`, `npm -w pray-core run test:bun` and `npm -w pray-cli run test:bun` passed serially. Deno reported ten tests and 41 steps. `cmp npmjs/deno.lock tmp/round2/clean/npmjs/deno.lock` passed. `ruby usr/scripts/lock-matrix.rb registry-distribution tarball-package git-distribution inputs provisioned compose-fragment` passed 18 checks before the final publisher ordering change.
- `make size-check` passed all five limits after that change. Rust 9,124,768 / 9,500,000 bytes, gem 146,944 / 147,456, npm packed 154,284 / 163,840, unpacked 469,855 / 700,000 and entries 400 / 400. `bash tmp/round2/packs.sh` checked 378 earlier npm distribution paths, five package imports and matching analysis counts from the release binary and unpacked gem and npm clients.
- `ruby tmp/round2/measure.rb before-cli ../../target/release/pray` ran five alternating pairs of `/usr/bin/time -l` measurements of `pray package` per fixture. A two-byte export plus 1 KiB or 24 MiB of repeated bytes produced identical 437-byte and 2,786-byte archives before and after. Process peak RSS medians were 8,912,896 to 8,880,128 and 65,257,472 to 65,765,376 bytes. An intermediate build measured 63,750,144 bytes for the larger case. The final run did not confirm a memory saving. These are package command observations, separate from compatibility limits.
- `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings`, `make loc-check` and `git diff --check` passed. The added Windows filters first needed a YAML correction for trailing colons. `ruby -ryaml -e 'YAML.parse_file(".github/workflows/ci.yml")'` then passed. On Darwin, `cargo test --locked -p pray-core --lib -- transaction::destination_tests cli_upgrade::tests::replace package_output::tests package_archive::tests registry_cache::tests` passed 19 tests. `cargo test --locked -p pray-cli --bin pray -- commands_materialize::tests materialize::tests` passed 17. Previous filters selected five and seven respectively. Windows also selects the migration suite. Native counts will differ.
- `cargo test --locked -p pray-cli --no-default-features --bin pray` passed 32 tests. `cargo test --workspace --locked -- --ignored` failed the update timing check during concurrent builds, with a two-pass to one-pass ratio of 3.19 against 1.4–2.8. `cargo test --locked -p pray-bench -- --ignored --test-threads=1 --nocapture` passed all ten separately with a ratio of 2.50. `cargo test --locked -p pray-core --test git_source_fetch_bytes -- --ignored --test-threads=1` passed. `cargo test --locked --release -p pray-core --lib shared_dependency_four_parents_match_exhaustive_assignments -- --ignored --nocapture` found all 152,128 feasible cases with at most 112 lookups.

### Managed text

B9 was a verification defect under [RFC 0106](../../rfcs/0106-host-language-lock-adapter.md). Rust and Ruby trimmed blank lines before normalizing the final carriage returns. Node additionally counted the CR in a CRLF pair twice when reconstructing a multi-line body. The fixes preserve internal blank lines and trailing spaces. They do not change lockfile fields or the bytes that rendering writes.

- Before and after, `cargo test --locked -p pray-core --test locked_dest` went from one failure to four passes. In the gem, `bundle exec rspec spec/pray/conformance_fixtures_spec.rb` went from one failure to 13 passes. In the npm core, `../node_modules/.bin/tsc -p tsconfig.test.json && node --test dist-test/conformance-fixtures.test.js` went from one failure to 13 passes. In the gem, `bundle exec polyrun --suite properties property run --seed 1 --shrink` exposed one violation before the fix and passed all 550 cases after removing the exception for lone carriage returns.
- In npm core, `../node_modules/.bin/tsc -p tsconfig.test.json && node --test dist-test/hashing.test.js` checked 16,384 internal blank lines followed by a word, a space and another 16,384 newlines. One observed run took 121 ms before replacing the trailing newline expression with a backwards scan and 0.34 ms after. This is a focused observation, not a threshold.
- `ruby tmp/round2/span-matrix.rb` installed the same two-line fragment in each CLI and ran `verify --strict` on six variants. All accepted LF, CRLF and extra carriage returns at the end of the body. A changed word and an added trailing space each returned exit 6 with `custom_implementation`. A bare CR between the words moved the closing marker from physical line four to three. Each reported `position_drift` with exit 6, preserving the strict position check.

### Final regression checks

- `cargo test --workspace --locked --no-fail-fast` passed 772 tests with 12 normally ignored. The two ignored core checks above ran before the managed text change. `bundle exec rspec` in the gem passed 533 examples. `npm --prefix npmjs/pray-core test` passed 310 tests and `npm --prefix npmjs/pray-cli test` passed 101. Repeated the two npm lint and workers checks, the isolated frozen Deno and Bun sequence above and `cmp npmjs/deno.lock tmp/round2/span-clean/npmjs/deno.lock`. All passed, including 10 Deno tests and 42 steps. `cargo build --locked -p pray-cli && ruby usr/scripts/lock-matrix.rb registry-distribution tarball-package git-distribution inputs provisioned compose-fragment` passed 18 checks.
- In the gem, `bundle exec rubocop --cache false` passed. `make mutate` first returned incomplete when a mutated path validator made the prayer inputs property raise while parsing valid inputs. Route the two parse operations through the same assertion helper as the other properties. The test now treats an unexpected refusal as a failed assertion. The second `make mutate` killed all five generated operator mutations. None of those five mutated hashing. `make properties` passed 550 generated cases and eight invariants. `bundle exec rubocop --cache false spec/property_checks.rb` passed. The working tree includes a concurrent fixture path change in this property and its local fixture copy.
- Final `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings`, `git diff --check` and `make loc-check` passed. The line check reported 231 warnings and zero failures.
- Final `make size-check` passed. Rust 9,124,768 / 9,500,000 bytes, gem 147,456 / 147,456, npm packed 154,250 / 163,840, unpacked 469,756 / 700,000 and entries 400 / 400. Neither the gem nor the npm file count has room for growth. `bash tmp/round2/ship.sh` repeated the packed consumer checks and the three analysis reports matched. The declaration check above passed again.
- `python3 tmp/round2/unpack-rss.py` used `/usr/bin/time -l` with three fresh processes per case in rotated order. The specimen was one empty file in a valid tar stream followed by compressed zero padding. The Rust probe compiled the unpack function directly, Ruby called its library and Node imported the built core. The first two cases passed, both excess cases failed. These are peak process observations, not the combined memory of a process tree or a compatibility workload.

```text
expanded size      Rust        Ruby         Node   (median bytes)
small           6520832    31293440     53248000
64 MiB          7553024   140247040    205176832
64 MiB + 1      7553024   139919360    204587008
128 MiB         7553024   142376960    204685312
```

### Compatibility measurement design

- `ruby scripts/pressure-bench.rb --self-test` passed. The two full gates after the archive fixes and before the managed text change failed 19 and 17 checks. The host one-minute load average reached 61.75 on 14 logical CPUs. These are failed runs. They cannot isolate the effect of the change. Subsequent gates use the same commands and limits.
- The [original measurements](20261106152100_pressure-optimize-iterations.md) record one sample and 15 measured iterations for the short ladder that produced the version 2 limits. They do not establish that the current default workload of 50 measured iterations once passed those limits. Wall and CPU time cover the entire loop. Shorter runs do not relax any release condition.
- Exported `b60ac53` with `git archive b60ac53 Cargo.toml Cargo.lock crates rubygems npmjs testdata/shared` into a separate directory. `cargo build --locked --offline --release -p pray-bench --example compat_bench` passed there. The npm cache lacked a historical package. In its npm workspace, `npm ci --no-audit --no-fund --ignore-scripts` and `npm run --silent build --prefix pray-core` passed. `ruby tmp/round2/compare-control.rb` alternates the control and candidate, 15 and 50 measured iterations, five warmups each, five processes per cell and rotated client order. All 120 processes must match the input and output byte counts and rendered digest. This compares two complete revisions including their own pinned dependencies.
- Final `cargo test --locked -p pray-bench -- --ignored --test-threads=1 --nocapture` passed again, ratio 2.27. `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` exited 2 twice. Host one-minute load averages at start, between runs and after were 16.35, 14.30 and 13.76. All five samples at every load matched the earlier tree in input bytes, output bytes, output digest, iterations and warmups.
- The same 13 limits failed twice. All clients missed elapsed time at one and ten packages. Rust and Ruby missed CPU time at both loads and Node at ten. Rust missed RSS at both loads. The first run additionally missed one-package Node CPU (30.07 ms against 30) and ten-package Rust resolution p95 (938.71 µs against 807). Those two measurements fell within their limits on confirmation. Release still blocked.

### Measured results

The final full gates missed 15 and 13 limits. The following medians show first run / confirmation / ceiling. Times are milliseconds except for resolution p95 in microseconds. Peak RSS is in bytes. There is no ceiling at 100 packages.

```text
client load wall_ms             cpu_ms               peak_rss_bytes                 resolve_p95_us
rust      1 4.86/4.98/3         4.85/4.97/3          8028160/8077312/4371252        91.42/94.0/114
rust     10 39.45/36.98/13      39.39/36.9/13        8454144/8404992/5143757        938.71/709.46/807
rust    100 403.46/386.94/-     402.72/385.22/-      11239424/11337728/-            8022.42/7616.79/-
ruby      1 20.76/21.16/16      20.68/21.08/16       33521664/33210368/37513626     476.62/481.79/2038
ruby     10 136.44/135.29/84    136.15/135.14/84     34095104/34111488/38097716     2405.38/2379.21/4672
ruby    100 1305.54/1323.76/-   1299.33/1313.55/-    37142528/39796736/-            22936.04/22543.46/-
npm       1 18.91/18.35/17      30.07/28.61/30       70631424/70713344/81791386     379.63/372.54/1320
npm      10 86.34/83.78/42      137.73/134.32/71     80543744/84099072/87801856     1652.25/1605.79/3039
npm     100 637.07/621.83/-     894.86/875.65/-      111542272/111460352/-          12699.25/11192.33/-
```

Alternating control and candidate, ten packages. Each pair is old / current. These measurements are independent of the two release gates.

```text
client iterations wall_ms           cpu_ms            peak_rss_bytes     resolve_p95_us
rust           15 13.27/14.03       13.21/14.02       8323072/8470528    742.88/745.33
rust           50 37.63/37.74       37.57/37.67       8339456/8454144    1056.83/933.79
ruby           15 89.3/52.72        88.86/52.57       37781504/33062912  3112.38/2586.75
ruby           50 229.84/126.92     229.38/126.48     38010880/34226176  2563.96/2321.88
npm            15 47.34/35.51       72.08/51.53       74416128/73973760  1963.83/1689.67
npm            50 104.11/84.89      166.2/135.93      75005952/80183296  1926.46/1650.42
```

Resolution only. Discovery, specification read, specification parse and declared file load are separate median totals in ms per instrumented process. Totals include five warmups and 50 measured resolutions. Calls are per stage.

```text
client load calls discovery    read      parse     files
npm       1    55     1.675   1.445      2.707     2.036
npm      10   550    12.758  11.991     11.381    15.729
npm     100  5500   115.361 106.188      64.53   138.473
ruby      1    55     2.117   1.607      4.519     1.915
ruby     10   550    18.541  16.138     24.715    19.567
ruby    100  5500   184.105 168.121    240.207   218.503
rust      1    55     1.019   0.788      0.141     0.939
rust     10   550     9.888   7.942      1.309     9.555
rust    100  5500   115.643  98.749      13.83   117.394
```

`ruby usr/scripts/compat-resolution-profile.rb tmp/round2/after.json` completed 90 resolution processes and 90 startup controls. `ruby tmp/round2/final-pressure.rb resolution-final` verified both runs against the prior workload. Each of the five instrumented samples per client at ten packages recorded exactly 550 specification reads and 550 parses. There was no second read of the same specification within an individual path resolution in this workload.

Median peak bytes across 15 startup processes per variant were 1,916,928 for a plain process, 5,357,568 for CoreFoundation, 5,799,936 for Security, 5,816,320 for the startup probe, 6,160,384 for the instrumented harness and 6,111,232 for the original harness before fixture creation. The original process already exceeded both Rust limits before touching the fixture. The controls identify a platform contribution. They do not establish that the linked frameworks account for every byte.
The 50-iteration control also missed elapsed and CPU time at both loads on all three clients. At ten packages Ruby and Node used less elapsed and CPU time than that control. Rust times were close. The candidate's ten-package Node peak rose from 75,005,952 to 80,183,296 bytes in the alternating run and stayed within 87,801,856. This is a whole-revision comparison. It cannot attribute a change to any individual patch.

## Next

- A1, A2 and A10 remain release blockers. Repeat the two full gates on an idle intended release runner and alternate with the control there. Compare startup RSS first. If the control also fails, establish which host and full workload the limits must support. Preserve existing budgets and certificate validation during investigation. If the control passes, isolate changes in startup linkage and the ten-package time profile before optimizing.
- A3 and A4. On Rust, prioritize directory discovery and validated reads before parser changes. Count kernel calls on a host with tracing available. On Ruby, compare loaded specification parsing for long, invalid and ordinary inputs against unchanged installation. On Node, profile retained buffers at ten packages and determine whether the RSS increase repeats. Recheck full parity after each change.
- A5-A8 pass locally. Measure the gem and npm entry count on every additional change. Recheck the packed installations and frozen locks on the exact candidate. A9 remains open until the native Windows job and previously failed tag scenarios pass on matching source. No remote CI run for these uncommitted changes. Keep publication separate.
- B4. The observed decompression process peaks merit a streaming or bounded disk-backed extraction trial for Ruby and Node. Measure output and scratch bytes alongside RSS, preserve the valid boundary and test cleanup when decompression fails. Extend beyond the malformed GNU sparse sample to valid sparse encodings, including PAX. Keep transfer costs separate.
- B5 and B6. Test concurrent parent replacement, edits in nested output files, unsupported hard links, failed restoration and interruption between directory renames. Check backup recovery before considering stronger replacement guarantees. B9 is resolved for checksum agreement. Keep strict position findings when physical line counts change.
- E6. Production line checks are restored. Keep shared npm builds serial until each has its own output. The other open and conditional tasks retain their order in the [review](../reviews/20261221081037_backlog-review-before-1-31-0.md#next).

## Source

- [Release issue](20261220212326_prepare-1-31-0-release.md)
- [Earlier release and sync checks](20261221084622_release-limits-and-sync-follow-up.md#next)
- [Pressure ceilings](../../scripts/pressure-ceilings.json), [resolution profiler](../../usr/scripts/compat-resolution-profile.rb) and [size gate](../../scripts/check-package-sizes.rb)
- [Original property investigation](../dependencies/20261220093123_polyrun-3-3-0-upgrade.md)
- [Native test selection](../../.github/workflows/ci.yml)
