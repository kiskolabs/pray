# Package signing and digest compatibility

## Participants

Andrei Makarov

## Decisions

Keep the v1 SHA-256 representation, normalized trees, marker IDs and Ed25519 payload. All clients should validate the selected seed before a dry run or release. Local re-signing is explicit. Preserve valid rows on ordinary publication, including a legacy row when a new key is available. Do not introduce a new algorithm, encryption format or dependency.

## Effects

### Findings and regressions

The starting point was the working tree at 0423091 with existing unpublished changes. The review followed CLI input through selection, archive construction, signing, local catalog reuse, upload and verification. The local archive and version row are durable publication records. An ordinary publish checks archive and prayspec identity and verifies the stored row with its own identity. Re-signing builds from the resolved local package. A cache or vendor snapshot is a separate copy subject to the consumer's current trust policy.

1. High impact, high likelihood for Ruby publishers, confirmed with high confidence. The Ruby parser discarded the explicit key path and the writer ignored the environment setting. A publisher requesting Ed25519 got a legacy digest. Repeating a Rust or TypeScript release with Ruby also lost the recorded key. The new signing check reproduced both directions. The CLI now passes one validated key through local and server publication. The local skip decision uses the registry verifier. No evidence showed acceptance under a signing-required policy.
2. Medium impact, high confidence. Ruby and TypeScript used the signer label even with a recognized legacy fingerprint. A valid row could be rewritten. Tests failed on the normalized fingerprint and on a changed identity before both readers and writers adopted the Rust rule. A catalog that previously hashed the label despite a recognized fingerprint must be regenerated from trusted source. Neither legacy representation proves publisher identity.
3. Medium impact, high confidence. TypeScript accepted a short seed during a dry run and treated an empty signature as absent. The CLI and metadata checks reproduced both behaviors. Key validation now precedes the plan, and a present empty signature fails verification.
4. Low impact, high likelihood on missing files, confirmed with high confidence. Rust and TypeScript included the requested key path in diagnostics for a missing synthetic file. Each client now reads at most 33 bytes and omits the path from that error. The regression checks both output streams. No real private key was required.
5. The local upgrade test passed only for Rust before adding Ruby and TypeScript support for --resign. The matrix checks withdrawal and time preservation across upgrade, ordinary re-publication with a new key and explicit rotation. Invalid requests must leave the destination absent.
6. The first size check measured a 147,968 byte gem against 147,456 allowed. Sharing key loading and SSH wire parsing between publication, login and agent code, reusing registry metadata parsing and reducing repeated destination handling removed the overrun. A report test caught an absolute expansion of a relative destination during this refactor. The CLI again passes through the requested destination.
7. Medium impact, high confidence. A synthetic SSH public blob with trailing data and a short agent signature were both accepted by the old Ruby parsers. The new tests failed on those inputs before the change. Ruby now requires the exact Ed25519 public key and signature sizes, bounds the agent frame and checks its byte counts. A simulated socket confirms the request still carries the original public blob and a multibyte challenge. No live agent, remote login or user key was used.

The scope includes terminal help, bad input, successful publication, dry runs, local re-publication and a simulated server upload. No browser, account lifecycle, cloud deployment, native extension, learned model, worker queue or database is part of this change. A remote server's write authorization, interrupted multi-file publication and concurrent writers remain outside the proof.

### Pressure runs

Darwin arm64, local legacy compatibility fixture. Network transfer was outside the workload. RSS covers the process lifetime. The samples include local input and output bytes. The harness measures parse, resolve, render and lock. It does not measure signing latency. The probe self-test separated 9.5, 100584.04, 20 and 4714.04 microseconds. A direct one-package Ruby run with 20 warmups and 500 iterations reported stage p95 values 28.21, 345.58, 12.46 and 63.75 microseconds, wall 148.84 ms and CPU 148.66 ms.

