# What Pray should own

## Participants

Andrei Makarov (@amkisko)

## Decisions

These are recommendations for maintainers. Existing RFC statuses stand.

Use one review question to select features. Given a paragraph in a project's instructions, can a maintainer explain why it is here, what was deliberately left out, what an update would change and how to recover the accepted text?

The package is the unit of distribution. The reader reviews a passage in its destination, including order, formatting, repetition and neighboring local text. A version bump alone cannot answer that reader's question.

Keep four kinds of evidence separate.

1. The manifest declares intent.
2. The lock records a resolved selection and expected output checksums.
3. Inspection can compare the current files with those expectations. Recovery also needs the original material or an available verified copy.
4. The consuming tool decides what it loads. A person evaluates the result. A successful install proves neither.

## Effects

### What the comparisons change

The following are documented workflows, not independent product tests or evidence of market demand.

- Reproduction. [Rulesync](https://rulesync.dyoshikawa.com/guide/declarative-sources.html) locks selected sources. [Vercel skills](https://github.com/vercel-labs/skills/blob/main/docs/commands.md) documents frozen sync and the limit of older entries without a commit. For Pray, prove the same lock works across implementations and that a missing pin cannot silently select a newer input.
- Inspection. GitHub CLI offers [skill preview](https://cli.github.com/manual/gh_skill_preview) and [repository identity checks](https://cli.github.com/manual/gh_skill_update) when identity is recorded. Show the selected bytes and destination before granting ownership. Keep source identity distinct from content integrity.
- Maintenance. Microsoft APM documents [machine-readable audits](https://microsoft.github.io/apm/reference/cli/audit/) and [patch export](https://microsoft.github.io/apm/reference/cli/export-patch/). A useful Pray report should take the reviewer from a finding to the exact locked fragment. A patch also needs an unambiguous original.
- Adoption. [Rulesync import](https://rulesync.dyoshikawa.com/reference/cli-commands.html), [Ruler's experimental nested rules](https://github.com/intellectronica/ruler) and [Kasetto's configuration layers](https://github.com/pivoshenko/kasetto) address existing projects and shared defaults. Test those workflows with explicit local files and ordered composition before adding inheritance.

### A line number needs a coordinate system

In a disposable [compose fixture](../../fixtures/render/compose-fragment/), I ran the checkout Ruby installer offline, moved the package directory away and prepended six local lines to `INSTRUCTIONS.md`. The [report](../../usr/reports/locked-span.rb) still identified `sample/base` export `note` by marker, reported locked lines 1-3 and left source verification at `not_checked`. Selector 2 found the locked span even though the current line was local. Selector 8, the current managed text, exited 1. This is correct for a locked-line lookup. An editor needs a current-line lookup.

### The unresolved meaning of omission

The [README](../../README.md#prayer-and-silence) describes a resolved fragment deliberately excluded from a target. [RFC 0020](../../rfcs/0020-resolve-and-lock.md) associates `silenced` with a span that has marker lines. The [TypeScript type comment](../../npmjs/pray-core/src/lockfile/types.ts) describes silencing drift. [RFC 0121](../../rfcs/0121-managed-span-adopt-if-identical.md) leaves use or removal open.

[Rust](../../crates/pray-core/src/render_span.rs), [Ruby](../../rubygems/pray-cli/lib/pray/render_managed.rb) and [TypeScript](../../npmjs/pray-core/src/render/managed-export.ts) set the flag to false on emitted spans. An omitted fragment has no lines to point at. No reviewer should infer author intent from an absent marker or use an exclusion to suppress an integrity failure.

## Next

See the [implementation and validation plan](20261217161244_pray-implementation-and-validation.md) for sequencing, acceptance cases and release evidence.

### P0. Keep existing promises

1. Preserve local text on first install and marker replacement. Refuse ambiguous ownership. Keep the cross-CLI frozen, strict and no-op checks in the [reliability queue](../issues/20261217151234_pray-reliability-and-rfc-priorities.md). The checkout covers five fixture families. Test native Windows path redirection before advancing [Experimental RFC 0033](../../rfcs/0033-provisioned-destination-safety.md).
2. Separate [package trust](../../rfcs/0050-security-and-trust.md) from [CLI release identity](../../rfcs/0124-signed-cli-release-origin.md). Require actual release, upgrade, key rotation and rollback evidence before promoting the latter from Draft. Local workflow simulations cover only part of delivery.
3. Keep the [pressure regressions](../issues/20261217151932_pray-lock-pressure.md) visible. Measure any new report against the same large graphs. A local paragraph lookup should require no registry request or new dependency resolution.

### P1. Make review possible from the destination

1. Build on [RFC 0106](../../rfcs/0106-host-language-lock-adapter.md). For a current line, locate a unique marker pair in the current file before consulting the lock. In the case above, line 2 must remain local and line 8 must identify the export. Report ambiguity or damage explicitly. Show the pin, checksums, both line ranges and drift. Reuse this evidence in CI without printing private text.
2. Resolve omission semantics with one package and two outputs. Include a fragment in A and explicitly exclude it from B. Contrast with an unrelated export, a missing required file and a locally deleted block. Only the explicit choice should count as deliberate omission. If no declaration captures that choice, narrow the documentation until a use case warrants a new target-specific record. Avoid inventing spans for absent text.
3. Preview a package before adoption and trace the resulting destination diff through update. Reuse plan and [Experimental RFC 0125](../../rfcs/0125-update-preview.md). Its version 1 ID covers manifest, prior lock, package selections and fork actions. Change only a rendered destination after review to test the boundary. Any promise to bind all destination bytes needs a separately specified check.

### P2. Require a concrete consumer

- Export a reviewable patch when the original base and mapping can be recovered. First reconcile [package](../../rfcs/0114-package-upstream.md) and [Git](../../rfcs/0123-git-path-fork-upstream.md) fork recovery. Refuse ambiguous reverse mapping. Leave submission to the author.
- Try one existing rules directory and one monorepo with explicit composition. Add an opt-in importer only for a demonstrated lossless conversion. Keep format-specific lint optional. Keep adapter and render-mode growth subject to [RFC 0034](../../rfcs/0034-unused-specified-surfaces.md).
- Exercise [Proposed RFC 0051](../../rfcs/0051-registry-authentication.md) with a private deployment. Require a concrete transport or host workflow before expanding distribution. Keep [related entries](../../rfcs/0119-related-prayers.md) advisory and [optional constraints](../../rfcs/0120-optional-dependency-referrals.md) conditional on independent selection.

### Outside the product

- A project may package written memories, workflow descriptions and tool instructions. Running agents, executing package hooks, recording chats and learning from sessions belong to the consumer.
- A maintainer can approve an explicit update or use CI to propose one. Background mutation, autonomous rewriting and implicit context selection break reviewability.
- Verify bytes, origin and local trust policy. Leave secret storage, prompt-injection protection, organizational enforcement and judgments about advice quality to their owners.
- Keep [distribution](../../rfcs/0060-distribution.md), search and signed feedback. Exclude marketplace reputation ranking and automatic dependency selection based on popularity. Avoid binding the core to one agent.
- [Rejected RFC 0115](../../rfcs/0115-local-exclusive-provision.md) rules out duplicating a project-local path into another exclusively managed local path. Local fragments and provisioned package exports remain valid.

## Source

- [Philosophy](../../README.md#philosophy) and [Stable RFC 0002, goals and non-goals](../../rfcs/0002-problem-and-positioning.md)
- [Maintainer comparison and reproduction](../reviews/20261217151233_pray-maintainer-assessment.md) and [checkout results](../issues/20261217151234_pray-reliability-and-rfc-priorities.md)
- [RFC process](../../rfcs/0001-rfc-process.md). Use existing contracts for fixes. Specify new public CLI, report or lock semantics before implementation.
