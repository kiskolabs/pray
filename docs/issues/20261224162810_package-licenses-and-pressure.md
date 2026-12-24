# Redistribution checks for Pray guidance packages

## Participants

- Andrei Makarov

## Decisions

Treat the archive as the copy a consumer receives. Check each selected package before publishing to any destination. Keep the existing lock format and require explicit exports to place documents beside rendered guidance. Reviewers decide whether the licenses apply and whether the notices are adequate.

The Rust, Ruby and TypeScript CLIs implement [experimental RFC 0129](../../rfcs/0129-package-licenses.md) in the 2.0.0 candidate. Require preflight in the publisher workflow. Older clients and direct uploads can still publish incomplete packages.

## Effects

### Evidence and corrections

The supplied report describes five unofficial catalogs and a manual correction to version 0.1.1. No catalog URLs, original archives, revised archives or launch transcript accompanied the report. The following observations concern the reference checkout at `9f23bc1` and the changes tested here. They cannot establish what those consumers received.

| Finding | Evidence and consequence | Result |
| --- | --- | --- |
| High, reproduced | A repository license and an identifier could coexist with an archive containing no terms. | Package and publish now reject a missing declared license document by default. A later invalid package stops the selection before writes. |
| High, reproduced | The writer omitted discovery fields. Readers could lose those fields when rewriting a catalog. | Publish, HTTP transport and sync carry the version fields. Search uses the same non-yanked version for summary and terms. |
| Medium, reproduced | A new consumer could reuse a shared Git mirror from before a release. | Refresh the unpinned mirror on fresh online resolution. A locked install retains its revision. Offline operation does not fetch. A first online resolution may now pay for a fetch. No network timing was measured. |
| Medium, reproduced | Inspecting a cached installation through normal resolution could require a live server. | The report reads the lock and installed copy directly. An HTTP test stops the server before inspection. The source falls back to the lock's source name or package path. |
| Already supported | A listed document travels in an archive and remains in the unpacked registry cache. Removing it breaks verification. | Preserve those checks and cover loss of a document, altered bytes, wrong receipt and an escaping lock path. Direct archive resolution may unpack a fresh copy. |
| Reproduced in two clients | The field report mentions an unknown `yank` command. The executable used originally is unknown. | Rust accepted it. Added local withdrawal and restoration to Ruby and TypeScript. Both leave version control to the operator. |

The initial failures showed missing preflight checks, absent catalog fields and absent inspection. The stale mirror required two consumers and a later upstream commit to reproduce. Later checks caught stale fixture file counts, a new local managed span in the example lock and missing source output for a path package. The updated tests assert each result. The six requested checks are covered by [package license tests](../../crates/pray-cli/tests/package_license.rs), [network tests](../../crates/pray-cli/tests/install_network.rs) and [Git cache tests](../../crates/pray-cli/tests/install_git_global_cache.rs).

The report's claim about installation needs a distinction. Registry installation keeps listed files locally. A rendered document or exported folder may leave that cache without the terms. The [publisher guide](../package-licenses.md) shows an explicit copy to `.pray/licenses/`. A regression compares its bytes with the original. The examples now carry the repository's MIT terms and regenerated locks. In `team-workflow`, the default render contains only local instructions because both shared packages are grouped.

### Research and review