The baseline began at 07:55:47 UTC on 2026-12-26. Three samples per implementation at 1, 10 and 100 packages used five warmups and 50 measured iterations. The original gate covers 1 and 10. For the experiment at 100, use each timing maximum and median RSS times 1.15, rounded up. Tighten the proposed Ruby render p95 from 778 to 750 microseconds. No repository ceiling change.

Each cycle changed one candidate in an isolated Ruby copy against the original. Alternate order within each pair. The primary metric throughout was median render p95 in microseconds at 100 packages. Each pair used three samples per side. All ten trials passed the experimental Ruby limits, digest parity and small checksum controls. The measurements below give control then candidate.

1. Prefixed hexdigest interpolation, 581.04 to 598.42. Reject.
2. Unpack only eight marker digits, 556.92 to 573.50. Reject.
3. Strip trailing line breaks with chomp after normalization, 558.71 to 527.33. Keep.
4. Branch on carriage returns before chomp, 566.92 to 540.21. Reject redundant normalization check.
5. Guard chomp on the final newline, 593.00 to 566.62. Reject extra branch.
6. Chomp the builder input, 600.50 to 535.08. Reject because raw builder input can have different line endings.
7. Append the body in bulk, 593.38 to 564.38. Reject because it bypasses per-line handling.
8. Reuse the opening marker string for the closing marker, 602.33 to 573.08. Keep.
9. Trim once before both consumers, 604.62 to 540.00. Reject because the builder also has a separate header caller.
10. Allocate an explicit digest instance for hexadecimal output, 623.92 to 564.17. Reject because control variation overlaps the change.

Stop after these ten candidates. Control medians ranged from 556.92 to 623.92 microseconds. The retained changes simplify the same operations. The comparisons do not support a general speed claim. Local raw reports and the trial driver are under `tmp/codec-check/` as `base.json`, `trials.json` and `cycles.rb`.

The final compatibility run ended at 08:28:54 UTC. The existing gate passed at 1 and 10. The extra 100-package comparison passed every experimental ceiling in `tmp/codec-check/probe.json`. The output digest matched across implementations and runs at each load. At 100 packages all measured 25,523 input and 4,899 rendered bytes. Local report `tmp/codec-check/after.json` contains the three raw samples per load. Below, each pair gives the baseline and final median. Times for the process are in ms, stage p95 values in microseconds, and peak RSS in bytes.

- Rust wall 346.00 to 336.64, CPU 344.79 to 336.50, RSS 7585792 to 6733824. Parse 125.25 to 119.88, resolve 6757.12 to 6259.79, render 126.92 to 58.00, lock 241.75 to 235.25.
- Ruby wall 1049.83 to 1028.98, CPU 1049.17 to 1026.45, RSS 38633472 to 38273024. Parse 1564.96 to 1486.92, resolve 18415.29 to 18726.25, render 624.96 to 577.17, lock 1084.33 to 996.46.
- Node wall 530.21 to 519.26, CPU 763.97 to 754.26, RSS 110755840 to 111525888. Parse 512.63 to 551.08, resolve 9599.46 to 9321.04, render 262.42 to 264.88, lock 740.79 to 760.08.

### Local signing pressure

Run `ruby tmp/codec-check/publish-bench.rb` with the release Rust CLI, Ruby CLI and built Node CLI. Each process runs publish --root with --resign on 1, 10 or 100 copies of the simple project package with distinct names. Supply one temporary Ed25519 seed file per load. Warm up once, rotate client order and take three samples. Verify each stored archive hash and signature after timing. All 999 measured records passed. This includes process startup, local reads, rebuild, signing and writes. No network service was used. The existing compatibility ceilings do not apply to this separate observation.

Local report `tmp/codec-check/publish-pressure.json` covers 2026-12-26T08:29:02Z through 2026-12-26T08:29:24Z. For each load, the median figures below give wall ms, CPU ms, process peak RSS bytes, input bytes and resulting catalog tree bytes. The time utility rounds CPU to hundredths of a second. A zero is below its resolution.

