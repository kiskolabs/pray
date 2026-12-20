# Pray implementation and validation plan

## Participants

Andrei Makarov (@amkisko)

## Decisions

Proposed sequence for the [product priorities](20261217155831_pray-product-boundaries-and-rfc-priorities.md). The first deliverable is a reproducible baseline for the existing repairs. The first new capability is an offline answer to "Where did this line come from?" The next deliverable explains what an update would change before a maintainer accepts it.

Work in small changes with one reviewable outcome each. Start with correctness, then security, measured performance and resource use, then code reduction. Keep failing platform and delivery checks open against the affected claims.

After step 1, start local safety checks in step 2. Run the release rehearsal independently. Reserve an idle machine for step 4. Step 5 can proceed once the destination read checks in step 2 pass locally. Use step 6 to decide what step 7 can report about omissions. Combine only proven findings in step 8. Pick individual trials from step 9 when a consumer needs them.

Use the [live issue](../issues/20261217151234_pray-reliability-and-rfc-priorities.md) for results, failed checks and remaining work. This plan defines proposed work and acceptance criteria. It assigns no RFC numbers, release dates or status changes.

## Effects

The [checkout results](../issues/20261217151234_pray-reliability-and-rfc-priorities.md#effects) include local text preservation, cross-CLI lock checks, signed origin checks and JSON update preview. Preserve these as regression controls. The [pressure record](../issues/20261217151932_pray-lock-pressure.md) reports unresolved limits. The [moved-line experiment](20261217155831_pray-product-boundaries-and-rfc-priorities.md#a-line-number-needs-a-coordinate-system) establishes the difference between locked and current positions.

## Next

### 1. P0. Establish the baseline

- Record the revision, local changes under test, toolchains, OS and cache state. Use disposable fixture copies and isolated caches. Keep unrelated work intact. Build local CLIs before comparing them.
- Run the focused checks below and the [existing matrix](../../usr/scripts/lock-matrix.rb). Retain strict, frozen, locked and ordinary installs for all writer and reader pairs across compose, provisioned, registry, archive and Git inputs. Record missing coverage separately from unexpected behavior.
- Trace manifest, selected source, cached bytes, lock, destination and report for each failure. Rank findings by danger, confidence, impact and fix cost. Identify the first step where actual state differs from the contract.
- Finish when every baseline failure has a reproducer or a named missing environment and next check. Carry failing cases forward. Do not count previously recorded passes as fresh results.

### 2. P0. Protect local content and recovery

- Extend the [compose fixture](../../fixtures/render/compose-fragment/) with a local preamble, footer, adjacent managed blocks, changed marker IDs and a moved destination. Include a completely unmarked file at a previously locked path. Document when the current ownership rules permit regeneration. Require plan and install to agree on refusal and recovery.
- Exercise missing, edited, duplicated and malformed markers. Test first adoption, update, reinstallation and pruning. Preserve unrelated local bytes. On ambiguous ownership, refuse writes and retain the prior lock. Check the actual file and lock after failure.
- Interrupt a multi-file materialization before lock replacement. Record which destinations changed. Require the previous lock to survive and demonstrate a safe retry or explicit recovery without discarding local edits. Do not assume a transaction restores earlier writes.
- Repeat with an empty cache and a missing source. Restore exact bytes from a verified archive, vendor copy or Git object at the recorded pin. If unavailable, fail without advancing the pin. Test a corrupt copy and a changed upstream mapping.
- Exercise [RFC 0033](../../rfcs/0033-provisioned-destination-safety.md) on native Unix and Windows. Cover redirected parents and leaves, junctions, non-files, replacement during creation and pruning. Confirm no read or write escapes the selected root. Record unsupported primitives and skipped tests. Keep the RFC Experimental where equivalent protection is unproven.

### 3. P0. Verify delivery independently

- Follow [RFC 0124](../../rfcs/0124-signed-cli-release-origin.md) and the [platform release issue](../issues/20261027144200_signed-platform-binaries-on-tag.md). First use a disposable executable and temporary signing material. Confirm a valid upgrade and verify the installed executable afterwards.
- Try a missing or invalid signature, modified archive, wrong target, wrong version, downgrade and interrupted replacement. With a configured key, require rejection without unsigned fallback. Compare the installed executable before and after each refusal. Rehearse key rotation and explicit restoration of a known good copy.
- On the next authorized release, match tag, commit, built archives, attached assets and downloaded digests. Verify a real upgrade on supported platforms. Keep simulated, native CI and published evidence separate. A missing signing or delivery check leaves that release claim open.

### 4. P0. Resolve the pressure failures

- Calibrate with `ruby scripts/pressure-bench.rb --self-test`. Reproduce the [recorded ladder](../issues/20261217151932_pray-lock-pressure.md#ladder-and-gate) on comparable hardware without other suites running. Preserve load, samples, output digests and the unchanged [ceilings](../../scripts/pressure-ceilings.json).
- Isolate Rust process peak RSS first. Compare startup with full work before attributing memory to a stage. Recheck Ruby RSS and Node timing separately. Rank remaining reproducible failures from the fresh baseline. Treat 100 packages as an observation where there is no ceiling.
- For a new optimization episode, choose one primary series per cycle. Run at least ten change-and-prove cycles at the stressed load. Use at least three samples per load for a gate or proposal. Record rejected attempts and remove changes that trade away correctness, safety or measured budgets.
- Rerun the whole ladder and size checks. Close only passing series. Keep unexplained failures visible with their host, spread and next isolation step. Do not raise a ceiling to turn a failed run green.

### 5. P1. Explain a current line offline

- After the baseline, turn the moved-line experiment into a shared executable case. Build on the [report](../../usr/reports/locked-span.rb) and [RFC 0106](../../rfcs/0106-host-language-lock-adapter.md). Preserve explicit locked-line lookup. Decide how the public interface distinguishes current lines, locked lines and marker IDs before adding flags.
- Read the validated destination once per lookup. Locate a unique marker pair in current bytes, then match the target and ID in the lock. Test local text, boundaries, shifted lines, repeated IDs, malformed pairs, stale checksums, absent targets, invalid locks and redirected paths. Never guess from a nearby line.
- After inserting six local lines, verify that current line 2 is local, current line 8 identifies `sample/base` export `note`, and the locked span remains 1-3. The marker selects the same export. Report both ranges, source identity where recorded, pin, checksums and drift. Missing source material must leave source verification explicitly unchecked.
- Test with network unavailable and cache empty. Require zero resolution, fetches and project writes. Measure elapsed time, process peak RSS and file reads across the same package counts, including many spans in one file. Use a separate lookup measurement because the compat harness measures other stages.

### 6. P1. Decide how to represent explicit omissions

- Start with one resolved export included in A and deliberately excluded from B. Compare an unrelated export, a missing required file and a locally deleted block. Inspect what the current manifest and lock can actually express. Preserve drift failures in every case.
- If intent cannot be expressed, correct the README and misleading field descriptions to state the limit. Keep existing lock compatibility. Do not manufacture marker ranges or infer a decision from missing text.
- If a maintainer needs durable exclusion evidence, propose a target-specific record. Specify identity, ordering, conflicting declarations, old-reader behavior and migration. Resolve the [RFC 0121 question](../../rfcs/0121-managed-span-adopt-if-identical.md) and update RFCs 0020 and 0030 consistently before changing writers. Require cross-reader fixtures and a no-op round trip.

### 7. P1. Review adoption and updates

- Reuse plan for first adoption. Show package identity, selected exports, destination paths, ownership conflicts and proposed changes. Make excerpts opt-in. Test a new file, existing local text, a conflicting owner and an unavailable source. Preview must leave manifest, lock, forks and destinations unchanged. Document allowed cache fills.
- Extend the [preview fixtures](../../fixtures/update-preview/) with two destinations. Change only one destination after review. Record the version 1 ID, ownership checks and apply result separately. Preserve the [RFC 0125](../../rfcs/0125-update-preview.md) identity contract and its conflict behavior.
- If reviewers need an approval that covers destination bytes, specify a separate versioned check for paths, prior and proposed bytes, creation and deletion. Recheck before mutation. Reject changed inputs without applying a partial plan. Include a successful unchanged control and a concurrent edit case.
- Acceptance requires the same meaning in text and JSON across implementations. Exercise empty results, conflicts and failures. No conflict may produce an applicable approval ID.

### 8. P1. Make findings usable in CI

- Use the evidence from steps 5-7. Compare verify, drift, plan, outdated and preview for scope, unavailable inputs and exit codes. Define the smallest common fields and command-specific details only where demonstrated. Preserve existing exit semantics unless reviewed explicitly.
- Exercise clean, changed, unknown, refused and invalid cases. Parse each machine response as one document. Require stable ordering where contracted, no stray progress text, private excerpts, credentials or machine-specific cache paths. Keep full verification distinguishable from destination-only checks.
- Check terminal help, narrow output, actionable errors and recovery instructions. A maintainer must be able to locate the affected path, understand what was checked and choose the next safe action.

### 9. P2. Run bounded consumer trials

- Patch export depends on step 2. Compare package and Git bases under [RFC 0114](../../rfcs/0114-package-upstream.md) and [RFC 0123](../../rfcs/0123-git-path-fork-upstream.md). Require a unique reverse mapping and a patch that applies to the exact base. Reject ambiguous transformations and unavailable bases. Keep submission manual.
- Archive integrity depends on a consumer needing compressed-byte identity. Repack the same tree and compare both digests. Specify separate fields only if necessary. Keep extracted content verification mandatory.
- Import and monorepo composition depend on step 7. Trial one existing rules directory and one multi-project tree with explicit ordering, local fragments and repeated install. Record lost content or ambiguity. If existing composition suffices, close with an example. Keep format lint optional.
- Registry authentication needs an authorized private deployment. Exercise [RFC 0051](../../rfcs/0051-registry-authentication.md) with scoped access, expired credentials and denied access. Check redaction and absence of unauthorized fallback. Defer extra transports and host integrations until a concrete workflow requires them.
- Keep advisory references free of implicit fetches and optional constraints conditional on independent selection. Preserve the [product exclusions](20261217155831_pray-product-boundaries-and-rfc-priorities.md#outside-the-product). Record each trial as adopt, defer or decline with the evidence that would change the decision.

### Review and verification for each change

1. For new CLI, report, lock or approval semantics, follow the [RFC process](../../rfcs/README.md) before implementation. Claim an available ID only when drafting a new RFC. Check `cargo test --locked -p pray-core --test rfc_ids`. Restoring existing behavior needs a regression test. Avoid a new RFC for that repair.
2. Reproduce the missing behavior with an executable check. Apply the smallest fix, rerun the same check, then its callers and affected implementations. Reopen regressions at the failing step. Reuse shared fixtures and avoid new dependencies where existing APIs suffice.
3. Use these focused commands from the repository root as applicable. Add the new case to the matching suite and run its Ruby and TypeScript equivalents.

```sh
cargo test --locked -p pray-core --test locked_dest --test update_preview
cargo test --locked -p pray-cli --test install_drift --test install_lock_layout --test provisioned_dest_cli
cargo test --locked -p pray-cli --test update_destinations --test cli_upgrade
cargo build --locked -p pray-cli
npm --prefix npmjs/pray-cli run build
ruby usr/scripts/lock-matrix.rb
```

4. Before closing an implementation change, repeat the [full validation commands](../issues/20261217151234_pray-reliability-and-rfc-priorities.md#validation-from-the-repository-root) for the affected runtimes, including formatting, lint, types, scaling, file length and size. Rebuild before the final matrix. Replace any unavailable scratch rehearsal with a reproducible fixture before relying on its results. Run pressure checks for changed hot paths. Verify documentation examples against the CLI.
5. Record exact commands, observed outcomes, remaining gaps and rollback in the live issue. For a failed change, remove only that change and rerun its baseline control. For a new on-disk contract, verify older readers or document safe refusal and recovery before enabling writes. Separate local completion, platform verification and release evidence.

## Source

- [Product boundaries](20261217155831_pray-product-boundaries-and-rfc-priorities.md) and [test conventions](../../spec/README.md)
- [Ownership](../../rfcs/0031-ownership-and-generated-output.md), [lock](../../rfcs/0020-resolve-and-lock.md), [markers](../../rfcs/0030-render-markers-ownership.md) and [conformance](../../rfcs/0100-conformance.md)
