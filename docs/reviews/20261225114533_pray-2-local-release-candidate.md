# Pray 2.0.0 local candidate

## Participants

Andrei Makarov

## Decisions

Hold publication. This preparation stays on `main` at `0423091` with uncommitted changes. A tag at that commit would omit the candidate. Treat `kiskolabs/prayer-publisher` 0.1.1 as a provisional local identity based on the source repository. Confirm authority for that namespace before delivery. No remote distribution, tag, branch change or commit was part of this run.

## Effects

### Regressions and corrections

- The [feedback matrix](../../usr/scripts/verification/feedback.rb) first stopped at the missing Rust recipient. A separate two-source receiver observed a wrong TypeScript destination, implicit acceptance and the Ruby lock reader error. The initial Rust redirect control also failed. All nine pairs now deliver the intended decision, edition and span in both tested source orders. One order uses the namespace as the implied source. Ambiguous choices produce no submissions. The clients refuse HTTP redirects. Malformed input returns 400. The Rust web test now checks the private stored notes and public counts separately.
- A dropped response produced one observed POST per client. Each client warned that delivery was unconfirmed. There is no durable receipt, automatic deduplication or authenticated feedback. Notes can be stored in plaintext. Keep server state out of static exports. The terminal prints the destination at send time. Review it before invoking the command. No interactive confirmation is implemented.
- The [registry matrix](../../usr/scripts/verification/registry.rb) first accepted blocked registries in Rust and Ruby. The Rust publisher omitted a signing fingerprint and Ruby dropped it while resolving. The corrected clients enforce registry denial, signed-package requirements and publisher lists on these fixtures. The approved key succeeds and an unapproved key or legacy digest fails under a publisher restriction. This tests consumer policy. A source-level publisher list cannot express a separate owner for each package.
- The original detached transfer failed on missing metadata or changed lock paths. All nine signed and all nine unsigned transfers now restore from an empty receiving cache with the local source directory absent. Tests enforce the receiving policy and reject a changed archive before retrying with the original bytes. Frozen install, strict verification and license inspection preserve the lock. A broader `input-fork` check caught an omitted source declaration during the first pass. The fix shares source selection with resolution. Keep independent Git and network source archives. See [retention and recovery](../../rfcs/0071-project-local-pray-directory.md).
- The old index produced exit 4 on search. The active index no longer advertises the bare name. Old metadata, archive and torrent files remain at their original paths. The [distribution matrix](../../usr/scripts/verification/distribution.rb) checked all nine publisher and consumer pairs with the actual skill. Search, strict install, installed bytes, MIT disclosure and strict verification passed. Registry publication remains pending.
- Both [orchestration regressions](../../scripts/release/spec/distribution_spec.rb) failed before the change. The release helper builds the locked workspace CLI, checks its version and validates all selected destinations before the orchestrator starts earlier registry steps. A disposable consumer exercises a real local publish. Live authorization, remote writes and recovery after partial publication remain separate checks.
- With `--port 0` the Rust server printed port zero and both listener tests failed. It now reports the port assigned by the OS. The two tests read the spawned process's startup output instead of releasing an available port and probing for a listener. Both serial and parallel runs passed locally. This removes a race in the test setup. The original Linux failure's cause remains unconfirmed.

### Local validation