- Rust at 1 package, 8.48, 0, 5996544, 2206, 3713.
- Rust at 10 packages, 22.74, 10, 6930432, 21943, 36600.
- Rust at 100 packages, 164.17, 150, 8323072, 219583, 365764.
- Ruby at 1 package, 234.16, 210, 48676864, 2206, 4096.
- Ruby at 10 packages, 404.16, 370, 52166656, 21943, 40370.
- Ruby at 100 packages, 2065.5, 1840, 56442880, 219583, 403446.
- Node at 1 package, 176.29, 160, 76791808, 2206, 4089.
- Node at 10 packages, 359.01, 340, 82804736, 21943, 40244.
- Node at 100 packages, 2170.96, 2060, 90767360, 219583, 402653.

### Validation

- `ruby scripts/pressure-bench.rb --self-test`, `PRAY_BENCH_PACKAGES=1 ruby rubygems/pray-cli/benchmarks/compat_bench.rb`, `PRAY_PRESSURE_SAMPLES=3 make -s pressure-bench PRESSURE_ARGS='--json --propose --gate'`, `ruby tmp/codec-check/cycles.rb` and `PRAY_PRESSURE_SAMPLES=3 make -s pressure-bench PRESSURE_ARGS='--json --gate'` passed.
- `cargo test` passed 811 tests with 12 ignored. `cargo fmt --check`, `cargo clippy`, `make loc-check` and `git diff --check` passed. The line check reported 240 warnings.
- `make test-rb` passed after fixing an extra pair of unset options in the Ruby parser result and separating re-signing validation. In rubygems/pray-cli, `bundle exec rspec spec/pray/cli_parse_spec.rb` then passed all 14 cases including the added explicit-option test. `bundle exec rubocop --cache false spec/pray/cli_parse_spec.rb` passed.
- `make test-ts` passed 325 core and 110 CLI tests. `npm run lint` passed in npmjs/pray-core and npmjs/pray-cli with informational suggestions.
- `ruby usr/scripts/verification/signing.rb` reproduced the findings on the original clients and passed after rebuilding. `ruby usr/scripts/verification/prove.rb` proved 49 obligations and confirmed seven expected counterexamples, including six signing obligations and one signing witness. The proof assumes correct cryptographic primitives.
- `make -j2 -k formal-check model-check` completed the model target including the lock and license matrices. The formal target ran the new path regression against older binaries and failed it. A subsequent standalone `make formal-check` passed on fresh builds. Run npm builds separately from these checks because they replace the compiled modules under test.

- `make size-check` initially failed by 512 bytes on the Ruby gem. The final check passed at 147,456 bytes with no headroom. Rust measured 9,306,624 bytes. The npm core measured 161,991 packed bytes, 492,221 unpacked bytes and 399 entries. No limits changed. The signing and SSH regressions ran in rubygems/pray-cli with `bundle exec rspec spec/pray/login_spec.rb -e 'Ed25519' -e 'SSH agent'`. All three passed after the repair. `bundle exec rspec spec/pray/publish_spec.rb spec/pray/cli_parse_spec.rb` passed all 25 cases including the relative destination check.

- `make -j2 -k test-rb formal-check` passed after consolidating the Ruby key and wire handling. `make test-rb` also passed with the final relative destination regression. The comparison reported no disagreements for 8,397 ranges, 15,825 catalogs and 864 package inputs per client.

### Terminal review

All three publish help commands returned success and listed --signing-key, --resign and --dry-run. The usage line reaches 135 columns and wraps at 80. The focused text explains the key source and explicit rebuild. Missing or invalid input leaves the destination absent. Successful local publication and unchanged re-publication were checked on disk. There is no interactive loading state. A human terminal review of wrapping and readability remains open.

## Source

- [Package integrity](../../rfcs/0050-security-and-trust.md) and [version preservation](../../rfcs/0061-publish-version-preservation.md)
- [Proof boundaries](../formal-verification.md), [symbolic decisions](../../usr/scripts/verification/signing_policy.rb) and [executable comparison](../../usr/scripts/verification/signing.rb)
