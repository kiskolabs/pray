# Align publisher policy and distribution checks across Pray clients

## Participants

Andrei Makarov

## Decisions

Track the recommendations from the [zero trust review](../reviews/20261225100446_pray-zero-trust-assessment.md). Priorities describe which claims or deployments depend on each change. The release owner still decides whether to ship. Retain the ability to consume reviewed local inputs offline.

## Effects

The [client policy follow-up](20261226071106_client-trust-policy.md) covers scoped edits, malformed policy and temporary homes. It leaves service, mirror and per-package authorization work open.

The [reproduction](../reviews/20261225100446_pray-zero-trust-assessment.md#reproduction-and-limits) establishes a baseline for all three clients. The local policy discrepancy is reproducible. Peer and deployment acceptance still need isolated integration checks. The [candidate retest](../reviews/20261225114533_pray-2-local-release-candidate.md#regressions-and-corrections) supersedes the local registry results for the tested policies. Keep package-specific authority, remote services, mirror checks and deployment evidence open.

## Next

### Client policy

**P0 before promising consistent 2.0.0 publisher enforcement.** Define one decision for each source kind and operation. Specify whether `allow`, `require_signed_packages` and `allowed_publishers` govern local catalogs, remote registries and Git-backed registries. Keep commit verification distinct from package verification. Display the effective rule, including the signing requirement, in each client's trust output.

- Check the effective rule before accepting a fresh, cached or vendored package. Refuse an unsupported mandatory rule with an actionable diagnostic. A publisher restriction requires a verified key bound to a locally authorized publisher for this source and package scope.
- In the shared conformance suite retain the unsigned default and a valid approved signature as positive controls. Require refusal under the appropriate policy for missing signatures, legacy digests, absent publisher evidence, unapproved keys and denied sources. Test the longest matching rule, a changed rule after cache fill and a revoked key offline.
- Exercise install, verify, frozen install and update in Rust, Ruby and TypeScript. Check the exit class, diagnostic, unchanged prior lock and destinations, and absence of newly accepted state. Verify that a permitted retry uses the current policy.

### Registry writes

**P0 before exposing a writable service through a proxy.** Make the normal download deployment read-only. Move the warning ahead of the first tunnel command. Require authenticated writes even on a loopback listener or keep unauthenticated local development behind deliberate opt-in. Separate feedback submission from publication and moderation rights.

- At the final write, authorize the principal for the requested namespace, package and action. Check missing, expired, wrong-scope and permitted identities on direct and forwarded paths in a disposable deployment. A denial must leave metadata and artifacts unchanged.
- Verify that a read-only deployment still serves downloads and never persists a mutation. Record the decision, policy version and resource without storing credentials or free-form notes in audit logs.

### Mirror acceptance and freshness

**P1 before treating a mirror as a verified distribution point.** Stage imports privately. Recompute the archive and tree, check package identity, verify supplied signatures and enforce the mirror's publisher policy per version. Expose only versions with matching verified artifacts. Keep annotations separate from identity and recheck local state on reuse.

- Test inconsistent claims, a multi-version response, an unchanged version with new annotations, and interrupted imports. Restart and check the visible index against the durable accepted set. Keep the previous complete state readable on failure.
- Specify signed, versioned catalog snapshots, expiry, key rotation and rollback checks. Persist the last accepted version independently of disposable caches. Define when an offline client can reuse a reviewed lock and how it reports unavailable freshness information. Test a stale snapshot, key change, cleared cache and clock uncertainty. The [TUF specification §5](https://theupdateframework.github.io/specification/latest/) gives a model for update metadata and trusted version checks. Incremental replay cursors alone cannot establish freshness.

### Output and delegated authority

**P1 for assurance claims about installed instructions.** Define the canonical plan across source selection, export order, exclusions, target policy and normalization. Specify the exact byte ranges each check covers. Preserve unmanaged text. Link any relied-on annotation to its producer, method, policy version and input identity. Keep unsupported evidence explicit until the verifier can check it.

- Extend the [render verification work](20260627104529_zero_trust_render_verification.md) with shared equivalence cases for line endings, meaningful whitespace, reordered exports, excluded material and exclusive files. Compare planned and persisted bytes after interrupted writes and recovery.
- Require review of changes to sources, trust policy, lock and generated instructions in protected automation. A validly signed instruction can still ask an agent to perform a dangerous action. Keep tool permissions and approval for privileged operations under a separate control, following [OWASP LLM01 prevention measures 4–6](https://genai.owasp.org/llmrisk/llm01-prompt-injection/). Check that a content-only update cannot grant tool access.

### Feedback claims

**Correct the wording before advertising authenticated feedback.** Describe current submissions as advisory data with a digest. Minimize outgoing fields and make the recipient and free-form note visible to the sender. If author identity is required, define a canonical signed message covering the package, version, recipient and freshness data. Verify the key and replay policy at receipt. Keep legacy digests distinguishable and exclude them from authenticated decisions. Check accepted, duplicate, stale and wrong-recipient messages.

## Source

See the [review findings and source traces](../reviews/20261225100446_pray-zero-trust-assessment.md#effects), [registry identity work](20260626170000_self_regulated_trust_auth_signing.md) and [RFC 0060](../../rfcs/0060-distribution.md).
