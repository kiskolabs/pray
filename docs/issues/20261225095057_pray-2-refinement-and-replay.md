# Pray 2.0 lock integrity, repair and replay

Keep the release on hold. The corrections below are local. The existing catalog still needs an assigned namespace. The timing gate failed. Release provenance needs a fresh rehearsal.

## Participants

Andrei Makarov

## Decisions

Keep the branch, index, release tags and published packages unchanged. Use the existing resolution key, one package per name, and keep local path names independent of registry naming. Reserve the existing Ruby producer's repair for ordinary install. Keep `since` exclusive for existing peers. Make overlapping reads opt-in.

Check the three CLIs against [finite transition relations](../formal-verification.md#checked-refinement-on-finite-traces). Retain the six solver witnesses as negative controls. The results cannot establish whole-program correctness, an unbounded grammar proof or filesystem durability after power loss.

## Effects

### Reproduction and corrections

Run `ruby usr/scripts/verification/observations.rb` with built CLIs. Before editing the readers and writers, the [original findings](../reviews/20261225091133_formal-verification-of-pray-2.md#reproduced-findings) recurred. In Rust, Ruby and TypeScript order, the extra row first passed strict verification (0, 0, 0), while the same row last failed (6, 6, 6). Bare publication succeeded, then search failed (4, 3, 4). The namespaced control worked in both directions.

- All readers now reject duplicate names in either order and identical repeated rows with exit 2. Verification also checks cardinality for locks supplied directly in memory. All publishers refuse a bare identity with exit 4 before writing files. The namespaced control remains searchable.
- Strict verification recomputes span evidence from the render it already uses. Wrong owner, export and source checksum return 6. The unsupported verification record originally passed strict and frozen checks. Two additional controls showed that render digests and annotation provenance also passed. Readers now refuse all three with exit 8. Required `silenced` and artifact corruption remain independent controls. An unlisted path prayspec can still change its declared license without changing the tree hash.
- Run `ruby usr/scripts/verification/legacy.rb`. Before the correction all three offline installs returned 2 on the captured [Ruby 1.27.0 lock](../../usr/scripts/verification/legacy/Prayfile.lock). The first Ruby fix also repaired during `apply`. The retained refusal test caught that shared dispatch path. The repair now uses the existing transaction, checks package rows after resolution and rolls back on divergence. A complete lock with a different manifest hash still fails verification with exit 6. The diagnostic now distinguishes a hash mismatch from proof of a recipe edit.
- Run `ruby usr/scripts/verification/surface.rb`. The initial six help differences included Node dispatch before parsing the project path. Both help spellings now work with a global path. Known unsupported verbs explain the Rust alternative and return 8 on execution. The unknown verb retains exit 2. The command inventory does not imply execution parity.
- Run `ruby usr/scripts/verification/replay.rb`. Initially Rust ignored the new parameter, Ruby ignored the query and TypeScript returned 404. The three HTTP implementations now cover the inclusive boundary, exclusive legacy filter, malformed cursors, zero and a same-second insert with an earlier name. A Rust framing fixture used an invalid bare identity. The corrected test exercises both filters on a valid catalog and separately refuses the bare row. Full sync remains necessary for backdated or metadata-only changes.

### Local validation

The original review predates these fixes. For the repeat, use the same source with separate npm build directories for concurrent runs. A joint make invocation builds the CLIs once. Earlier builds in the same npm directory would delete the modules used by an active test.

- `ruby usr/scripts/verification/prove.rb` proved 43 obligations and retained six counterexamples. `ruby usr/scripts/verification/refinement.rb` checked 66 concrete installs. `ruby scripts/check-write-recovery.rb --refinement` checked 162 combinations of journal prefix, interruption state, writer and reader. A separate negative check submitted an overwrite on refusal and a lost edit to the trace checker. It detected both false predictions.
- `cargo test --locked -p pray-cli --test stdio_frames` passed both tests after the initial framing failure. `cargo test --workspace --locked --no-fail-fast -- --test-threads=3` then passed 811 tests with 12 ignored by default. `make test-rb` first reported five lint findings. After correction it passed five RSpec shards, 636 property cases and eight invariant cases. `make test-release` passed 28 examples.
- `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings`, `npm --prefix npmjs/pray-core run lint` and `npm --prefix npmjs/pray-cli run lint` passed. `make loc-check` initially reported a 301-line CLI entry point. Moving the repair decision to the install handler restored the limit. `make rfc-ids` passed five checks.
- The 12 Rust tests omitted by default passed separately. `cargo test --release --locked -p pray-core --lib shared_dependency_four_parents -- --ignored --nocapture` found 152,128 feasible assignments among 1,048,576 combinations, missed zero and used at most 112 lookups. `cargo test --locked -p pray-core --test git_source_fetch_bytes -- --ignored --nocapture` passed one and `cargo test --locked -p pray-bench -- --ignored --nocapture --test-threads=1` passed ten.
- `make test-ts` passed 324 core and 110 CLI tests on the corrected sources. `make loc-check` reported 241 warnings and zero failures. `git diff --check` passed.
- `make model-check` passed its first run, which began before the final evidence checks and diagnostic changes. The repeat passed with `make -j2 -k formal-check model-check` in a temporary source copy with an independent npm build. The Rust sources, npm sources, packing script, Makefile, verification scripts and model scripts matched the working tree. Ruby used the same checkout. The repeat passed 195 selections, four transition groups, resolution contracts, recovery, 47 lock scenarios per implementation and all three license matrices.
- `make formal-check` repeated the proofs and found zero disagreements in 88,218 individual decisions, 324 frozen transitions, 144 export cases and 36 help entries per CLI. The lock mutations, catalog round trips, migration, HTTP replay and both refinement groups passed.

### Terminal and guide review

Reviewed the help, repair summary and hash error for the captured project. The command appears first in port help. The diagnostic identifies the hash and gives a command the operator can run before writing. Long diagnostics wrap on a narrow terminal. Rust reports the updated lock. Ruby and TypeScript can finish a successful repair silently. Inspect the diff in each case. The Markdown guide separates the operating instructions from proof limits and links to the executable checks. The command has no interactive, loading or empty view. Browser rendering and assistive technology remain untested.

### Release boundary

The separate `make size-check` passed with unchanged limits.

| Artifact | Measured | Limit |
| --- | ---: | ---: |
| Rust binary, bytes | 9,290,080 | 9,500,000 |
| Ruby gem, bytes | 145,408 | 147,456 |
| npm core packed, bytes | 159,666 | 163,840 |
| npm core unpacked, bytes | 485,263 | 700,000 |
| npm core entries | 399 | 400 |

After the functional runs, `ruby scripts/pressure-bench.rb --self-test` passed. `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` returned 2. Five samples per implementation at each load used five warmups and 50 measured iterations. Workload and digest parity passed. The unmodified gate reported 14 overruns, six elapsed, six CPU and two Rust resolution p95. No configured memory limit failed. Network transfer was outside the workload. The linker warned that older OS versions ignore delay initialization.

| Implementation | Packages | Wall ms / limit | CPU ms / limit | Resolution p95 µs over limit |
| --- | ---: | ---: | ---: | ---: |
| Rust | 1 | 6.48 / 3 | 6.48 / 3 | 125.33 / 114 |
| Rust | 10 | 46.08 / 13 | 45.89 / 13 | 1,041.54 / 807 |
| Ruby | 1 | 23.70 / 16 | 23.40 / 16 | — |
| Ruby | 10 | 145.67 / 84 | 143.79 / 84 | — |
| Node | 1 | 21.42 / 17 | 35.30 / 30 | — |
| Node | 10 | 97.21 / 42 | 154.62 / 71 | — |

At 100 packages elapsed medians were 468.17, 1,508.95 and 904.76 ms respectively. That load has no configured ceiling. Raw local samples are in `target/verification/20261225095057/pressure.json`. This gate does not attribute costs to any individual change. No ceiling was recalibrated.

The [earlier rehearsal](../changelogs/20261224165903_prepare-2-0-0-release.md) predates the code changes. Its archives are stale. The working tree includes independent changes to the root guidance, manifest and lock. No installation into the root or modification of those managed files was part of this verification.

## Next

- Assign a registry identity to the bare entry in [the local catalog](../../prayers/v1/index.json) and coordinate consumer migration before distribution. The local path dependency remains usable. No catalog or signed archive was silently renamed.
- Review the [consumer repair](20261221165130_legacy-ruby-lock-missing-source.md) after a compatible release. The fixture establishes behavior for the captured project. It does not update the external consumer.
- Extend the checked domain to arbitrary multi-target bindings and real interruption points inside recovery. A stronger incremental guarantee would require a durable sequence that includes withdrawals and corrections.
- Keep the [release gates](20261221135045_local-release-gates-and-package-discovery.md#next) independent. Repeat the release rehearsal on the selected revision. No remote CI, tag or publication ran.

## Source

- [Original review](../reviews/20261225091133_formal-verification-of-pray-2.md), [proof scope and commands](../formal-verification.md), [implementation checks](../../usr/scripts/verification/)
- [Lock contract](../../rfcs/0020-resolve-and-lock.md), [CLI](../../rfcs/0040-cli-surface.md), [catalog](../../rfcs/0060-distribution.md), [replay](../../rfcs/0104-federation-transports.md#index-replay)
