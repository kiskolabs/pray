# RFC 0122: Host package prayers

- Feature Name: host-package-prayers
- Type: Standards Track
- Status: Experimental
- Created: 2026-03-02
- Author: Andrei Makarov
- Relates: RFC 0010, RFC 0020, RFC 0060, RFC 0117
- Requires: RFC 0010, RFC 0117

## Summary

A host-language package (gem, npm package, crate, Hex app, or PyPI distribution) MAY ship pray input under a fixed directory layout. A consumer Prayfile MAY declare that package as a source with an allowlisted manager keyword. After install-root lookup, resolution reuses path-source package rules. Implementations choose the lookup and accept the package name as data.

## Motivation

Teams already distribute libraries through RubyGems, npm, crates.io, Hex, and PyPI. Shared inference input often lives next to that code. Path sources require a hand-written install path. Without a directory contract and allowlisted locators, each host ecosystem invents a different shape or copies trees by hand.

## Guide-level explanation

A publisher ships named prayer directories under `prayers/` at the package root:

```text
<package-root>/
  prayers/
    working-rules/
      working-rules.prayspec
      exports/...
```

A consumer names the host package as a source:

```manifest
prayfile "1"
source "kisko", gem: "kisko-guidance"
source "acme", npm: "@acme/agent-rules"
source "ops", crate: "acme-pray-ops"
source "team", hex: "acme_guidance"
source "ml", pypi: "acme-agent-rules"
source "local", path: "prayers"

compose "AGENTS.md" do
  pray "kisko/working-rules"
  pray "acme/security-basics"
  pray "local/project"
end
```

Optional `subdir:` overrides the directory under the install root (default `prayers`). A nested `Prayfile` inside the host package is for developing that package; install does not merge its compose lines into the consumer.

## Reference-level explanation

Key words follow RFC 2119.

### Layout

A host package that ships pray input MUST place each prayer as a path-source package directory under `<install-root>/<subdir>/`, where `<subdir>` defaults to `prayers`. Layout and naming rules match RFC 0117, including the reserved `v` plus digits folder names. Implementations MUST treat `<install-root>/<subdir>` as a path source directory after successful root lookup.

### Source keywords

`source` MAY use exactly one of these manager keywords: `gem`, `npm`, `crate`, `hex`, `pypi`. The keyword value is the host package name string for that manager. Implementations MUST reject values that cannot be passed as a literal package name or used as a single installation directory name. npm also accepts the package manager's scoped `@scope/name` form. The inferred source `kind` MUST be that manager name. The source `url` MUST be the package name string.

`subdir:` MAY appear with a manager keyword. When omitted, implementations MUST use `prayers`. `subdir` MUST be a single relative path segment or a relative path without `..` or absolute roots. A portable path uses forward slashes and excludes drive prefixes, backslashes, control characters, and Windows-reserved punctuation. Path safety follows RFC 0033 and existing source path rules.

A `source` line MUST NOT combine a manager keyword with `path:`, `git:`, or a positional registry/git URL.

### Resolution

Implementations MUST locate the host install root for each source needed by resolution. An unused declaration requires no installed host package. For a required source, implementations MUST locate the install root for `(kind, package name)` using a first-party probe for that kind, then join `subdir`. Missing tools, missing packages, or a missing prayers directory MUST fail with an error that names the manager and package. Package selection under that directory MUST follow path-source rules (RFC 0117). Cargo lookup MUST use the installed, locked project dependency graph and fail when multiple packages have the requested name. PyPI lookup uses the distribution's package directory under the reported install location and requires a lowercase module directory with underscores for distribution-name separators.

Implementations SHOULD expose an internal source-root locator registry so each allowlisted kind is a registered probe. Install MUST NOT execute Prayfile-defined probe scripts, shell command strings, or host-language snippets as locator definitions.

### Lockfile

`[[source]]` MUST record `kind` as the manager name and `url` as the package name. When the probe reports a host package version, implementations MUST record that version in `revision`. Prayer package identity remains `tree_hash`. A resolved host prayer MUST use a portable `artifact` of the form `host:<kind>:<host-package>/<subdir>/<prayer-directory>`.

### Non-goals

Implementations MUST NOT auto-scan every language dependency for a `prayers/` folder. Implementations MUST NOT merge a nested host-package `Prayfile` compose graph into the consumer. Host registries are not a replacement for pray distribution (RFC 0060).

## Implementation notes

Reference CLIs: parse manager keywords in three implementations; `SourceRootLocator` (or language equivalent) with injectable probes for tests; wire into package-root resolve beside `path`.

## Security considerations

The host manager selects the install root. A package-manager link may identify that root. From that root onward, implementations MUST reject symlinks in declared directories and files. Probes accept package names as data and MUST NOT evaluate code from the Prayfile. The reference CLIs use `bundle info`, `cargo metadata --frozen`, and `pip show` from the active tool environment. Run host-source resolution in trusted projects because those tools can load project configuration.

## Registrar

Prayfile source keywords: `gem`, `npm`, `crate`, `hex`, `pypi`, optional `subdir` with those kinds. Lock source kinds: `gem`, `npm`, `crate`, `hex`, `pypi`.

## Drawbacks

Five manager probes add host-tool coupling and CI seams. Consumers must still declare sources explicitly. Packages that omit `prayers/` from the published file list fail at resolve.

## Rationale and alternatives

Rejected: auto-discovering every Gemfile or package.json dependency with `prayers/` (non-deterministic across hosts). Rejected: merging nested Prayfile compose (ownership and merge conflicts). Rejected: user-defined probe plugins in the manifest (breaks the non-executable Prayfile). Rejected: only documenting `path:` into `node_modules` or gem paths (works, but hides the install-root contract).

A plain `path:` source to an already-known install root remains valid.

## Prior art

RFC 0117 path sources. Bundler/Cargo/npm lock exact host versions while a separate tool consumes files from the install tree. Federation `TransportAdapter` (RFC 0104) is prior art for registries of adapters, not for Prayfile source kinds.

## Unresolved questions

Whether yarn/pnpm/bun layout differences need normative text beyond "find the package directory". How to identify the PyPI module directory when the import name differs from the distribution name.

## Future possibilities

Additional allowlisted managers (Composer, Go modules, NuGet, Maven/Gradle) with the same layout. Optional declarative extensions that stay non-executable.
