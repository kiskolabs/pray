# Feedback, portable projects and visible corrections

## Participants

Andrei Makarov

## Decisions

Track the gaps found in the [alignment review](../reviews/20261225101515_pray-social-web-project-directory-and-workshop.md). Priorities are recommendations for maintainers. Changes to package identity, the feedback protocol or lock semantics need an explicit contract decision. Keep publication, private review and public display independently controllable.

## Effects

The [2.0.0 candidate](../reviews/20261225114533_pray-2-local-release-candidate.md#regressions-and-corrections) addresses the local feedback and filesystem registry transfer cases below. Retain the follow-ups for durable acknowledgments, correction history, attribution, remote sources and user review.

The [baseline and reproduction](../reviews/20261225101515_pray-social-web-project-directory-and-workshop.md#reproduction-and-verification) cover local commands, copied directories and isolated HTTP services. The tests distinguish a successful command from what the next reader can recover. This issue records proposed changes. The implementation is unchanged.

## Next

### Feedback

**P0 · prevent unintended submissions.** First change the [TypeScript command](../../npmjs/pray-cli/src/cli/commands/distribution.ts) and [sender](../../npmjs/pray-core/src/confess/index.ts). Require one package or span, one explicit decision and one unambiguous destination. Resolve the actual package source and compare it with the locked identity. Refuse mismatched versions and stale or ambiguous targets. Keep explicit overrides visible. Preserve the private draft on refusal.

- Declare two test sources and install from the second. Reorder them. Both package and span submissions must reach only the named source. Test a deliberate override separately. Missing and contradictory decisions, stale spans and unresolved destinations must produce a clear diagnostic and **zero POSTs**.
- Show a preview before submission with the destination, exact edition, passage if selected, decision, identity fields, note and potential audience. Provide a way to inspect it without sending. Keep raw notes out of shell history and routine logs. A person should be able to cancel, correct the draft and submit once.
- Show what the receiver declares about storage and display. Where visibility is unknown, say so. A stored note should require a separate decision before public display. Test that pending, withheld and withdrawn notes stay out of public HTML, search results and replicated public data. Keep detailed diagnostic reports private.

**P0 · restore the supported round trip.** Use the [Ruby lock reader](../../rubygems/pray-cli/lib/pray/lockfile.rb) from the installed-project path. Define one interoperable submission schema and response. Require matching package, edition and decision. Distinguish a claim from a verified identity. Link any authenticated mode to the [publisher and feedback work](20261225101200_zero-trust-policy-and-distribution.md#feedback-claims).

- Exercise the three senders against the three receivers with installed locks. For supported pairs, require exactly one validated row with the selected status and subject. Unsupported receivers should explicitly advertise their capability and the client should report it before transmitting a note. Verify incompatible requests return a client error without appending data.
- Choose two spans from the same package in one lock. Require two distinguishable references to the edition and selected passage without transmitting the surrounding file. Verify that a lock reference identifies the actual lock.
- Keep the existing no-lock Ruby case. Add a locked case and a refusal that leaves the project unchanged. A CLI success and a line count alone do not establish that the receiver can interpret a decision.

### Portable directory

**P0 for documented air-gapped use.** Make the exported files match the [storage guide](../../README.md#package-storage-modes). Until then, document which catalog files remain necessary. Tell the operator about the effect of `clean` on retained vendor copies. Keep recovery journals and personal drafts out of the handoff.

- Define a complete offline bundle preserving approved identity, attribution documents, content, receipts and the minimum metadata required for policy checks. Preserve the source identity across a cache-to-vendor move. Report missing evidence by name. Never relax publisher checks to make the transfer succeed.
- For each writer and reader, move the bundle to a new directory and empty home, with no source catalog, network or old cache. Require frozen install, strict verification and license inspection to pass with identical locked content and no rewrites. Exercise required policy using a separately provisioned trust root. Missing evidence, changed bytes and disallowed publishers must fail without repair.
- Keep the already passing path-package transfer and the complete-catalog rebuild as controls. Inspect unlisted drafts and local recovery state for exclusion.

### Credit and correction

**P1 · make each edition traceable.** Surface declared authors in `license`, even when copyright is also available. Keep author, copyright holder, publisher and signing key separate. From a managed passage, let a reader find the package, exact edition, export, upstream, changes and terms offline. Retain the [destination report's](../../usr/reports/locked-span.rb) distinction between attribution and source verification. Show when a declaration lacks an independent binding.

- Show distinct states for an indexed name with unavailable metadata, a withdrawn last release, an available edition and a failed lookup. Preserve the search query. On the package page label the withdrawn version beside its link. Check that the release and its withdrawal cannot be mistaken for a deletion or a prohibition on local inspection.
- Make replacement of a published edition explicit. Compare rejecting changed bytes under an existing version with preserving independently addressable revisions. Either choice needs an [RFC 0061](../../rfcs/0061-publish-version-preservation.md) decision. Require a previous reference, a stable replacement reference and a dated reason. Verify that an unchanged republish preserves both references and the yank state.
- Start with a link to the precise edition and an optional link to a correction. Give readers an exportable way to follow changes from their chosen sources. If a feed is added, distinguish last successful refresh, gaps and withdrawn material. [RFC 5005 §3](https://www.rfc-editor.org/rfc/rfc5005.html#section-3) explains the limits of paged feeds. Recover a missed interval before claiming completeness.

### Review and continuity

**P1 · show exactly what someone is approving.** Mark fork changes and rendered destination changes separately. A short preview can name a destination and offer a private local diff without including its text in shared JSON. Test a plain path change, a fork change, a stale ID and an edited span. Retain unmarked local text. Include source, reviewed lock, action and outcome in a human-readable handoff.

**P1 · distinguish delivery outcomes.** Give the sender a local reference for a pending action. Keep its exact intended destination and subject stable across restart. Test a lost acknowledgement with a disposable receiver. The sender must show an unknown outcome and reconcile before retrying. Repeating a confirmed operation must not create another visible decision. A correction should identify its predecessor without publishing a private draft.

**P2 · make the examples a reliable starting point.** Update the introductory projects to the current DSL. Preserve the existing examples as compatibility fixtures where needed. From a clean directory, require each client to verify, plan and install the new examples without deprecation warnings or changed tracked bytes. Include a short exercise that starts with an old bookmark or moved line and ends at the reviewed source.

**Human acceptance exercise.** Two people choose separate clients and agree which material can be shared. One publishes a sample, the other changes it locally and records a disagreement. They exchange roles, move the project and publish a correction through an agreed channel. Without the original chat, each should locate the earlier text, identify who changed it, explain which version is installed, recover an interrupted edit and decline to share a note. Repeat using keyboard navigation and a narrow display. Record where outside help was needed. Keep private working notes with their authors.

## Source

See the [three essays and assessment](../reviews/20261225101515_pray-social-web-project-directory-and-workshop.md#decisions), [formal verification limits](../formal-verification.md) and [trust policy work](20261225101200_zero-trust-policy-and-distribution.md).
