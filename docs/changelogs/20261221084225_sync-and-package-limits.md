# Sync boundaries and package limits for 1.31.0

## Participants

Andrei Makarov

## Decisions

Apply the explicit trust model in [RFC 0104](../../rfcs/0104-federation-transports.md). A peer can report topology. Only an operator can add a sync destination. Keep the existing size and performance limits. Leave the release on hold.

## Effects

Rust and Ruby no longer expand or persist a peer list from discovery. Both still read local peer records when no explicit peer is supplied. The summary counts known peers, including pre-existing records. Review old lists before reuse since previous versions stored discoveries without recording how they got there.

All three clients reject a sync with more than 64 distinct peers before the first request. HTTP sync uses direct requests. Rust uses the peer client for artifacts as well as metadata, so this path no longer probes for torrent pieces. The separate torrent transport and registry install path remain available. Node reads peer metadata directly to keep previously redirected registry responses out of sync. Redirects fail, including those to the same host. Node also checks the resolved artifact origin before sending a request.

Rust and Ruby limit the request line and the header block while reading and refuse incomplete headers. Rust bounds HTTP federation replies during reads. Ruby uses the bounded registry reader for remote trust feeds and stops decoding a package when the next byte would exceed the 64 MiB archive limit. Invalid compressed input now reports an integrity error.

Ruby parses an assignment at the first equals sign and preserves quoted values containing ` = `. Its literal parser scans ASCII delimiters by byte and retains the escape-aware path. Node uses the no-follow open for a final file on supported hosts. Parent checks remain in place. The Windows path keeps the separate leaf check.

The release build uses full Rust link-time optimization. The gem ships the library, executable and license, with documentation and change history linked from its metadata. The npm build minifies ESM and folds eight new helper modules into their callers. The package README links to the changelog. The Deno tests enforce the workspace lock.

## Source

- [Operator guide](../distribution-architecture.md#2-federated-mirrors)
- [Release preparation](../issues/20261220212326_prepare-1-31-0-release.md)
- [Backlog review](../reviews/20261221081037_backlog-review-before-1-31-0.md)
