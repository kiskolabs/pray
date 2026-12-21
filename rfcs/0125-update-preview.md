# RFC 0125: Update preview

- Type: Standards Track
- Status: Experimental
- Created: 2026-12-17
- Author: Andrei Makarov
- Relates: RFC 0040, RFC 0114, RFC 0123

## Summary

An operator can preview the content changes of a path-fork update and require the subsequent update to match the reviewed plan.

## Motivation

A fork refresh can combine local edits with upstream changes. Version and commit summaries tell the operator which input moved. A content diff shows what the update will write, and a plan identifier lets a later command check that it is still applying the reviewed result.

## Guide-level explanation

Run `pray update example/fork --dry-run --diff` to see the update plan, unified content diffs, and the final `plan: <id>` line. Pass the printed ID to `pray update example/fork --expect <id>` to apply the reviewed update. Use `--dry-run --expect <id>` to verify it in a read-only check.

## Reference-level explanation

### Planning and application

Both modes MUST resolve the requested selection with the same options and compute the final path actions before applying any project changes. `--diff` requires `--dry-run`. Every successful dry-run MUST print `plan: <id>`, including an empty plan or one without `--diff`. Dry-run MUST leave the manifest, prayspecs, fork files, rendered outputs, and lockfile unchanged. Source cache fills MAY occur.

Each path action is `replaced` for newly imported or whole-file content, `line-merged` for a changed result from both sides, `kept` for unchanged local content or retained local absence, or `deleted` for removal of a local file. Merge conflicts and unverifiable inputs MUST fail with the existing diagnostics and without issuing a successful plan ID.

`--expect` takes exactly 24 lowercase hexadecimal digits. A mismatch MUST return a nonzero exit status and identify the expected and computed IDs. Apply MUST refuse a mismatch before writing project changes. Under the project transaction, apply MUST use the resolved inputs that produced the compared plan and verify the covered local inputs still match before committing their changes.

### Plan identity

The plan ID is the first 24 lowercase hex digits of SHA-256 over canonical UTF-8 JSON. The top-level object contains `version` (integer `1`), `manifest_before`, `manifest_after`, `lock_before`, and `packages`. Hash fields use lowercase SHA-256 hex of exact bytes. An absent input uses JSON `null`.

A package object contains `name`, `source`, `from`, `to`, `spec_before`, `spec_after`, and `paths`. Use the source name from Prayfile or `null` if the selection has no named source. Each of `from` and `to` is either `null` for an absent selection or an object with `constraint`, `version`, `commit`, `tree`, and `artifact`. Use the selected constraint and version for a package pin, or the full Git commit for a Git pin. Use `null` for fields that do not apply. If a package has an upstream declaration, these coordinates describe the upstream selected for the refresh. The prayspec hashes bind the fork's identity and constraint edits.

A path object contains `path`, `action`, `base`, `upstream`, `before`, and `after`. The last four fields identify the content that determined the result. Use forward slashes in relative paths.

Sort package entries first by name and then by source, with null before string values. Sort path entries by relative path. Compare strings by UTF-8 bytes. Sort object keys by UTF-8 bytes. Emit JSON without insignificant whitespace, escape only JSON-required characters, and use the short JSON escapes for backspace, form feed, LF, CR, and tab. Emit the remaining control characters as lowercase four-digit Unicode escapes. Omit timestamps and machine-local cache paths. Presentation options do not participate in the hash.

### JSON preview

`update --dry-run --json` emits one JSON object with `version` 1, `plan_id`, `plan` (the complete canonical plan above), `omitted_paths` 0 and `conflicts` false. Text and JSON MUST use the same ID. Reject `--diff` with JSON. A conflict or failed preview returns nonzero and MUST NOT emit an applicable ID, instruction excerpts or local file bodies. Report failures with null plan and ID and an integer `error` equal to the CLI exit code. Set `conflicts` for an upstream merge conflict. The paths in this plan describe fork changes, not all rendered destinations.

### Unified diffs

After the existing dry-run summary, `--diff` MUST display unified diffs from local bytes to planned bytes for changed path-fork files. Additions and deletions use `/dev/null` on the absent side. Preserve LF boundaries, including the missing final LF marker. For binary files, report the path and action. Escape terminal controls in displayed paths and diff text.

Display at most 20 changed files and 64 KiB of diff output. Omit whole file diffs that exceed the remaining budget and report the omitted file count. Diff limits MUST NOT change the plan identity.

## Drawbacks

A preview can resolve remote inputs and compute full merge results. An update can refuse a previously reviewed plan if another process edits the tree or the upstream moves.

## Rationale and alternatives

Hashing the rendered diff would bind the identifier to a presentation choice and leave omitted files outside the comparison. Hashing the resolved actions covers those files and permits the same ID with or without a diff.

## Prior art

RFC 0040 defines update and dry-run commands. RFC 0114 specifies the three-way merge and RFC 0123 applies it to Git path forks.

## Unresolved questions

Before Stable, verify the shared plan vectors across implementations. A later RFC may define interactive conflict resolution or conflict marker files.