- `make test-rs`, `make test-rb`, `make test-ts` and `make test-release` passed. The release suite ran 30 examples. TypeScript ran 324 core and 110 CLI tests on a source copy after `npm ci --offline --ignore-scripts --no-audit --no-fund` in `npmjs`. Both `npm -w pray-core run test:deno` and `npm -w pray-cli run test:deno` passed, as did their `test:bun` counterparts.
- `make -C rubygems/pray-cli mutate` killed 9 of 9 mutations. The Ruby suite included 636 property cases and eight invariant checks. `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings`, `make loc-check rfc-ids` and `npm --prefix npmjs/pray-core run lint` plus `npm --prefix npmjs/pray-cli run lint` passed. The line-count check reported warnings.
- `cargo test --locked -p pray-cli --test network_failure` passed five tests, repeated with `-- --test-threads=1`. `cargo test --locked -p pray-core --test git_source_fetch_bytes -- --ignored --nocapture` passed one and `cargo test --locked -p pray-bench -- --ignored --nocapture --test-threads=1` passed ten.
- `ruby usr/scripts/lock-matrix.rb input-fork` passed in all three clients after the source correction. `target/debug/pray install --offline --frozen` and `target/debug/pray verify --strict` passed at the project root. `scripts/release/all.sh --dry-run --only distribution --root ./prayers` passed.
- `cargo build --release --locked -p pray-cli` and `ruby usr/scripts/verification/installed.rb OUTPUT` produced an unsigned macOS arm64 CLI, a release gem and two npm packages. The installed CLIs reported 2.0.0 and equal JSON analysis counts. The first test driver used a generic gem build and failed to activate its isolated dependencies. It now uses the release packer, installs cached dependencies first and checks the TypeScript version suffix explicitly. The temporary local catalog also passed `shasum -a 256 -c SHA256SUMS` with the four artifacts.

### Rust package verification

`env -u JSR_TOKEN -u PRAY_SIGNING_KEY -u PRAY_PUBLISH_TOKEN make release-dry-run` exited 0. The simulation checked the core crate, npm, JSR and RubyGems (587 examples passed), then printed tag and GitHub release previews. It skipped distribution, covered separately above. The published registry did not yet contain `pray-core` 2.0.0. The helper fell back to `cargo check --locked` for `pray-transport` and `pray-cli`. Recheck actual registry resolution in dependency order during an authorized release.

