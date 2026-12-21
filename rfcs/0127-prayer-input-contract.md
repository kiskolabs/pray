# RFC 0127: Prayer input contract

- Type: Standards Track
- Status: Experimental
- Created: 2026-12-20
- Author: Andrei Makarov
- Relates: RFC 0010, RFC 0011, RFC 0020, RFC 0034, RFC 0100, RFC 0116

## Summary

Publishers may describe flat inputs to each export. Consumers bind literal values and pray validates the winning value before writing any destination. Packages remain data.

## Motivation

One project string map cannot distinguish a Boolean from the word "true" or supply different contact addresses to two exports. A publisher needs a checkable contract even when a consumer accepts older packages.

## Guide-level explanation

A package can publish a default and a choice of names.

```manifest
spec.types = { "Level" => { kind: "enum", values: ["low", "high"] } }
spec.inputs = { "level" => { type: "Level", required: true, default: "low" }, "note" => {} }
spec.exports = { "notice" => { type: "file", path: "notice.txt", inputs: ["level", "note"] } }
```

With source `((pray:level)) ((pray:note))`, this writes `low local`. Plan reports the default for level and the export binding for note.

```manifest
symbols policy: :declared
pray do
  note "general"
end
pray "sample/base", path: "packages/base", file: "NOTICE" do
  note "package"
  export "notice" do
    note "local"
  end
end
```

## Reference-level explanation

### Declaration and selection

Presence of either `spec.types` or `spec.inputs`, including an empty map, contracts the whole package. Omitted maps behave as empty. Older parsers reject these assignments. Every contracted export MUST list unique `inputs` from the input map, including `[]` for constant data. An uncontracted export MUST omit the list. Reject unknown export fields. Package and publish (including dry runs) compare the set to all real placeholders in the UTF-8 source or union of folder leaves after publisher `only` and `except`. Missing or surplus names fail. Render checks each encountered key against the list.

A consumer may narrow the publisher selection on a tree prayer using `only: ["file"]` and `except: ["file"]`. Each is a nonempty array of nonempty paths relative to the exported folder. Match exact paths. Apply both include lists and exclude anything on either exclusion list. Preserve the filters in manifest JSON and format. Filters apply by package. Repeated declarations may omit or repeat the same filter. Reject conflicting filters.

An input permits only optional `type`, `required` (Boolean, default false), `default` and `summary` (string). A required input needs a value when selected. Even optional inputs need a value wherever referenced. A filtered leaf, skipped group or unselected referral (RFC 0120) cannot require a value. Validate every default even when overridden. Omission, `""`, `false`, zero and `[]` are distinct.

### Types

Use quoted strings, Boolean literals, signed 32-bit decimal Int literals or flat arrays thereof. Reject nil and maps. Preserve legacy symbol spellings as strings. Never coerce quoted digits or Boolean words. String is the implicit type. Boolean renders lowercase and Int renders canonical decimal. Email matches a single @ with nonempty ASCII graphic text on each side. Url accepts lowercase http:// or https:// followed by nonempty ASCII graphic text whose first character is not /, ? or #. These are syntax checks only.

Package names for types and enum values match `[A-Za-z_][A-Za-z0-9_]*`. Packages may replace Email and Url. String, Boolean and Int are reserved. Type definitions allow a string summary and one of these shapes.

- `kind: "enum", values: ["low", "high"]` requires a nonempty unique set. Emit the selected string unchanged.
- `kind: "list", of: "String", join: ", "` takes scalar or enum elements. Inline `[T]` and `[T!]` also reject null elements. Without a string join separator emit compact JSON. With one, join the rendered elements. Reject a single joined value larger than 8 MiB in UTF-8 before allocating the result, including during default validation. For structured exclusive files use unjoined arrays only in a JSON value position. Publishers own surrounding syntax. No automatic escaping of scalar replacements.
- `kind: "scalar", base: "String", pattern: "^[^@]+@[^@]+$", min_length: 3, max_length: 128` uses a built-in base. Optional length bounds count Unicode scalars in rendered text and must be ordered integers from zero through 2147483647. Optional patterns use the portable grammar below.

Patterns are full matches of 1–256 printable ASCII bytes with optional outer ^ and $. Atoms are literal characters, dot (any scalar), or nonempty bracket classes with optional initial ^ and ascending ASCII ranges. Each atom may take one +, * or ? suffix. Reject malformed classes, escapes, groups, alternation, braces and other unsupported operators. Use bounded state transitions without backtracking. Unknown references, nested lists and invalid definitions fail even if unused.

