# Fact-check: Pray 1.31 and a lock that omits empty source

Scope: consumer note from `amkisko/prayers` at `55effa6` on 2026-12-21, titled "Pray 1.31 rejects a lockfile that omits the empty source collection". Coverage: that note, the prayers `Prayfile` and `Prayfile.lock`, published Pray 1.27.0, 1.30.0 and 1.31.0 CLIs, RFC 0020, the lock schema, and the README repair paragraph. Gaps: TypeScript 1.31.0 was not installed. npm `pray-cli` 1.31.0 publication time was read, not executed against this lock.

## Participants

Andrei Makarov (@amkisko)

## Decisions

The consumer symptom is real. The lock is a compatibility defect. The note overstates 1.31.0 as the first rejecting release and leaves the writing CLI unnamed.

Keep the product contract: required collections must be present, including empty arrays. Do not treat a missing `source` field as a silent default in the frozen reader. Repair an incomplete older Ruby lock from known project state, and keep the existing compose target owned while that repair runs.

Until that repair ships, the README path remains the operator procedure: restore only collections known to be empty, then run the rewriting CLI. A later `verify` must use a CLI whose manifest hash matches the rewritten lock.

The hash mismatch after rewrite is a separate finding. Record it with this episode. Do not fold it into the missing-collection repair.

## Effects

The prayers lock records `generated_by = "pray 1.27.0"` and `manifest_hash = "sha256:c9407d70367c9d21a6c23f55c0efdcae4452cf8528bd5bfbeb3c35d3416b540b"`. It has `[[package]]`, `[[target]]`, `[[managed_span]]` and `[[provisioned]]` records. It has no `source = []` line and no `[[source]]` table. The prayers `Prayfile` declares path packages only.

That hash matches the Ruby 1.27.0 manifest hash for the same `Prayfile`. The Ruby 1.31.0 hash is `sha256:91b2b977fdbced3820fd1d1c8337439230358868c13f8debeaf021db8134687f`. After a Rust rewrite the lock hash is `sha256:74e3fb4f37dc47a225597c29d577f4495e63895a2510e140ec4919f269008ce3`. Ruby 1.27.0 omits an empty `source` collection. The Rust serializer writes `source = []`. The lock was written by the Ruby CLI.

Observed on isolated copies with `PRAY_OFFLINE=1` and `PRAY_NO_VERSION_CHECK=1`:

- Ruby 1.27.0 `outdated`, `plan`, `verify`, `drift` and `drift --semantic` exited 0. `outdated` reported that all packages were up to date.
- Rust 1.27.0, 1.30.0 and 1.31.0 `verify` exited 2 with `missing field source`.
- Ruby 1.31.0 `verify`, `plan` and `install --offline` exited 2 with `source must be an array of tables`.
- Rust 1.31.0 `plan`, `drift`, `outdated`, `update --dry-run`, `list`, `explain`, `tree`, `analyze --format counts` and `install --offline` exited 2 with `missing field source`.
- Rust 1.30.0 `plan` and `outdated` treated the unreadable lock as absent, then exited 5 with `Refusing to replace existing AGENTS.md`.
- After `source = []` was inserted, Rust 1.31.0 parsed the lock. `verify` then exited 6 with `Prayfile changed since Prayfile.lock was generated`. `install --offline` rewrote the lock to `generated_by = "pray 1.31.0"` and `source = []`, updated `AGENTS.md`, and kept the file at 16337 bytes.
- Deleting the lock and running Rust 1.31.0 or Ruby 1.31.0 `install --offline` exited 5 with the same `AGENTS.md` refusal.
- After the Rust 1.31.0 rewrite, Ruby 1.27.0 `verify` and `drift` exited 6 with the Prayfile-changed message. `Prayfile` bytes were unchanged. Rust 1.27.0 `verify` on that rewritten lock exited 0.
- After a Rust 1.27.0 rewrite of the same tree, Ruby 1.27.0 `verify` also exited 6. Rust 1.27.0 `verify` exited 0.

Rust 1.27.0 resolve ignores a lock parse error. Rust 1.30.0 ignores parse errors other than integrity errors. Rust 1.31.0 resolve returns the parse error. That fail-closed change landed in the 1.31.0 release commit.

Public records checked on 2026-12-21: Pray changelog 1.30.0 says the Ruby CLI writes required empty lock collections. Changelog 1.31.0 is dated 2026-12-20. crates.io published `pray-cli` 1.31.0 at 2026-12-21T14:13:45Z. The docs.rs `pray-core` 1.31.0 `Lockfile` requires `source: Vec<LockSource>` with no field-level serde default. RFC 0020 requires every collection, including empty arrays, and requires explicit repair of an incomplete lock before frozen use. README already documents the hand repair for an older Ruby lock that omitted empty collections.

Publication-blocking errors in the consumer note:

- The title and symptom attribute the rejection to Pray 1.31.0. Rust 1.27.0 and 1.30.0 already reject this lock.
- "Pray 1.27.0 still reads the same lock" is true for the Ruby 1.27.0 CLI. It is false for the Rust 1.27.0 CLI.
- The note does not name the writing implementation. The hash and omitted collection identify Ruby 1.27.0.
- After rewrite, the exit 6 message reports a Prayfile change. The observed cause is a manifest-hash mismatch across CLIs. `Prayfile` did not change.
- The interim instruction to rewrite the lock with 1.31.0 omits the required `source = []` repair. Rust 1.31.0 `install --offline` on the original lock exits 2.

Supported observations: lock shape, path-only packages, Ruby 1.27.0 clean inspect commands, Rust 1.31.0 parse failures, lockless install refusal, rewrite after the hand repair, changelog dates, crates.io date, and the docs.rs parser shape.

This is a bug. Ruby Pray 1.27.0 wrote a lock that later complete readers refuse. Pray 1.31.0 then made that parse failure stop resolve. The documented repair is a hand edit of a machine-authored lock. Lockless install cannot recover the existing compose target. RFC 0020 and the earlier reliability decision already require repair from known project state.

## Next

Track the repair and the hash-mismatch finding in [legacy Ruby lock missing source](../issues/20261221165130_legacy-ruby-lock-missing-source.md).

Correct the consumer note in `amkisko/prayers` before that repository treats the original wording as settled. Name the Ruby writer, the older Rust readers, the hand-repair prerequisite, and the hash mismatch.

## Source

- Consumer note: `amkisko/prayers` `docs/dependencies/20261221163751_pray-1-31-lockfile-missing-source.md`
- Consumer review: `amkisko/prayers` `docs/reviews/20261221163751_pray-1-31-applicable-updates.md`
- [RFC 0020](../../rfcs/0020-resolve-and-lock.md)
- [Lock schema](../../schema/lockfile.schema.json)
- [README repair paragraph](../../README.md#adopt-an-existing-instruction-file)
- [Maintainer assessment of Ruby empty collections](20261217151233_pray-maintainer-assessment.md)
- [Reliability decision to restore missing collections](../issues/20261217151234_pray-reliability-and-rfc-priorities.md)
- [Lockfile contract work that made parse failure stop resolve](../issues/20261221072159_lockfile-contract-and-pressure.md)
- Pray changelog: https://github.com/kiskolabs/pray/blob/main/CHANGELOG.md
- Pray-core 1.31.0 lockfile parser: https://docs.rs/pray-core/1.31.0/src/pray_core/lockfile.rs.html
- crates.io `pray-cli` 1.31.0: https://crates.io/crates/pray-cli/1.31.0
