# RFC 0114: Package upstream

- Feature Name: package-upstream
- Type: Standards Track
- Status: Experimental
- Created: 2026-09-08
- Author: Andrei Makarov
- Relates: RFC 0011, RFC 0020, RFC 0040, RFC 0060
- Requires: RFC 0011, RFC 0020, RFC 0040

## Summary

A path package MAY declare one upstream package in its `.prayspec`. That pin is provenance for a catalog fork, not a compose dependency. `Prayfile.lock` records the resolved upstream version and hashes. `pray update` refreshes the pin within the constraint and writes upstream files into the path tree.

## Motivation

A catalog that republishes another distribution under its own namespace needs an exact locked base and an explicit upgrade. Copying trees by hand loses the pin. `add_dependency` would pull upstream into consumer compose. Federation sync keeps the same package name.

## Guide-level explanation

```manifest
Package::Specification.new do |spec|
  spec.name = "fork/base"
  spec.version = "1.0.0"
  spec.upstream "sample/base", "~> 1.4"
end
```

The catalog Prayfile names a source that can resolve `sample/base` and keeps the fork as a path package:

```manifest
source "sample", git: "https://pray-catalog.b90a33ce/sample-prayers.git"
pray "fork/base", path: "prayers/base"
```

`pray install` resolves upstream, verifies hashes, and records them on the fork's lock entry. It does not compose upstream and does not replace path files.

`pray update` (or `pray update fork/base`) resolves a newer upstream within the constraint. When path content files still match the previously locked upstream tree, pray replaces those files and keeps fork identity in `*.prayspec` (name, fork version, upstream field). When path content differs, pray three-way merges and fails closed on overlap.

`pray update --latest` also rewrites a path fork's `spec.upstream` constraint when that constraint does not admit the latest resolved upstream version, using the same operator family as Prayfile `--latest`. It then refreshes the path tree as `pray update` does. `pray update --latest --dry-run` prints the planned constraint rewrite and does not write the prayspec or path tree.

Consumers of `fork/base` do not fetch `sample/base`. Publishing the fork does not put `upstream` in catalog JSON. Readers who need the pin unpack the packaged prayspec.

## Reference-level explanation

Key words follow RFC 2119.

`spec.upstream NAME, CONSTRAINT` is a prayspec method (RFC 0011). Implementations MUST reject `spec.upstream =`. At most one upstream. NAME MUST be a package name and MUST NOT equal `spec.name`. CONSTRAINT uses RFC 0010 rules; omitted CONSTRAINT is `*`. Upstream MUST NOT be treated as `add_dependency`.

Install MUST resolve upstream only when the declaration has `path:`. Remote installs MAY copy name and constraint from the packaged spec as provenance and MUST NOT fetch upstream solely because the field is present. Published registry metadata MUST NOT echo `spec.upstream`. Catalog JSON stays hashes, yank, targets, exports, signer, and derived content annotations (RFC 0060).

When resolving a path fork, install MUST pin upstream to the locked version when a lock entry exists and the package is not being updated. `pray update` without a package name, or `pray update` of that fork, MUST resolve upstream from the spec constraint and MAY advance the git source revision (RFC 0020). `pray update --latest` MUST resolve the latest upstream version, rewrite `spec.upstream` when the current constraint does not admit it (same operator family as Prayfile `--latest`), then refresh as `pray update` does. `pray update --latest --dry-run` MUST print that planned rewrite and MUST NOT write the prayspec or path tree.

Lock field `package.upstream` is optional. When present it MUST include `name`, `version`, `tree_hash`, and `artifact_hash`. `source` is the source handle used to resolve it.

Identity files are `*.prayspec` under the package root. Update MUST NOT overwrite the fork prayspec with the upstream prayspec. After a successful file refresh, implementations MUST rewrite the fork prayspec so `spec.files` lists the new content files, exports match the new upstream when the tree was a clean replica, and an exact upstream constraint (`=` or a bare version) becomes `= NEW_VERSION`. A range constraint MUST stay. The fork prayspec stays on disk and MUST NOT be a `spec.files` entry. Pack includes it.

A content file is any `spec.files` path that is not identity. Clean replica: every old-upstream content file exists in the path tree with identical bytes, and the path tree has no extra content files. Clean replica MUST replace content files from the new upstream and delete content files that existed only in the old upstream.

Otherwise implementations MUST three-way merge each content path in the union of old upstream, new upstream, and the path tree. Take new when local equals old. Keep local when local equals new or old equals new. Extra local content files stay. A path file that equals old upstream and is absent from new upstream MUST be deleted. A deletion and a modification of the same file conflict. Different files added at the same path conflict.

When all three versions of a changed file exist and decode as UTF-8 without NUL bytes, implementations MUST compare the local and upstream edits against the locked upstream at line boundaries. A line includes its LF terminator when present. Preserve the bytes of unchanged and selected lines, including CRLF and the absence of a final LF. Apply disjoint edits in base order and apply identical edits once. Different insertions at the same base position conflict. An insertion strictly inside a replaced or deleted range conflicts. Insertions at range boundaries can be combined with the replacement. Different replacements of overlapping ranges conflict. Files outside this text definition use the whole-file comparisons above.

On conflict, update MUST stop without changing the fork's content, prayspec, or lock. The resolution error MUST name the fork package, the locked and discovered upstream versions, and list conflicting paths within the report budget. For a reported text conflict it MUST include the base, upstream, and local line ranges and a quoted excerpt of each side of the edit, including an empty excerpt for an insertion base or a deletion. Excerpts MUST use UTF-8 prefixes of at most 160 bytes per side and escape line breaks and terminal control characters. Mark truncated excerpts. The report MUST include at most 20 entries and at most 8 KiB of entry text per fork. Count additional omitted conflicts. A merge that cannot complete within the implementation's resource budget MUST fail without writing and identify the affected path.

`*.prayspec` is not merged as content.

A successful path-fork update MUST report a human-readable `line-merged:` group for each fork with a path whose text merge produced bytes distinct from both the previous local bytes and the new upstream bytes. A whole-file replacement, deletion, or retained local file MUST NOT appear in that group. Use the same entry and byte limits and report the count of additional omitted paths. Quiet mode suppresses the group.

## Registrar

- prayspec method `upstream`
- lockfile table `package.upstream` with fields `name`, `version`, `source`, `tree_hash`, `artifact_hash`

## Drawbacks

Catalogs must declare the upstream source. An exact `=` pin does not move on `pray update`. `pray update --latest` rewrites that pin so the latest version is admitted, then refresh writes `= NEW_VERSION`.

## Rationale and alternatives

Prayfile `upstream:` was rejected; the fork contract belongs on the package. `add_dependency` was rejected; consumers would fetch and compose upstream. `pray sync` was rejected; it does not rename.

Catalog JSON does not echo upstream because consumers must not fetch it, and a second copy would drift from the archived prayspec. Discovery of forks stays a path-catalog concern.

## Prior art

Bundler and Cargo lock exact versions while the manifest holds a constraint. Debian records an upstream version beside a downstream revision. Git's three-way file merge uses a common base to combine independent line edits.

## Unresolved questions

None.

## Future possibilities

A sibling overlay root. First material of an empty path tree and overlay-file drift listing live in RFC 0116.