`cargo package --locked --offline --allow-dirty -p pray-core -p pray-transport -p pray-cli` reproduced [Cargo 1.99.1's temporary registry error](../dependencies/20261220212732_cargo-offline-workspace-verification.md). Cargo stopped at `no hash listed for pray-core v2.0.0`. I extracted the three newly generated archives from `target/package/tmp-registry`, checked each `LICENSE.md` and compared each `src` directory with the checkout using `diff -qr`. All matched.

In a temporary workspace with those three members and local `[patch.crates-io]` entries for the core and transport crates, the packaged CLI lock did not support a locked workspace build. Starting from the repository lock, `cargo metadata --offline --format-version 1` retained 275 of the 309 package records with matching names, versions, sources and checksums. `cargo build --locked --offline -p pray-cli` succeeded there and `target/debug/pray version` printed `pray 2.0.0`. This exercises the extracted sources with local siblings. It leaves registry verification open.

### Candidate files

The local archive `target/pray-2.0.0-local-arm64.tar.gz` has SHA-256 `4cab33e2faae17af2ecfb5f5e553c724a36e2b5e904da977d8f0e19138ee3e1f`. The ten entries in `SHA256SUMS` cover the macOS arm64 executable, three crates, the gem, two npm archives and three local distribution files. All six language packages include `LICENSE.md`. No release signature was created.

The first catalog inherited a local account label. I rebuilt it with `PRAY_SIGNER=local-release-check` and confirmed byte-identical skill archives. The legacy digest authenticates no publisher. Building from the full project needed access to the shared Git sources. After unpacking, `shasum -a 256 -c SHA256SUMS` passed. In a new consumer using that local catalog, `search` succeeded. The first `install --offline --strict` refused an uncached package. A normal `install --strict` from the local directory followed by `install --offline --frozen`, `license`, `verify --strict` and `cmp` against the original skill passed. This differs from a detached project carrying a populated vendor copy.

The simulation started before the final Ruby loading change. Its Ruby stage ran after the change. The installed gem and final checks use the corrected code. I added migration guidance for Rust `ConfessionSubmission.span_id` to the root changelog, then repeated `scripts/release/tag.sh --dry-run`, `scripts/release/github.sh --dry-run` and `make test-release`. Both previews include the field and all 30 examples passed. The changelog date is a preparation date. Set the actual date when delivery is agreed.

### Final checks

`make -j2 -k formal-check model-check` initially failed on the Ruby signing identity, frozen transfer and TypeScript `input-fork`. After correction both targets passed, including a further full run after the Ruby memory change. Z3 proved 43 model claims and reproduced six expected counterexamples for the negative controls. The clients agreed with all 88,218 individual decisions across 8,397 predicates, 15,825 catalogs and 864 projects with six modes per client. The frozen matrix covered 324 transitions and export checks covered 144 selections. The transition checks covered 66 concrete obligations and 162 recovery obligations. These are bounded checks subject to the [model assumptions](../formal-verification.md).

`cargo test --release --locked -p pray-core --lib shared_dependency_four_parents -- --ignored --nocapture` found 152,128 feasible assignments in 1,048,576 combinations, zero missed solutions and a maximum of 112 lookups.

`make size-check` passed all five limits.

| Artifact | Measured | Limit |
| --- | ---: | ---: |
| Rust executable, bytes | 9,306,624 | 9,500,000 |
| Ruby gem, bytes | 146,944 | 147,456 |
| npm core packed, bytes | 161,065 | 163,840 |
| npm core unpacked, bytes | 489,895 | 700,000 |
| npm core files | 399 | 400 |

### Performance controls

The [historical study](../issues/20261221094108_package-integrity-and-pressure-controls.md#compatibility-measurement-design) traces the time limits to 15 measured iterations. The current gate uses 50 with five warmups. The elapsed and CPU budgets cover the whole measured loop. No budget or workload changed.

Before the final Ruby correction I repeated the alternating comparison with `b60ac53`. All 925 control paths matched the Git blobs. Five processes per cell across three clients, two loads, two iteration counts and two source trees yielded 120 matching workload identities (input bytes, output bytes and output digest). At ten packages and 50 iterations both revisions exceeded the elapsed limits.

| Client | Control ms | Candidate ms | Ceiling ms |
| --- | ---: | ---: | ---: |
| Rust | 39.87 | 38.63 | 13 |
| Ruby | 235.67 | 128.96 | 84 |
| Node | 115.70 | 86.51 | 42 |

Both initial five-sample gates also exceeded the Ruby peak memory limits. The first measured 38,518,784 and 40,648,704 bytes at one and ten packages. Requiring `pray` loaded 13 OpenSSL features even for an unsigned local path. Loading OpenSSL when verifying signed material reduced this count to zero on the unsigned path. The signing controls ran again.

For each load I ran ten alternating comparisons with three fresh Ruby processes per side using `PRAY_BENCH_ITERATIONS=50 PRAY_BENCH_WARMUP=5 PRAY_BENCH_PACKAGES=N ruby rubygems/pray-cli/benchmarks/compat_bench.rb`. The before copy differed only in OpenSSL loading. Every pair had lower median peak RSS with the change. The median of those ten medians fell from 38,625,280 to 34,004,992 bytes at one package and from 40,108,032 to 34,930,688 at ten. Input bytes, output bytes and output digests matched. These are repeated measurements of one change. The ten-cycle optimization study remains open.

`ruby scripts/pressure-bench.rb --self-test` passed. Two final `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` runs both exited 2. The table shows first and second medians. Each cell used five samples. All workload identities matched the two earlier gates. There are no limits for 100 packages.

| Client | Packages | Elapsed ms | CPU ms | Peak RSS bytes | Resolution p95 µs |
| --- | ---: | ---: | ---: | ---: | ---: |
| rust | 1 | 5.03 / 5.64 | 5.03 / 5.63 | 4210688 / 4227072 | 89.62 / 120.5 |
| ruby | 1 | 20.96 / 22.02 | 20.91 / 21.84 | 34111488 / 33636352 | 387.04 / 419.29 |
| npm | 1 | 19.49 / 19.05 | 29.92 / 29.48 | 71483392 / 71368704 | 423.33 / 426.08 |
| rust | 10 | 40.24 / 41.52 | 40.21 / 41.44 | 4669440 / 4702208 | 903.08 / 931.12 |
| ruby | 10 | 130.65 / 132.72 | 130.48 / 132.44 | 34799616 / 34930688 | 2393.17 / 2436.33 |
| npm | 10 | 85.79 / 86.23 | 135.67 / 136.62 | 84688896 / 84918272 | 1604.21 / 1680.58 |
| rust | 100 | 396.87 / 405.02 | 396.13 / 404.54 | 7618560 / 7602176 | 7496.21 / 7584.75 |
| ruby | 100 | 1244.72 / 1266.43 | 1231.6 / 1261.99 | 37371904 / 37666816 | 21311.21 / 22365.25 |
| npm | 100 | 637.17 / 637.16 | 884.29 / 897.48 | 112934912 / 112721920 | 11124.71 / 11343.08 |

The gates exceeded 12 and 13 [limits](../../scripts/pressure-ceilings.json). Both missed the same eleven elapsed and CPU limits and the ten-package Rust resolution p95 limit of 807 µs. The second also missed the one-package Rust resolution p95 limit of 114 µs. Every memory limit passed. Repeated resolution requires profiling even if the whole-loop limits are reviewed separately.

### Source identity

The final pre- and post-pressure fingerprints matched on 1,521 paths at SHA-256 `e911102c5f10781c93cda2a5cb9ae634b68a13acc6bbc5da2eee1129f9ab07be`. The earlier digest before the root changelog clarification was `cf1d49c6d88234cc1317088cb8e5d2acc31d6d741d337a7856dbc0f8b68601e4`. These fingerprints cover a selection of working files including untracked sources. They exclude working records and provisioned guidance. A release must have its own revision.

```ruby
require "digest"
paths = %w[Makefile Prayfile Prayfile.lock prayers README.md CHANGELOG.md rfcs Cargo.toml
           Cargo.lock crates rubygems npmjs scripts usr/scripts testdata fixtures .github/workflows]
files = IO.popen(["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z", "--", *paths], &:read)
digest = Digest::SHA256.new
files.split("\0").sort.each do |path|
  digest << path << "\0" << Digest::SHA256.file(path).digest if File.file?(path)
end
puts digest.hexdigest
```

### Review scope

Reviewed the terminal diagnostics for an accepted submission, a refused decision and an unconfirmed response. The recipient appears before the delivery result. Long destinations wrap on a narrow terminal. The test verifies the text and submitted record, not another person's ability to interpret it. The public page check covers note visibility and decision counts. It does not evaluate browser layout or assistive technology.

## Next

The [December 26 checks](../issues/20261226064441_release-timing-and-staged-crates.md) supersede this candidate's local timing and Rust packaging evidence. The following actions record the decision before that work.

Keep A1 and A10 open. Measure Rust resolution against the control on a quiet runner and profile all three loops before proposing a separate workload or budget decision. Require two complete passes. Confirm the publisher namespace and release date. Keep the [remaining work](../issues/20261225110320_pray-2-release-work-plan.md#next) tied to the exact source selected for delivery. Verify matching Linux and Windows CI, review the final diff and package contents, and collect authorization before any publication. Preserve copies of the unsigned artifacts outside disposable build caches if they need to be retained.

## Source

[Earlier fact check](20261225105814_pray-2-release-and-zero-trust-fact-check.md) · [Verification limits](../formal-verification.md) · [Timing history](../issues/20261221094108_package-integrity-and-pressure-controls.md#compatibility-measurement-design) · [Release helpers](../../scripts/release/README.md)
