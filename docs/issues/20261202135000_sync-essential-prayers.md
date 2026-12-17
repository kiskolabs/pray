# Sync essential prayers from amkisko/prayers

## Participants

- Andrei Makarov (@amkisko)

## Decisions

Align this repository's Prayfile with the amkisko/prayers consumer
example for a dual Rust and Ruby tree that ships byte-bearing artifacts
and keeps a rebuildable cache.

Compose efficiency-priorities, durable-cache, planned-release, and
io-simulation. Tree docs-conventions under usr/templates. Tree the
skill exports that the catalog example lists for preferred-stack,
planned-release, durable-cache, engineering companions
(api-contract-migration, operational-signal-intake, public-surface-recon,
agent-artifact, agent-discovery, derivation-audit, agent-run-supervision,
security-audit), and bump pressure-benchmarking to ~> 1.2.

Keep both rust-conventions and ruby-conventions. Omit background-jobs
(no worker surface), getting-started (README material), and the unused
language packs.

Raise existing constraint floors to match the catalog tip majors and
minors so pray update can take current published versions.

## Effects

Prayfile rewritten. Source amkisko revision moved to
ec943695fde7927f9250fea0506c5b0974f46096. Install resolved 43 packages
plus path prayer-publisher. New and upgraded packages rendered into
AGENTS.md, .agents/skills/, and usr/templates/note/.

Observed: `./target/release/pray update` (1.26.3) then
`./target/debug/pray install` (1.27.0). Lockfile generated_by is
pray 1.27.0.

AGENTS.md is 42688 bytes after compose. The amkisko/prayers compose
budget asks for under 16 KiB. That overshoot was already present before
this sync and is larger now.

Commit `ee6b0b7` included the sync in 1.27.0. The composed file still measured
42,688 bytes on 2026-12-16.

## Next

- Decide whether to trim always-on AGENTS.md fragments toward the 16 KiB
  compose budget, or accept the overshoot for this dual-language tree.
- Confirm whether "some dependencies" also meant Cargo, npm, or RubyGems
  pins beyond the prayer constraint bumps already done.

## Source

- amkisko/prayers README consumer example
- Prayfile
- Prayfile.lock
- docs/issues/20261202133000_prepare-1-27-0-release.md
