# RFC 0126: Destination provenance

- Type: Standards Track
- Status: Draft
- Created: 2026-12-17
- Author: Andrei Makarov
- Relates: RFC 0020, RFC 0030, RFC 0106

## Summary

An offline reader locates a managed passage by current line, locked line or marker within one selected destination.

## Motivation

Local insertions move managed text without changing its checksum. Treating a current editor line as a locked position can attribute a local paragraph to a package.

## Guide-level explanation

Select `current:8` for line 8 on disk, `locked:2` for the recorded line 2 or `pray:abcd1234` for a marker. A six-line insertion above a span at 1-3 moves it to 7-9. Both marker lines belong to the span. Current line 2 is now local if the file is intact.

## Reference-level explanation

Use positive one-based line numbers and inclusive ranges. Apply RFC 0106 path and read checks. Select a destination with managed spans from the lock. Read the file once. Pair markers in order. A duplicate ID, nested pair, unfinished pair, ambiguous lock record or out-of-range current line MUST NOT yield a package attribution.

Return one JSON object. Set `scope` to `destination`, `source_check` to `not_checked` and `findings` to the destination finding kinds. For a unique match report `ownership` as `managed`, plus `target`, `marker`, `package`, `export`, `locked_lines`, `current_lines`, `source_checksum`, `ideal_checksum` and `current_checksum`. Include the locked version, tree hash, source name and revision when available. They are claims from the lock.

A current line outside any pair in a clean file returns `ownership` of `local` without package fields. An unresolved query returns `unknown` with a finding. Exit successfully only for a resolved query without findings. A uniquely identified edited block retains its locked attribution and reports the mismatch.

## Security considerations

Do not resolve, fetch, render, modify the project or disclose bodies, source URLs, cache paths or parser input. Use the same bytes for positions and checksums. A local match does not establish publisher trust or actual model input.

## Drawbacks

A single query must inspect the selected file to establish uniqueness.

## Rationale and alternatives

Explicit coordinate systems avoid guessing whether a number refers to the editor or the lock. Re-resolving the project would require sources and could produce a different selection.

## Prior art

RFC 0106 checks managed destinations independently of source availability.

## Unresolved questions

Should a public CLI expose this reader through explain or verify? Should batch queries share a validated file snapshot?
