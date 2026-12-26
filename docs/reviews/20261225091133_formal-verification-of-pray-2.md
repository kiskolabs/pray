# Formal verification review of Pray 2.0.0

**Keep the release on hold.** All three strict verifiers accept a conflicting package row when the matching row comes last. Each publisher can also create a catalog its own search refuses. The [proofs and comparisons](../formal-verification.md) cover specific obligations. Whole-program correctness remains unproved.

## Participants

Andrei Makarov

## Decisions

Assess Rust, Ruby and TypeScript at `0423091` on macOS arm64. Use each numbered RFC's header for its status. The short list in the [RFC index](../../rfcs/README.md) omits 0124 and 0126 through 0128. Count the 41 numbered documents, excluding the template. Do not infer a production obligation from a draft, an experimental feature or a rejected proposal.

Keep the product, registered contracts, budgets and release state unchanged. Add repeatable checks in the unpublished benchmark crate and maintainer scripts. Strengthen Ruby property coverage. The generated RSpec path list now includes the existing license suite.

## Effects

### Reproduced findings

Exit triples below read Rust, Ruby and TypeScript. Run `ruby usr/scripts/verification/observations.rb` after building the CLIs. The script prints observed codes even for checks whose policy is unsettled.

1. High, lock integrity. On the path fixture, insert a second record for `sample/base` version 1.0.1 immediately before the correct 1.0.0 record. Strict verification succeeds (0,0,0). Put that same extra record last and verification fails (6,6,6). Frozen replay rejects both orders (6,6,3). Each verifier collapses records by name before comparison in [Rust](../../crates/pray-core/src/verify/integrity.rs), [Ruby](../../rubygems/pray-cli/lib/pray/verify.rb) and [TypeScript](../../npmjs/pray-core/src/verify/project.ts). The SMT row model independently falsifies order invariance and validation of every row. Define the allowed identity key at parse time and reject conflicting rows before indexing. Keep both permutations.
2. High, catalog delivery. All three clients publish the bare path-package name `prayer-publisher` to an empty local root under `--strict`. Searching it returns (4,3,4). The same content named `sample/prayer-publisher` publishes and appears in search in every client. RFC 0060 requires a two-segment name when reading an index. The stronger end-to-end condition tested here requires refusal of an invalid registry identity before an index is written. Validate the selected set at publication and coordinate a namespaced catalog identity without breaking the existing path dependency.
3. Medium, evidence scope. Changing the span's package to an absent owner or changing only its source checksum passes strict verification (0,0,0). Frozen replay refuses (6,6,3). Appending the RFC 0020 §31.1 render-output record with a contradictory observed digest passes both commands (0,0,0). Removing required `silenced` fails both (2,2,2). Changing the artifact hash alone fails strict verification (6,6,6). Neither successful command proves every optional claim. Specify which records are recomputed, rejected or advisory and test that distinction across readers.
4. Medium, offline claims. Add only a license declaration to an unlisted path prayspec after installation. All three strict checks still succeed and `pray license` shows the new identifier. RFC 0011 hashes only listed files. RFC 0129 acknowledges this limitation. The test changes no archived bytes. Inspect a trusted copy before relying on unbound claims. Treat binding prayspec bytes as a separate format decision.
5. Medium, command help. [RFC 0040](../../rfcs/0040-cli-surface.md) leaves complete port parity open. Ruby lacks help for `token`, `upgrade` and `completion`. TypeScript lacks `token` and `completion`. These return usage exit 2. In Node, adding `--path DIR` before `help publish` yields general help with exit 0. Without the option command help succeeds. Rust passes all 36 inventory entries, the unknown verb and the path case. The parity comparison flags all six differences. Check the help dispatch order and decide which unsupported verbs should return exit 8.
6. Medium, federation replay. The RFC 0104 time filter cannot provide lossless incremental replay when two changes share a publication second. The [Rust handler test](../../crates/pray-cli/src/server_http_tests.rs) confirms that the later publication at second 123 is absent with `since=123`. The [Ruby handler](../../rubygems/pray-cli/lib/pray/serve.rb) strips the query. No equivalent lossless behavior has been established for the ports. Specify a cursor with a unique ordering before claiming completeness.

