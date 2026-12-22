# Repair a legacy Ruby lock that omitted empty source

## Participants

Andrei Makarov (@amkisko)

## Decisions

Treat a prayers-style lock written by Ruby Pray 1.27.0 as an incomplete lock under RFC 0020. Required collections must be present, including empty arrays.

Keep complete readers fail-closed on a missing `source` field. Repair the incomplete lock from known project state during install. Keep the existing compose target owned while that repair runs. Do not require the operator to hand-edit `Prayfile.lock`.

Leave the Ruby and Rust manifest-hash mismatch as a separate decision. A `verify` message that says `Prayfile` changed must not be the only report when the recipe bytes stayed the same and only the CLI hash changed.

Do not raise a consumer Makefile Pray minimum until a CLI can rewrite the legacy lock without a hand edit, or until the operator has completed the current README repair and reviewed the destination diff.

## Effects

The [fact-check](../reviews/20261221165130_pray-1-31-lockfile-missing-source-fact-check.md) reproduced the consumer failure on `amkisko/prayers` at `55effa6`.

Ruby 1.27.0 reads the current lock and reports a clean plan, verify and drift. Rust 1.27.0, Rust 1.30.0, Rust 1.31.0 and Ruby 1.31.0 refuse the same lock. Rust reports `missing field source`. Ruby 1.31.0 reports `source must be an array of tables`.

Rust 1.31.0 resolve now returns that parse error. Older Rust resolve ignored the parse error, then treated the existing `AGENTS.md` as unmanaged. Deleting the lock and running 1.31.0 `install --offline` still exits 5 with `Refusing to replace existing AGENTS.md`.

README already tells the operator to restore `source = []` by hand. After that edit, 1.31.0 can parse the lock. `verify` still exits 6 until install rewrites the manifest hash. The rewrite also updates `AGENTS.md`.

The reliability work on 2026-12-17 required restoring missing collections only from known project state. The current CLI does not perform that repair, because parse fails first.

## Next

- Add a regression fixture for a Ruby 1.27.0 path-only lock that omits `source`. Reproduce the current parse failure on Rust 1.31.0 and Ruby 1.31.0 before changing the reader.
- Implement install-time repair that writes only collections known to be empty from the accepted project. Keep package pins. Keep the existing compose target owned. Refuse repair when a missing collection is not known to be empty.
- After repair, run `plan`, `verify`, `drift` and frozen install on all three clients. Require the destination diff to be reviewable. Preserve equivalent lock bytes on a later no-op install.
- Decide the operator report when two CLIs compute different manifest hashes for an unchanged `Prayfile`. Keep the current exit 6 until that decision.
- After a compatible release, rewrite the prayers lock with that CLI and review the `AGENTS.md` diff before commit.

## Source

- [Fact-check of the prayers consumer note](../reviews/20261221165130_pray-1-31-lockfile-missing-source-fact-check.md)
- [RFC 0020](../../rfcs/0020-resolve-and-lock.md)
- [README repair paragraph](../../README.md#adopt-an-existing-instruction-file)
- [Reliability decision](20261217151234_pray-reliability-and-rfc-priorities.md)
- [Lockfile contract and fail-closed parse](20261221072159_lockfile-contract-and-pressure.md)
- Consumer lock and recipe: `amkisko/prayers` `Prayfile.lock` and `Prayfile` at `55effa6`
