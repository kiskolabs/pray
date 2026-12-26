# Pray 2.0.0 work plan and release decision

**Hold the current candidate.** Deliver the existing contracts safely before adding features. Start with incorrect trust decisions and the release path that can publish to several destinations before discovering a local failure. The [fact check](../reviews/20261225105814_pray-2-release-and-zero-trust-fact-check.md) distinguishes the remote build, local commit and working tree.

## Participants

Andrei Makarov

## Decisions

This is a proposed sequence. Maintainers retain release authority. [A1 and A10](20261221135045_local-release-gates-and-package-discovery.md#next) already require two complete local passes with unchanged budgets. The safeguards below for feedback, policy and detached installation are additional release recommendations based on demonstrated behavior. Labels P0 and P1 indicate sequencing in this plan. No publication, compatibility exception, namespace, threshold change or feature removal is approved here.

Scope the decision to the published CLI and library promises. No new social network, agent runtime, global identity service or general event protocol is needed for the first pass. Do not equate opening an old issue with proving the defect is present. The pre-review tree contained 183 issue records and 160 Next headings, including superseded and conditional work. Use the [backlog categories](../reviews/20261221081037_backlog-review-before-1-31-0.md#next) to track deferred items.

## Effects

The [26 December timing and registry checks](20261226064441_release-timing-and-staged-crates.md#final-verification) supersede the earlier local timing and Cargo packaging results. Public registry propagation and remote CI remain separate checks.

The [local candidate review](../reviews/20261225114533_pray-2-local-release-candidate.md) supersedes the initial implementation status below. Steps 2 to 5 now have executable regression evidence for the tested source types, feedback receivers and local distribution. Publication remains on hold. Consult the review before repeating work or treating a conditional deployment requirement as satisfied.

Keep the local fixes for duplicate rows, strict evidence, the legacy lock, catalog validation, help, replay and Ruby properties. Keep their failing examples and refusal controls. Current execution evidence is in the [verification results](../reviews/20261225105814_pray-2-release-and-zero-trust-fact-check.md#reconciliation-of-verification-results). A rerun on an exact release revision remains necessary. The current archives and remote CI cannot establish that revision.

## Next

### 1. Capture the candidate and executable regressions

**P0 · release maintainer and test maintainers.** Before changing behavior, inventory tracked and new sources, the generated Ruby test list, all three package versions, lockfiles, runtime pins, release helpers and test fixtures. Distinguish unrelated local guidance changes. Use independent build directories or serialize npm builds because they replace the shared distribution directory. Use temporary homes, project copies and loopback servers. Keep real notes, accounts and credentials out of evidence.

Turn the [local observations](../reviews/20261225101515_pray-social-web-project-directory-and-workshop.md#reproduction-and-verification) and [trust probes](../reviews/20261225100446_pray-zero-trust-assessment.md#reproduction-and-limits) into repeatable tests. Keep the tests with the existing cross-client checks. Require the exact refusal class, destination, observed request count, visible diagnostic and before/after state where applicable. Exercise successful recovery as well as refusal. Preserve the observed failure before implementing each fix.

Start steps 2 through 5 independently once each has its controls. Profile the baseline in step 6 before changing hot paths. Collect final measurements only after the integrated candidate stabilizes.

### 2. Enforce the consumer’s trust decision

**P0 · resolver and trust maintainers.** Define the rule by source kind and operation. Bind approved keys independently of the catalog, with source and package scope. Expose the selected rule. Require a verified publisher before accepting fresh, cached or vendored material when configured. Refuse a required rule that a client cannot enforce. Keep default compatibility and a deliberate local path workflow visible. Explain that `--strict` alone does not require signatures.

Pass the [client matrix](20261225101200_zero-trust-policy-and-distribution.md#client-policy) in all three languages. Include the default unsigned control, valid approved key, unapproved key, legacy digest, changed policy after cache fill, source denial and offline revocation against the available policy. Tightening policy must affect verification and frozen reuse without rewriting the project. Separate Git commit verification, transport authentication and package signing.

### 3. Prevent unintended feedback and restore interoperability

**P0 · CLI and server maintainers.** Fix the TypeScript destination and decision checks first. Require one subject, one decision and a visible recipient. Preserve the draft on error. Use the correct Ruby reader for installed locks. Agree on a shared request and error contract, including what happens when the receiver cannot accept feedback. Make display policy visible before transmission and keep received notes private until deliberately shared. Describe the existing digest accurately. Do not imply authenticated feedback.

Run the [feedback acceptance cases](20261225102443_pray-feedback-handoff-and-corrections.md#feedback) against real local receivers. Require zero POSTs on refusal. Confirm each supported pair records one interpretable decision for the selected edition and passage. Verify that changing source order cannot redirect a message. Report an uncertain result after a lost response and prohibit blind retries. If a pair cannot be supported for 2.0, explicitly decide the reduced contract and fail safely before sending. Silent fallback fails the gate.

### 4. Make a copied project recoverable

**P0 for the advertised offline mode · storage maintainers.** Establish the durable artifacts needed to reconstruct an approved selection. A local cache can disappear. A retained vendor copy needs enough metadata to verify the package, identify its origin and inspect its license. Keep user-owned drafts, policy secrets and recovery state outside the portable set. Explain the effect of `clean`.

Pass the [detached transfer matrix](20261225102443_pray-feedback-handoff-and-corrections.md#portable-directory) for every advertised combination using the original approved lock. Empty the receiving cache and remove access to the original catalog. Frozen install, strict verification and license inspection must agree. Keep the source-backed directory transfer and complete catalog rebuild as positive controls. Missing or altered evidence must fail without rewriting the lock. Until this passes, retain an independent source archive and document the limitation.

### 5. Fix the release sequence and CI evidence

**P0 · distribution and CI maintainers.** Select an owned registry namespace and document migration of the existing bare package, consumers, metadata and archive references. A fixture name grants no namespace rights. Preserve published history and signatures. Keep bare local path names usable. Confirm the new name through publish, search, install, license inspection and strict verification in a disposable distribution for all clients.

Bind the publisher to the reviewed build and verify its version and provenance. Before any external write, run actual strict package and publish preflight plus the disposable catalog round trip. A script that prints commands cannot establish these outcomes. Test a stale PATH binary, wrong version, missing artifact, invalid identity and failed later destination. All preflight failures must precede any registry write. Keep [distribution orchestration](../../scripts/release/all.sh) and the [helper](../../scripts/release/distribution.sh) under release tests.

Investigate the Rust failure with child status, captured startup diagnostics and evidence that the responding listener belongs to the test process. Compare parallel and serial execution on the failing platform. Prefer reserving the endpoint until ownership transfers or reporting the bound port from the spawned listener if a race is demonstrated. Do not use a longer sleep as proof. Retain the Ruby mutation smoke and the two [issue 77 controls](20261216111716_frozen-install-lock-layout.md). Confirm the named CI workflow and each required job on the exact candidate. Keep skipped downstream jobs visible.

### 6. Meet the measured budgets

**P0 · performance maintainers.** Reproduce the [eleven shared time overruns](../reviews/20261225105814_pray-2-release-and-zero-trust-fact-check.md#timing-and-size) on a controlled runner with an unmodified comparison revision. Start with ten-package elapsed time and CPU. Attribute cost to repeated resolution, file access, parsing or another measured stage before changing it. Separate startup, warmed operations, CPU, peak process memory and shipped size. Retain the one-package and 100-package observations. No ceiling is configured at 100 packages.

Use the current meter self-test, fixture, output digests and limits. For a pressure optimization episode, run at least ten change and proof cycles at the stressed load. Reject changes that weaken checks, alter outputs or increase resource use beyond budget. If the control also fails, investigate workload and environment before attributing a regression. Consider recalibration only in a separate reviewed comparison.

Require two complete passing runs of `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` and all five `make size-check` limits on the same source. Recheck the gem and npm file count after each packaging change. Keep performance results separate from functional results.

### 7. Make the release decision

**P0 · release maintainer.** Recheck the approved diff, versions and included files. Run the following sequentially on an isolated candidate with its declared tools. Repeat the affected checks after any correction.

```sh
cargo fmt --all -- --check
cargo clippy --workspace --all-targets --all-features --locked -- -D warnings
make loc-check rfc-ids
make test-rs test-rb test-ts test-release
make -C rubygems/pray-cli mutate
make formal-check model-check
cargo test --release --locked -p pray-core --lib shared_dependency_four_parents -- --ignored --nocapture
make release-dry-run
```

Also run the new policy, transfer, feedback and distribution controls, the [remaining ignored tests and lint commands](20261225095057_pray-2-refinement-and-replay.md#local-validation), installed-artifact checks and step 6. Preserve counterexamples and scope limits. Inspect packaged licenses, frozen locks and cross-client results. Verify matching Linux and Windows evidence for advertised platform guarantees. Verify the configured issuer and hashes for any direct signed binary offering under [draft RFC 0124](../../rfcs/0124-signed-cli-release-origin.md).

Record one revision, its checks, artifacts, digests and any limitations before seeking publication authorization. If a surface has already changed when a later step fails, stop and inventory remote versions, digests and tags. Reconcile what was accepted before resuming. Never assume a rerun is safe based only on version names. Do not retag or replace published bytes as a recovery shortcut. After a compatible release, separately review the [older consumer repair](20261221165130_legacy-ruby-lock-missing-source.md#next).

### Conditional gates and later work

- **Before exposing writes or using a mirror as a verifier**, enforce per-resource write authorization, including behind a proxy, and independent validation of every imported version. Retain an explicit read-only deployment. See the [service and mirror controls](20261225101200_zero-trust-policy-and-distribution.md#registry-writes). These become P0 if such deployments are part of the promised release.
- **Before claiming complete redistribution evidence**, bind relied-on prayspec declarations to the approved material, distinguish declared authors from publishers, label withdrawn editions, and retain correction references. Until then, review the actual documents and disclose the limits of [experimental RFC 0129](../../rfcs/0129-package-licenses.md). Escalate any unbound field used to authorize an operation.
- **2.0.1 candidates** include consumer diagnostics, updated examples, acknowledgment recovery, search visibility, low-risk dependency maintenance and more interruption, disk exhaustion and Windows coverage. Move demonstrated data loss or a material dependency defect back to P0.
- **2.1 or a separate RFC decision** can address durable change sequences, verified catalog freshness, persistent correction and receipt identities, canonical render evidence and stronger refinement across interruption points. Treat protocol and compatibility effects individually. Do not promise lossless delivery from a time filter.
- **Human validation** remains open. Use the [handoff exercise](20261225102443_pray-feedback-handoff-and-corrections.md#review-and-continuity) to observe whether a second person can identify an edition, preserve a disagreement, see the recipient and decline publication without private help.

## Source

The [fact check](../reviews/20261225105814_pray-2-release-and-zero-trust-fact-check.md) links the GitHub evidence, runnable checks and prior reviews. [Release conventions](../releasing.md) and [release scripts](../../scripts/release/README.md) describe the existing process. This note records proposed work and grants no authority to commit, tag or publish.