### Verification results

- `make formal-check` returned 2. An initial Makefile quoting error prevented execution. After correction all five groups ran. The observations group found three duplicate-row and three bare-name counterexamples. The command surface group found the six help differences above. These counts describe checks across implementations, not twelve independent defects.
- `ruby usr/scripts/verification/prove.rb --models` discharged 38 model obligations and supplied models for six deliberately stronger claims. No solver result was unknown. The [scope and induction arguments](../formal-verification.md#what-the-proof-checks) identify premises and negative controls.
- `ruby usr/scripts/verification/compare.rb` compared 8,397 version predicates, 15,825 ordered catalogs and 864 resolved projects with six modes each per implementation. All 88,218 individual decisions matched. `ruby usr/scripts/verification/frozen.rb` passed 324 transitions. `ruby usr/scripts/verification/surface.rb` passed all 144 export cases and failed help parity. The final target repeated the groups against the rebuilt tree.
- `make model-check` passed the pressure driver self-test, four selection properties, ten shared dependency checks, the Ruby choice benchmark, recovery traces, 195 selections, four transition groups, resolution contracts, the shared span check, 47 lock scenarios per implementation and all three license matrices.
- `cargo test --release --locked -p pray-core --lib shared_dependency_four_parents -- --ignored --nocapture` passed 1,048,576 combinations. Each block had 38,032 feasible cases out of 262,144. The maximum was 112 lookups. The independent count is `16 × (4 × 7⁴ − 6 × 2⁴) = 152,128`. No feasible assignment was missed. This fixed two-release family does not settle completeness for arbitrary graphs.
- `cargo test --workspace --locked --no-fail-fast -- --test-threads=3` passed 811 tests with 12 ignored by default. In addition to the four-parent test, `cargo test --locked -p pray-core --test git_source_fetch_bytes -- --ignored --nocapture` passed one and `cargo test --locked -p pray-bench -- --ignored --nocapture --test-threads=1` passed ten.
- `make -C rubygems/pray-cli mutate` initially missed three of nine changes in `version_satisfies_one`. The new partial-comparison and beta-line properties detected all three. The repeat killed nine and missed zero. `make test-rb` passed five RSpec shards over 87 paths, 636 generated property cases, eight invariant cases, RuboCop on 277 files and RBS. A separate local lint needed `bundle exec rubocop --cache false spec/property_constraint_checks.rb` because its default cache was read-only.
- `make test-ts` passed 324 core and 110 CLI tests. `make test-release` passed 28 examples. `cargo fmt --all -- --check` passed after formatting the new adapter with the workspace's 2021 edition. `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings` passed. `make loc-check` reported 241 warnings and zero failures. `git diff --check` passed.
- Local tools included Z3 5.3.1, Cargo 1.99.1, Ruby 4.0.7 and Node 22.14.0. Network suites used local test listeners. No live catalog or registry was changed. The assessment added terminal diagnostics. The labels separate each client, case and observed result. Long lines wrap on a narrow terminal. There are no interactive states. Browser rendering and assistive technology remain untested.

### Coverage by RFC

The entries below map each RFC to evidence or an explicit limit. The symbolic claims concern the models. The implementation evidence consists of bounded checks, regressions or inspection. No entry certifies an entire RFC.

| Stable RFCs | Evidence and limits |
| --- | --- |
| 0001, 0111 | Five registrar tests cover ID claims. Editorial status and process remain human decisions. |
| 0002, 0070, 0101 | Informational scope, reference layout and crate boundaries. Workspace builds and interoperability give evidence for the tested interfaces. |
| 0010, 0011 | Range lemmas, library comparisons, parser packs, archive tests and independent UTF-8 byte-order tree checks. Unbounded input languages remain open. |
| 0020 | Selection induction, parent feasibility, lock model and frozen replay. Findings 1 and 3 limit strict verification. |
| 0030, 0031 | Span classification, layout, adoption and refusal cases. The earlier wording about local input checksums was revised in §80. Atomicity under all writer schedules is open. |
| 0040 | Help and exit checks. Finding 5 separates reference behavior and port gaps. |
| 0050, 0060 | Lock preference, yanks, metadata and archive comparisons. Trust and signature tests exercise library integration. Finding 2 concerns publication. |
| 0071 | Recovery induction, cross-reader interruption tests and cache cleaning. Recovery data is durable until completion. A lost cache needs the locked source or a matching vendor copy. Source availability and rebuild time are assumptions. |
| 0108 | Implicit and explicit fragment or file selection, exact body bytes and rejected roles. Unbounded paths and encodings remain open. |

| Other RFCs | Evidence and limits |
| --- | --- |
| Proposed 0051, 0061, 0062 | Enrollment and framing suites, timestamp cases and unchanged release metadata. No proof for arbitrary network schedules or deployed services. |
| Experimental 0033, 0034, 0100, 0102 | Destination and symlink refusals, inert adapter tests, cross-reader fixtures and destination DSL. No general OS race proof. |
| Experimental 0104, 0106, 0109 | Cursor witness, locked destination packs and embedder tests. Finding 6 limits replay. |
| Experimental 0114, 0116, 0117, 0118 | Upstream pins, overlay materialization, local prayers and named remotes. Remote retention and atomic delivery across destinations remain open. |
| Experimental 0119, 0120, 0121, 0122 | Related references, optional edges, adoption, installed host-package fixtures. External package managers are outside the model. |
| Experimental 0123, 0125, 0127, 0128, 0129 | Git fork lifecycle, review identifiers, inputs, analysis and frequency cases, release policy and license inspection. Findings 2 and 4 limit consumer assurances. |
| Draft 0124, 0126 | No proof of a release origin or complete destination attribution. A successful local upgrade fixture cannot establish release provenance. |
| Rejected 0115 | No obligation to implement local exclusive provision. RFC 0010 retains the rejection rule. |

## Next

The [implementation follow-up](../issues/20261225095057_pray-2-refinement-and-replay.md) records work after this review. The observations above describe the original revision.

1. Reproduce the conflicting rows and catalog round trip before changing the readers and writers. Retain the negative controls. Repeat `make formal-check`, `make model-check` and the implementation suites on any correction.
2. Resolve strict evidence scope, legacy repair, the help contract and incremental replay separately. Frozen refusal of an incomplete lock is expected. It does not implement the [older Ruby lock migration](../issues/20261221165130_legacy-ruby-lock-missing-source.md).
3. For stronger assurance, establish a checked refinement from each implementation to its abstract state transitions. Include parsing, normalization, error exits, persisted writes and recovery across interruptions. The current proofs assume comparable identities, correct classification of inputs and stable filesystem operations.
4. Keep [release performance checks](../issues/20261221135045_local-release-gates-and-package-discovery.md#next) separate. Passing functional tests does not clear the previously observed timing failures. This review did not recalibrate the ceilings, run remote CI or authorize publication.

## Source

- [Executable verification guide](../formal-verification.md), [solver and client checks](../../usr/scripts/verification/) and [selection model](../selection-model.md)
- [Backlog](20261221081037_backlog-review-before-1-31-0.md#next), [previous formal assessment](../issues/20261223082850_formal-description-validation.md) and [subsequent corrections](../issues/20261223085935_resolution-regressions.md)
- [Package review](../issues/20261224162810_package-licenses-and-pressure.md) and [release rehearsal](../changelogs/20261224165903_prepare-2-0-0-release.md)