The [thoughtbot guides](https://github.com/thoughtbot/guides#license) and [Ruby Style Guide](https://rubystyle.guide/) identify CC BY 3.0 for their text. The [Vercel agent skills README](https://github.com/vercel-labs/agent-skills#license) states MIT. That statement alone cannot establish the copyright line for a particular file or prove that a license file was absent at a historical revision. Cloudflare identifies [security-audit-skill](https://github.com/cloudflare/security-audit-skill#license) as MIT and [skills](https://github.com/cloudflare/skills) as Apache-2.0. Validate the specific revision and individual assets before copying.

The [license review checklist](../package-licenses.md#review-the-upstream-terms) links the primary texts. It distinguishes a conditional Apache NOTICE obligation from marking changed files, a CC BY license URI from Pray's default text requirement, and a publisher's independence statement from a universal license clause. No third-party catalog was republished.

The CLI reports declarations and paths. Control characters in displayed labels are replaced. Release checks reject URI authority credentials but cannot identify every secret in a public link. Catalog claims can differ from the installed package. The lock binds declared file bytes and registry artifact identity. Editing an unlisted cached prayspec alone may change displayed claims without changing the tree. Recheck a trusted archive before relying on those claims. If the cache is lost, recover the exact locked release from its distribution or a verified vendor copy. Availability, recovery time and source traffic depend on that source.

### Checks

- `cargo test -p pray-cli --test package_license --test install_git_global_cache --no-fail-fast` exposed the initial release failures. The isolated Git regression then reproduced stale selection. `cargo test -p pray-cli --test package_license` passed all eight final cases.
- `npm test --prefix npmjs/pray-core` passed 322 tests. `npm run lint --prefix npmjs/pray-core` passed with informational diagnostics and no import cycle.
- From `rubygems/pray-cli`, `bundle exec rspec` passed 581 examples. `bundle exec rubocop --cache false $(git diff --name-only --relative -- '*.rb')` found no offenses in eight files. Local socket tests needed loopback access.
- `make rfc-ids` passed five tests. `make loc-check` reported 238 warnings and no failures.
- `pray install --offline`, `pray verify` and `pray package --strict` passed on clean copies of the three example projects. A disposable namespaced copy of the publisher skill passed strict publication and search. Its explicit license export matched the source byte for byte.
- `cargo test --no-fail-fast` passed 811 tests with 12 ignored. Running `cargo test -p pray-bench -- --ignored --nocapture --test-threads=1` separately passed all ten scaling tests, including search and Git sources. The exhaustive four-parent and clone-byte tests remained excluded. `cargo fmt --check`, `cargo clippy --workspace --all-targets -- -D warnings` and `git diff --check` passed.
- In a disposable copy of `team-workflow`, both `pray --env core install --offline` and `pray --env ui install --offline` rendered the selected instructions. Each corresponding `verify` passed. Switching groups produced a warning about overwriting edits outside tracked spans. Review local changes before switching environments.

**Reader check.** Reviewed the guide, CLI help and terminal output for a successful inspection and a refused release. At 44 columns the package identity, source and license path remained on separate lines in the simple example. A longer command wraps at the option group. Errors identify the package and missing requirement. The report can print earlier rows before a later package fails, so check the exit status. These are command outputs with no interactive or loading controls. An empty project printed “No locked packages.” Markdown rendering on small screens remains unverified.

### Pressure results

Local arm64 macOS, rustc 1.99.1, Ruby 4.0.7 and Node 22.14.0. CPU includes user and system time. RSS is process-lifetime peak in bytes. Network, shipping and energy measurements were outside these local fixtures.

**Release validation.** The compatibility suite does not measure license checks. A separate disposable fixture ran the debug Rust CLI with `PRAY_NO_VERSION_CHECK=1` and `pray publish --strict --dry-run --root one --root two` from its project directory. Each path package `rules/rN` had version 1.0.0, an author, MIT metadata, a 32,768-byte fragment, 1,536 bytes of synthetic license text and 112 bytes of notice text. Each process had to exit successfully and print two plan lines per package. The probe checked that the first root had no published index tree. One warmup preceded three measured processes per load. A monotonic clock measured elapsed time and Darwin wait4 supplied CPU and peak RSS.

Compare the first working validator with the final validator. These numbers measure the cost of checking and planning locally. They do not measure signing, uploads, release builds or a speedup over the old unchecked CLI.

| Packages | Wall ms, first → final | CPU ms, first → final | Peak RSS bytes, first → final | Plan SHA-256 prefix |
| --- | --- | --- | --- | --- |
| 1 | 7.98 → 8.13 | 6.1 → 5.98 | 13942784 → 13860864 | `5bd54872aff7` |
| 10 | 19.28 → 12.26 | 17.08 → 9.84 | 14663680 → 14548992 | `88b8bd037929` |
| 100 | 120.33 → 55.13 | 118.01 → 52.49 | 19464192 → 19251200 | `72e2b70f06fb` |

At 100 packages the local screens were 140 ms elapsed, 137 ms CPU and 22,383,821 bytes peak RSS. Each trial rebuilt with `cargo build -qp pray-cli`, reran `cargo test -qp pray-cli --test package_license` and compared the preceding binary with the candidate. Keep a change only if median CPU fell by at least 5%, all three medians stayed below the screens and the plan digest matched. Trial 9 passed that screen but its preceding samples were unusually dispersed. Reverted it after review. Trial 10 compared against the provisional trial 9. The final ladder includes only trials 1 and 4.

| Trial | Change tested | Median CPU ms | Decision |
| --- | --- | --- | --- |
| 1 | validate once across destinations | 123.4 → 88.52 | Kept |
| 2 | use resolved manifest for destinations | 84.88 → 89.15 | Dropped |
| 3 | index allowed names | 84.03 → 84.14 | Dropped |
| 4 | validate text from resolved bytes | 83.98 → 50.9 | Kept |
| 5 | remove deduplication after eliminating rereads | 51.85 → 51.56 | Dropped |
| 6 | select default path owners directly | 50.34 → 50.04 | Dropped |
| 7 | batch dry run output per destination | 50.55 → 51.51 | Dropped |
| 8 | reuse redacted destination label | 50.92 → 50.83 | Dropped |
| 9 | combine sorted document checks | 59.52 → 51.35 | Reverted |
| 10 | batch hex input to package tree digest | 55.96 → 54.16 | Dropped |

**Compatibility.** `ruby scripts/pressure-bench.rb --self-test` passed. `PRAY_PRESSURE_SAMPLES=3 ruby scripts/pressure-bench.rb --gate --json` failed before and after the changes. Each process ran 50 measured iterations after five warmups. Digests agreed across all implementations and runs. The baseline exceeded 12 limits. The final run exceeded 11, all present at baseline. Rust resolve p95 at 10 packages returned below 807 µs. No limit changed. The 100-package load has no configured ceiling. See [earlier calibration](20261216112600_fork-merge-pressure-and-ci-calibration.md) for differences in iteration counts.

| Implementation | Packages | Wall ms, before → after | CPU ms, before → after | Final failures with limits |
| --- | --- | --- | --- | --- |
| rust | 1 | 5.3 → 5.02 | 5.26 → 5.02 | wall_ms > 3, cpu_ms > 3 |
| rust | 10 | 40.49 → 40.98 | 40.45 → 40.68 | wall_ms > 13, cpu_ms > 13 |
| rust | 100 | 415.55 → 415.04 | 414.13 → 406.98 | Unbudgeted |
| ruby | 1 | 21.04 → 22.39 | 21.04 → 22.35 | wall_ms > 16, cpu_ms > 16 |
| ruby | 10 | 131.72 → 127.49 | 131.39 → 126.7 | wall_ms > 84, cpu_ms > 84 |
| ruby | 100 | 1248.82 → 1274.34 | 1244.98 → 1262.18 | Unbudgeted |
| npm | 1 | 19.02 → 18.63 | 29.57 → 29.2 | wall_ms > 17 |
| npm | 10 | 86.95 → 85.53 | 137.48 → 136.88 | wall_ms > 42, cpu_ms > 71 |
| npm | 100 | 648.88 → 652.84 | 918.07 → 907.52 | Unbudgeted |

<details>
<summary>Raw local observations</summary>

Release ladder and trial pairs give elapsed ms / CPU ms / RSS bytes in sample order.

```text
load 1 8.37/6.1/13926400 7.98/6.18/13942784 7.88/5.68/13942784 -> 8.13/5.99/13860864 8.35/5.98/13860864 7.79/5.51/13877248
load 10 19.28/16.79/14680064 19.0/17.08/14630912 19.64/17.2/14663680 -> 12.43/9.92/14548992 12.26/9.84/14598144 11.72/9.67/14548992
load 100 120.33/117.95/19562496 121.73/118.82/19464192 120.09/118.01/19316736 -> 55.13/52.42/19087360 55.1/52.49/19251200 55.33/53.37/19333120
trial 1 126.36/124.0/19513344 125.45/123.4/19480576 122.96/120.58/19415040 -> 89.47/87.22/19382272 91.08/88.52/19415040 92.11/90.13/19595264
trial 2 91.65/89.02/19398656 87.27/84.88/19365888 85.85/83.22/19349504 -> 91.76/89.15/19349504 102.69/87.74/19513344 92.91/90.05/19431424
trial 3 87.55/84.66/19546112 86.04/83.64/19349504 86.77/84.03/19267584 -> 86.38/84.14/19529728 86.75/84.29/19447808 86.51/83.87/19447808
trial 4 86.06/83.98/19349504 86.74/84.18/19300352 86.37/83.77/19595264 -> 53.03/51.07/19202048 53.68/50.9/19234816 53.42/50.77/19251200
trial 5 52.57/50.1/19431424 55.69/52.47/19218432 54.38/51.85/19546112 -> 56.42/51.56/19152896 52.84/50.42/19202048 71.22/59.53/19234816
trial 6 53.39/50.78/19120128 52.0/49.62/19316736 52.77/50.34/19333120 -> 52.89/50.56/19267584 52.32/49.88/19283968 53.1/50.04/19283968
trial 7 55.75/53.15/19333120 53.17/50.55/19152896 52.82/50.3/19251200 -> 54.86/51.95/19365888 54.03/51.51/19349504 52.77/50.22/19382272
trial 8 53.58/51.6/19480576 53.1/50.7/19464192 53.21/50.92/19152896 -> 52.42/49.99/19218432 53.13/50.83/19103744 56.01/52.79/19136512
trial 9 67.42/62.27/19415040 64.21/59.52/19251200 53.8/51.32/19496960 -> 54.66/51.88/19218432 52.83/50.03/19283968 54.27/51.35/19251200
trial 10 58.66/55.96/19464192 58.55/56.48/19251200 53.89/51.21/19480576 -> 57.06/55.15/19202048 62.49/54.16/19398656 54.18/51.82/19169280
```

Compatibility rows give elapsed ms, CPU ms, RSS bytes, then parse, resolve, render and lock p95 in µs. Each triple lists three separate processes.

```text
before rust 1 5.67/5.04/5.3 5.66/5.04/5.26 4259840/4308992/4325376 4.42/4.25/4.29 106.04/91.88/97.88 1.67/1.54/1.62 5.38/5.38/4.42
before ruby 1 21.04/20.25/28.31 21.04/20.21/27.98 33849344/33488896/33325056 39.04/60.38/51.83 618.12/412.38/607.92 15.29/7.12/52.67 18.21/15.5/535.58
before npm 1 18.65/19.02/21.94 28.68/29.57/32.66 71335936/71303168/71417856 113.38/88.42/114.29 366.63/387.79/482.67 23.33/26.21/24.88 33.79/31.71/60.25
before rust 10 38.2/40.49/45.83 38.19/40.45/44.74 4751360/4702208/4702208 15.58/15.17/16.04 670.08/878.83/1215.0 12.75/11.67/12.17 39.5/31.33/38.88
before ruby 10 131.72/126.76/137.68 131.39/126.67/137.02 34586624/33882112/34734080 833.75/612.12/600.83 2598.42/2276.79/2560.75 71.96/83.79/90.38 112.04/134.54/150.79
before npm 10 86.95/85.96/91.76 137.48/136.71/145.86 84918272/84738048/85049344 177.63/184.63/258.13 1685.13/1706.46/1905.13 38.83/65.0/46.92 214.25/181.0/158.0
before rust 100 390.63/449.65/415.55 388.58/448.67/414.13 7684096/7536640/7634944 118.54/126.38/122.0 7758.46/9037.17/7840.38 129.21/136.46/141.38 340.12/338.42/338.62
before ruby 100 1231.85/1296.81/1248.82 1229.45/1283.43/1244.98 37076992/36831232/37453824 2469.5/2854.42/2894.67 21029.38/21925.58/21092.17 731.62/644.71/581.0 1115.12/1253.88/998.88
before npm 100 650.32/634.04/648.88 918.07/896.34/919.2 113262592/110821376/112427008 784.0/873.04/866.96 11341.46/11540.54/11812.33 228.88/367.58/262.92 1024.38/1034.29/931.08
after rust 1 4.92/6.52/5.02 4.92/6.52/5.02 4292608/4292608/4292608 4.79/5.0/4.92 86.83/154.46/86.75 1.67/1.67/1.54 5.67/5.29/5.25
after ruby 1 22.39/23.0/21.24 22.35/22.98/21.2 33079296/33816576/33570816 43.29/51.38/40.25 320.04/401.88/351.25 98.58/13.71/8.75 273.75/18.42/18.17
after npm 1 18.39/18.63/18.76 29.2/29.18/29.54 71368704/71286784/71401472 118.17/120.42/118.13 370.92/361.58/369.08 28.33/23.79/22.04 30.42/34.63/30.46
after rust 10 36.79/40.98/43.16 36.76/40.68/43.1 4784128/4784128/4734976 17.0/15.71/17.96 639.71/790.04/815.21 13.96/13.54/15.38 30.62/31.17/36.75
after ruby 10 125.0/127.49/132.04 124.8/126.7/131.76 35028992/34947072/34963456 556.79/558.0/523.75 2207.83/2272.88/2154.5 84.5/80.67/80.75 126.88/126.83/171.58
after npm 10 84.63/85.53/85.85 135.8/137.81/136.88 84770816/84656128/84738048 228.5/182.38/263.54 1694.13/1562.0/1556.71 43.33/38.54/39.17 132.92/169.46/156.42
after rust 100 415.04/407.74/425.93 401.0/406.98/422.3 7733248/7831552/7716864 123.25/125.67/127.96 10564.08/7881.62/8306.67 134.83/115.0/133.5 323.12/350.12/344.67
after ruby 100 1263.29/1274.34/1278.16 1260.22/1266.88/1262.18 37552128/40337408/39059456 2863.62/2892.38/2839.08 21909.83/22155.96/21989.21 717.92/608.58/676.25 1097.12/1059.75/1147.83
after npm 100 954.74/625.69/652.84 1001.09/881.23/907.52 107053056/112558080/110821376 838.13/739.83/805.17 43649.04/10839.5/11793.79 246.21/245.29/256.13 969.08/950.75/993.33
```

</details>


### Ruby and TypeScript follow-up

The [CLI matrix](../../usr/scripts/license-matrix.rb) first failed in both clients because `package --strict` returned success without an identifier. Ruby had already removed the flag and TypeScript dispatched without arguments. The equivalent Rust run passed. The follow-up audit found these issues in order of impact.

| Priority | Observed failure | Correction and regression |
| --- | --- | --- |
| High | Per-package validation could leave earlier archives or destinations written. The old dry run checked only versions. | Parse both modes explicitly. Validate the entire selection before a dry run or writes to multiple destinations. A two-remote fixture checks for no partial files. Selecting only the valid remote succeeds. |
| High | Direct calls to the Ruby and TypeScript publish functions bypassed CLI checks. Both accepted a second package without attribution. | Validate every selected package in each writer before local writes or the first server request. Tests exercise both writers directly and require refusal with no delivery. |
| High | Ruby resolved a named publish destination against the caller's directory even with `--path`. | Resolve it against the project. Run publish and yank from its parent and check the index location. |
| High | With a matching receipt, removing a listed license and running `verify` returned success in both clients. The cache reader swallowed the file error and downloaded a replacement. | Propagate tree read errors after matching the receipt and locating a spec. The regression keeps the catalog available, requires both commands to refuse the missing file, then removes the catalog and checks that inspection never repairs a wrong receipt. |
| Medium | A fresh project saw a stale Git revision whenever the old version satisfied its constraint. | Test fresh consumers independently with `>= 1.0` and `~> 2.0`. One selects the new revision even when the previous one still qualifies. The other requires a new major. |
| Medium | Both clients lost the consumer's route to the license at search, plan, install and offline inspection. | Select summary and license together. Check the preview and quiet mode. Check identity, project-relative paths, symlinks, declared bytes and registry receipts before displaying each installed package. |

The Git origin is authoritative for an unpinned online selection. The lock identifies the revision for subsequent installs. The shared mirror, per-revision catalog and extracted packages are derived. A cold online run clones the source. A warm unpinned run fetches its tip. Resolution sessions reuse that revision. Offline use needs a local copy. Rebuild lost caches from the locked revision and matching artifact, subject to availability. No remote latency bound was measured.

The new CLI requirements exposed old test publishers with no license documents. Updated those fixtures to ship terms and attribution. `make model-check` passed selection properties, recovery, 195 selections, four transition groups and resolution contracts before the sandbox blocked the local download server. With loopback access, `ruby usr/scripts/lock-matrix.rb` passed the shared span check and 47 cases for each implementation. `ruby usr/scripts/review-checks.rb` passed. The [release record](../changelogs/20261224165903_prepare-2-0-0-release.md#local-evidence) lists the final test and packaging runs.

The CLI tests use local files and disposable catalogs. The audit covered parsing, selection, reads, cache reuse, archive writes, local catalog updates and terminal output. There is no queue or database in this path. Live network publication and concurrent writers to the same catalog remain untested. At 44 columns the report keeps package identity and file paths separate, and the longer option lists wrap. The report can be partial on error. Use the exit status.

### Document validation under load

The first candidate was to avoid rereading documents during preflight. Both resolvers already hold the declared bytes to hash them, so they record the first invalid document while the bytes are available. The next candidate was the cost of checking UTF-8 and blank text. A disposable single-stage probe loaded the same LICENSE, NOTICE and guide buffers as the Rust fixture above. For each of five fresh processes it warmed up 50 batches and measured 400, timing just the document scan with a monotonic clock. Each batch traversed 1, 10 or 100 packages. Invalid UTF-8, NUL, Unicode whitespace and nonblank text had to retain their results. Local-only inputs generated no cache writes or network traffic. RSS includes the runtime and fixture.

The primary metric for each independent trial was the p95 duration of one 100-package scan, in microseconds. The median baseline p95 at 1, 10 and 100 packages was 1, 8 and 86 for Ruby and 1.38, 15.08 and 94.17 for Node. Each row gives the median of five process p95s and their maximum. Process elapsed time and CPU are separate medians in milliseconds. RSS is median peak bytes. No repository limit changed.

| Client and change | p95 median / max µs | Elapsed / CPU ms | Peak RSS bytes | Decision |
| --- | ---: | ---: | ---: | --- |
| Ruby initial | 86 / 89 | 73.50 / 70.92 | 25,804,800 | Reference |
| 1. Clone instead of duplicate | 99 / 107 | 77.92 / 75.08 | 25,821,184 | Discard |
| 2. Use the encoding constant | 85 / 89 | 72.33 / 69.27 | 25,722,880 | Keep for consistency with the spec reader. No speed claim. |
| 3. Find the NUL position | 221 / 358 | 112.22 / 84.81 | 25,837,568 | Discard, noisy |
| 4. Iterate with each_pair | 94 / 108 | 83.31 / 78.67 | 25,640,960 | Discard |
| 5. Short-circuit LICENSE | 89 / 142 | 74.42 / 71.39 | 25,739,264 | Discard |
| Node initial | 94.17 / 112.38 | 132.27 / 95.04 | 58,654,720 | Reference |
| 6. Find the NUL position | 92.54 / 103.96 | 134.48 / 92.97 | 58,572,800 | Discard |
| 7. Decode to a string and validate separately | 89.67 / 95.63 | 134.55 / 96.01 | 59,080,704 | Discard |
| 8. Decode before checking NUL | 72.88 / 92.33 | 124.81 / 90.87 | 58,703,872 | Discard |
| 9. Validate all bytes, skip decoding for printable ASCII starts | 45.00 / 47.67 | 112.96 / 81.77 | 58,851,328 | Retain with Unicode fallback |
| 10. Iterate map keys | 74.13 / 75.04 | 122.51 / 87.89 | 58,621,952 | Discard |

Trial 9 still checks the entire buffer for malformed UTF-8 and NUL, even after a printable prefix. Test cases include both failures after valid ASCII. The scan timings exclude resolution, directory enumeration and archive writing. The measurements do not establish an end-to-end speedup.

The full publisher probe ran from each local fixture with one warmup, three new processes and `pray publish --strict --dry-run --root one --root two` as above. Both clients emitted two plan lines per package. The output digests agreed before and after the trials. The 100-package runs before optimization took 243.98 ms in Ruby and 196.98 ms in Node at the median. Final medians follow. These include startup.

| Client | Packages | Elapsed ms | CPU ms | Peak RSS bytes |
| --- | ---: | ---: | ---: | ---: |
| Ruby | 1 | 194.18 | 190.77 | 43,220,992 |
| Ruby | 10 | 202.59 | 199.21 | 43,417,600 |
| Ruby | 100 | 227.07 | 222.66 | 47,644,672 |
| Node | 1 | 148.70 | 143.31 | 72,302,592 |
| Node | 10 | 161.03 | 158.20 | 75,415,552 |
| Node | 100 | 180.90 | 188.85 | 88,031,232 |

After the direct library fixes, repeated the same two-destination dry run with the extracted gem and npm CLI. All 18 output digest prefixes matched the checkout runs. At 100 packages the median elapsed times were 184.51 ms for Ruby and 180.83 ms for Node. These separate startup environments are a release check. Use the same environment for performance comparisons. The packed samples are in `target/release-prep/publish-packed-2.0.0.txt`.

The [2.0.0 release record](../changelogs/20261224165903_prepare-2-0-0-release.md#performance) gives the final compatibility measurements, size limits and remaining timing overruns. Local samples for the separate probes are under `target/release-prep/` in `document-pressure-2.0.0.txt`, `publish-before-2.0.0.txt` and `publish-final-2.0.0.txt`.

### Project lock refresh

The initial root installation was blocked pending approval to update managed files. The [2.0.0 preparation](../changelogs/20261224165903_prepare-2-0-0-release.md) completed the approved offline refresh. The project now locks `prayer-publisher` 0.1.1. Root inspection and strict verification passed.

## Next

1. Coordinate a registry identity before releasing the publisher skill. The existing bare name `prayer-publisher` works as a path dependency. A local publish accepted that name but search rejected the resulting index under RFC 0060. The disposable `sample/publisher` test passed. Preserve path compatibility and migrate the index and consumers together. No published catalog was changed.
2. Review the experimental contract and the remaining unbound prayspec bytes. Compare against original and corrected catalogs if supplied. Keep the compatibility limits visible until a separate calibration uses matching workloads.

## Source

- Maintainer report “Pray compliance support for redistributed guidance packages” supplied for this review.
- [Package release and inspection contract](../../rfcs/0129-package-licenses.md) and [distribution contract](../../rfcs/0060-distribution.md).
- [Publisher skill source](../../prayers/prayer-publisher/skills/prayer-publisher/SKILL.md), [release validation](../../crates/pray-core/src/package_license.rs) and [locked package checks](../../crates/pray-core/src/lockfile_package.rs).
- [Compatibility driver](../../scripts/pressure-bench.rb) and [local ceilings](../../scripts/pressure-ceilings.json).