### Bindings and bytes

Project blocks merge disjoint keys. Duplicate assignments in a block or across project blocks fail. Repeated prayer declarations merge disjoint or identical bindings by package and export name. Conflicting assignments fail. Space assignment accepts RFC 0010 paths including dots, slashes and hyphens. Call syntax requires an identifier. Apply RFC 0010 block sugar. Resolve each key per destination in order of export, prayer, project, publisher default. Check only the winner against that export's contract. A local `pray "notes.md" do` in compose binds strings for that entry ahead of project values. It cannot bind an export. Never rewrite its source.

`symbols policy:` accepts `:legacy` (implicit) and `:declared` for project string substitution in uncontracted packages. `:strict` refuses any real placeholder without publisher inputs, including local placeholders. Unknown extra keys warn under legacy and declared and fail under strict. A shared key is known if any applicable consumer recognizes it. Consumer policy cannot disable a contract.

Scan raw UTF-8 once before destination line handling. CRLF has no effect on token recognition. `((literal:pray:key))` emits `((pray:key))` and consumes no input. Reject invalid or unterminated tokens. Preserve replacement newlines without rescanning. Binary file and tree leaves pass through unchanged. Compose checks max_bytes after substitution. Exclusive and tree files have no such limit.

### Identity and commands

Canonical JSON preserves literal kinds and present maps. Manifest fields are symbols, symbols_policy, prayer_binds by package, export_binds by package and export, and local_binds by compose output and path. Omit empty consumer maps. Format must preserve semantics. RFC 0020 manifest_hash and RFC 0125 plan IDs cover these fields. Package tree and managed source checksums cover original bytes. Managed ideal and provisioned content hashes cover substituted bytes. RFC 0033 ownership checks still apply. No new lock or confession fields.

Install, plan, apply, render (including check), update (including previews), unlock, outdated, verify and drift enforce substitution. Plan identifies winning scopes and keys. Verify compares managed spans to lock and provisioned bytes to fresh expectations. Drift compares fresh output too. RFC 0106 lock-only inspection cannot check types. RFC 0109 embedders use the same parse, render and verify rules. Offline, vendor and host packages use the actual prayspec. Catalog metadata cannot validate a bind.

Package, publish and vendor validate schemas without requiring consumer values. List, tree, explain, format and confess need no substitutions. Manifest exposes canonical data. Remove deletes whole declaration blocks. Add and init need no bind scaffolding. Other verbs are unchanged. RFC 0114 and RFC 0116 clean refresh copy both maps and export lists together. Preserve dirty contracts. RFC 0123 imports use only local declarations.

Parse errors (unknown type or policy, malformed schema or literal) exit 2. Invalid defaults, missing or mistyped winners, unknown placeholders, size, ownership and check or frozen failures exit 5. Identify package or local path, export, destination, key and expected type where available. Verify and drift findings and missing locked state exit 6. Existing I/O (1), resolution (3), integrity (4) and network (7) errors retain their classes.

Adding enum values, optional inputs or defaults to required inputs is additive. Removing values, tightening constraints and requiring new arguments are breaking. Changing or removing defaults changes the contract. Update adds no automatic major gate. RFC 0061 treats schema changes as new content.

## Implementation notes

RFC 0100 conformance uses [the input fixture](../fixtures/render/inputs/) and [shared expectations](../testdata/shared/inputs/) for manifest, prayspec, literal bytes, defaults and validation. Run `ruby usr/scripts/lock-matrix.rb inputs input-contract input-selection input-leaves input-removal input-fork` after building the CLIs. These cases cover cross-client locks and preview IDs, policy failures, local overrides, selection, binary leaves, legacy bytes, verification, block removal, offline installs and fork refresh.

## Security considerations

Defaults must be public and contain no private contacts or credentials. Values become inference input and appear in destination diffs. Review plan before applying. Never store resolved arguments in locks. No environment lookups, executable validators, recursion, host conditions or interpretation of templates or features.

## Drawbacks

A contract requires maintaining an exact list per export and upgrading older consumers.

## Rationale and alternatives

Explicit lists catch publisher typos before install. Scanning alone cannot detect an accidentally removed placeholder.

## Prior art

GraphQL input arguments, enum names and lists motivate the literal syntax and per-argument validation.

## Unresolved questions

Should a later RFC expose names in catalog metadata or support nested records?
