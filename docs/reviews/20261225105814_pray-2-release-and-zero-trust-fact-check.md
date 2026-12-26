# Pray 2.0.0 release and zero trust fact check

**Hold 2.0.0.** The current tree fixes several earlier failures. It still accepts some inputs against explicit publisher policy, sends some feedback to the wrong destination and cannot reproduce the advertised offline transfer. The default distribution step would encounter an incompatible catalog and an unpinned executable. Both new performance runs failed. No successful CI run covers this candidate.

## Participants

Andrei Makarov

## Decisions

Assess the working tree on 25 December 2026 UTC. Keep the three states distinct when reading earlier reports.

- The remote `main` revision was `9f23bc1`. The latest run of the workflow named CI was [51326956986](https://github.com/kiskolabs/pray/actions/runs/51326956986), dated 23 December. Two more recent dependency jobs on that SHA succeeded.
- Local `main` was one commit ahead at `0423091`. Before creating these notes, `git status --short` returned 66 entries, including untracked directories. The index had no staged diff. Both local and GitHub tag checks returned no exact `v2.0.0`. The earlier clean-tree description is outdated.
- The current checks include unstaged changes and new files. A build from `0423091` alone omits corrections. The [first verification review](20261225091133_formal-verification-of-pray-2.md) describes the earlier failures. The [correction record](../issues/20261225095057_pray-2-refinement-and-replay.md) and the results below establish the later state.

Treat [NIST SP 800-207 §2.1](https://nvlpubs.nist.gov/nistpubs/SpecialPublications/NIST.SP.800-207.pdf) as a reference for explicit decisions about an actor, a resource and an operation. The assessment covers Pray’s own decisions. Enterprise identities, device posture, deployed proxies and downstream agent permissions need evidence from their operators. The [work plan](../issues/20261225110320_pray-2-release-work-plan.md) separates proposed release conditions from existing gates.

## Effects

### Trust boundaries

**Partial alignment.** Pray is strongest at checking whether material still matches a previously approved input. The first approval, permission to act on a resource and freshness after replication are weaker. The following judgments apply to the observed configurations. There is no percentage score or enterprise certification.

1. **Package integrity and local ownership, supported within scope.** The [registry paths](20261225100446_pray-zero-trust-assessment.md#client-policy) check archive and declared tree identities. Strict verification now refuses conflicting owners and unsupported evidence. All clients preserved a competing managed edit and refused a changed source after plan approval. An approved lock, independent trust policy and trustworthy verifier remain starting assumptions. Managed spans permit normalization. A successful strict check does not attest every declaration or authorize the instructions to use tools.
2. **Publisher authority, inconsistent.** Repeated the unsigned local catalog experiment on fresh install, strict verification and frozen offline reuse after changing policy. Default settings succeeded in all clients. With required signatures or a nonempty publisher allowlist, Rust and TypeScript refused with exit 3. Ruby succeeded even though its policy reader selected the signing requirement. With `allow = false`, only TypeScript refused this local source. [RFC 0060 §29.6](../../rfcs/0060-distribution.md#296-client-git-source-trust-policy) leaves scope to clarify. The test does not establish a universal remote failure. A valid signature still needs an independently authorized identity, as in [SLSA v1.2 verification steps 1 and 2](https://slsa.dev/spec/v1.2/verifying-artifacts).
3. **Replication and freshness, incomplete.** The [import paths](20261225100446_pray-zero-trust-assessment.md#peer-import) differ on tree recomputation, signature checks and which advertised versions were examined. The repeated HTTP replay test verifies index selection. It cannot certify acceptance into durable mirror storage. [TUF §5](https://theupdateframework.github.io/specification/latest/) provides a design reference for version and expiry checks on new metadata.
4. **Write authority, deployment dependent.** [Rust](../../crates/pray-core/src/push_auth.rs) can permit writes on a loopback listener without a publisher identity under its default open-local conditions. [TypeScript](../../npmjs/pray-core/src/serve/index.ts) gates PUT by bind address. Ruby has a feedback POST but no matching package PUT. [NIST](https://csrc.nist.gov/pubs/sp/800/207/final) rejects location alone as proof of trust. Actual public write access through a proxy remains unverified.
5. **Feedback consent and privacy, failed controls.** Repeated the [two-path and three-server tests](20261225101515_pray-social-web-project-directory-and-workshop.md#1-answering-the-right-person). TypeScript routed by first registry and sent acceptance for absent or conflicting flags. Ruby stopped at its lock reader. Rust and TypeScript omitted a selected span identifier. Three of nine pairs appended a row. Only Rust displayed the synthetic note on the tested package page. A stored row does not establish sender identity. The current unkeyed digest cannot support an authenticated feedback claim. Two local paths are evidence of misrouting, without evidence of a real cross-host disclosure.

### Which release findings still apply?

**CI and regressions.** GitHub’s [Ruby job](https://github.com/kiskolabs/pray/actions/runs/51326956986/job/158564160282) killed six mutations and missed three. The changed [constraint properties](../../rubygems/pray-cli/spec/property_constraint_checks.rb) now kill all nine in `make -C rubygems/pray-cli mutate`. This is coverage of that smoke suite. The [Rust job](https://github.com/kiskolabs/pray/actions/runs/51326956986/job/158564160359) logged connection refusal at [network_failure.rs](../../crates/pray-cli/tests/network_failure.rs#L146-L154). The local sandbox first denied port binding. With loopback permitted, `cargo test --offline --locked -p pray-cli --test network_failure` passed five tests. [Port selection releases the listener](../../crates/pray-cli/tests/install_network_support.rs#L145-L160) and the readiness check observes a TCP connection. This is a plausible race to investigate. The CI log cannot establish its precise cause.

[Issue 77](https://github.com/kiskolabs/pray/issues/77) was the sole open GitHub issue. Both cases in `cargo test --offline --locked -p pray-cli --test install_lock_layout` passed. The [layout correction](../issues/20261216111716_frozen-install-lock-layout.md) covers the reported case. The vendor transfer below is a separate failure. GitHub also confirmed [PR 86](https://github.com/kiskolabs/pray/pull/86) merged and [82](https://github.com/kiskolabs/pray/pull/82) and [83](https://github.com/kiskolabs/pray/pull/83) closed. The [older dependency queue](../issues/20261223135239_cargo-npm-ruby-dependency-audit.md#next) needs a current version check before selecting further upgrades.

**Release path.** [Makefile](../../Makefile#L141-L180) adds `--root ./prayers` to `release-all`. The ordinary dry run omits it. [Orchestration](../../scripts/release/all.sh#L166-L202) runs language registries before distribution. A later refusal can leave a partial release. `scripts/release/all.sh --only distribution --dry-run` skipped the step. Adding `--root ./prayers` selected `pray 1.27.0` from PATH. Setting `PRAY="$PWD/target/release/pray"` selected 2.0.0. [The helper](../../scripts/release/distribution.sh#L67-L110) prints the version without enforcing it and only prints the package and publish commands in dry-run mode.

`target/release/pray search prayer-publisher --root ./prayers` returned 4 against the [existing index](../../prayers/v1/index.json). Strict publish preflight in a disposable path-only project refused the current bare name with 4 and accepted the test name `sample/prayer-publisher` without writing either catalog. Normal local path use can retain a bare name. No production namespace was selected. `make test-release` passed 28 examples. The [earlier rehearsal](../changelogs/20261224165903_prepare-2-0-0-release.md) predates the changes. Its dependent crate fallback is a weaker check than installing the exact published dependency chain.

### Timing and size

`ruby scripts/pressure-bench.rb --self-test` passed. Two runs of `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` returned 2. At 10 packages the elapsed medians in milliseconds were 39.15 and 38.22 for Rust against 13, 127.65 and 125.05 for Ruby against 84, and 83.48 and 83.24 for Node against 42.

- Both runs exceeded six elapsed limits plus five CPU limits. The first also exceeded Node CPU at one package and Rust resolution p95 at ten. Totals were **13 and 11**. All configured memory limits passed. The 100-package observation has no configured ceiling.
- Recomputing medians against [unchanged limits](../../scripts/pressure-ceilings.json) confirmed 12 and 11 failures in the 24 December three-sample files, then 14 in the earlier [five-sample run](../issues/20261225095057_pray-2-refinement-and-replay.md#release-boundary). I could not substantiate the specific claim of 12 with five samples from these files. All five saved runs shared the same eleven overruns and output digests. Each sample used five warmups and 50 measured iterations. These figures do not isolate a regression, network cost or runner effect.
- `make size-check` passed all five limits. Measured values and ceilings were 9,290,080 / 9,500,000 bytes for the Rust binary, 145,408 / 147,456 for the gem, 159,666 / 163,840 for packed npm core, 485,263 / 700,000 unpacked, and 399 / 400 entries. One more entry fits. Further growth needs review.

### Reconciliation of verification results

The tree contains 41 numbered RFCs excluding the template. Header counts are 15 stable, 20 experimental, three proposed, two draft and one rejected. The earlier inventory is a coverage map. It does not imply 41 implemented standards.

After `cargo build --offline --locked -p pray-cli` and `npm --prefix npmjs/pray-cli run build`, run `ruby usr/scripts/verification/NAME.rb` for each listed driver.

- `prove` now discharged 43 obligations, up from 38. Six counterexamples remain intentional negative controls. The [model scope](../formal-verification.md) limits what follows from them.
- `observations` refused duplicate package rows in both orders and identical repeats with exit 2. Changed owner, export or source checksum returned 6 in strict mode. Unsupported verification records, render digests and annotation provenance returned 8. This is explicit refusal, with no verifier for those optional claims. An unlisted path prayspec license edit still passed and changed inspection output. All three writers refused the invalid catalog identity and round-tripped the namespaced control.
- `legacy` passed all three clients. Ordinary offline install repairs the captured Ruby 1.27.0 path-only lock and preserves content. Frozen and locked modes intentionally refuse incomplete input. The [external project](../issues/20261221165130_legacy-ruby-lock-missing-source.md) still needs a compatible release and its own migration.
- `surface` passed 36 help entries per client, the global path and unknown verb controls, and 144 export cases. Shared help can still omit important information about feedback.
- `replay` passed all three local HTTP handlers. [RFC 0104](../../rfcs/0104-federation-transports.md#index-replay) keeps `since` exclusive and adds inclusive `replay_from`. The full-index clients do not consume a durable event log. Backdated changes, withdrawals and corrections still need reconciliation.

`cargo test --offline --release --locked -p pray-core --lib shared_dependency_four_parents -- --ignored --nocapture` repeated four blocks of 262,144 assignments. Each found 38,032 feasible assignments and missed zero. Total feasible was 152,128 of 1,048,576, with at most 112 lookups. The [test family](../../crates/pray-core/src/resolve_catalogs.rs#L39-L50) fixes the number of parents and releases.

The [earlier complete runs](20261225101515_pray-social-web-project-directory-and-workshop.md#reproduction-and-verification) passed `make formal-check`, `make model-check`, `make test-rs`, `make test-rb` and `make test-ts`. The comparison count checks out as `3 × (8,397 + 15,825 + 864 × 6) = 88,218`. The prior logs also record 324 frozen transitions, 66 concrete install checks and 162 recovery checks. These are separate domains. This pass repeated the focused drivers above and inspected the full-run logs. It did not repeat all five suites.

### Transfer, review and delivery

The [handoff review](20261225101515_pray-social-web-project-directory-and-workshop.md) recorded nine successful path handoffs and nine successful example and client pairs. The evidence supports continued local work. Actual collaboration, comprehension and accessibility require human observation.

Repeated the detached transfer, edit, feedback and visibility controls. All nine original-lock vendor transfers still failed frozen install. Refreshing the lock with the source available changed the outcome. Detached Rust and Ruby license checks then passed while install failed. TypeScript installed but license inspection failed. All clients retained competing managed edits and rejected stale approvals when the source changed. They omitted the declared author from the tested license output and gave identical search output for missing metadata and a yanked-only record.

When the local receiver retained a complete submission but closed before replying, Rust and TypeScript each sent one POST, reported failure and left no changed local file in the test roots. No duplicate or external delivery was observed. This test separates an ambiguous outcome from a connection refusal.

## Next

Follow the [ordered work plan](../issues/20261225110320_pray-2-release-work-plan.md#next). Keep conditional assurances explicit until their individual checks pass.

## Source

The local records and external links above are the evidence for the conclusions. GitHub reads covered the latest CI run on `main`, its failed jobs, branch SHA, matching tag refs, open issues and the named pull requests. The review did not start remote CI, update a consumer, change a dependency, publish an artifact or set a tag.
