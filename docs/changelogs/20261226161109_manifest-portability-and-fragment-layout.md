# Manifest portability and fragment layout

## Participants

Andrei Makarov

## Decisions

Keep the existing Prayfile version and installed marker format. Use the
Rust manifest field order for all three clients. Keep the physical layout
report separate from the word counts in `pray.analysis/1`.

## Effects

### Frozen installs

Ruby and Node omit empty package selections on publish destinations.
Ruby writes a nonempty selection after the destination and writes folder
filters between `features` and `groups`. These changes affect the manifest
hash even when the rendered text is identical.

For affected older locks, upgrade the clients together. Review `pray plan`,
run `pray install` and inspect the lock diff before resuming frozen installs.

### New projects and existing local text

All three CLIs generate `compose` blocks with `pray init`. Target names
accept ASCII letters, digits, underscores and hyphens. The Node starter
now uses the requested output names and omits the default skills folder.

RFC 0030 now describes the existing ownership boundary. Strict verification
checks managed spans in a composed file. The project owns the surrounding
text. Inserting a line before a marker can still cause position drift.

### Rust layout report

`pray analyze --layout` and `--markers` report the current byte ranges,
locked owners, edits and movement. `pray analyze --budget 32768b` compares
body coverage in each installed file and its projected reader copy.
An overrun leaves the command successful. Invalid pairs fail before output.

The CLI neither exports a reader file nor measures model tokens. The
separate research probe compares encodings and checks reconstruction in
memory. No installed marker, lock format or runtime dependency changed.

## Source

- [2.1.0 release notes](../../CHANGELOG.md#210-2026-12-27)
- [Client review and regression checks](../reviews/20261226161145_pray-2-client-portability.md)
- [Fragment measurements and remaining work](../issues/20261226161154_fragment-reader-budgets.md)
- [Reader profiles and Markdown compatibility](../reviews/20261226162449_fragment-marking-and-reader-layouts.md)
- [Manifest hashing](../../rfcs/0020-resolve-and-lock.md) and [publish destinations](../../rfcs/0118-prayfile-publish-remote.md)
- [Ownership](../../rfcs/0030-render-markers-ownership.md) and [starter files](../../rfcs/0040-cli-surface.md)
- [Layout contract](../../rfcs/0128-text-analysis.md) and [analysis guide](../text-analysis.md#measure-fragment-boundaries-and-reader-budgets)
