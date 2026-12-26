# Repository layouts

Pray uses `prayers/` for local prayer sources and for a published catalog. Which folders you add depends on whether this project also publishes.

`prayers/v1/packages/` holds catalog metadata. Author prayers in named directories under the path source.

## Consumer

Keep local prayers under a path source. `pray prayer init` defaults to `prayers/<name>/`; an author-chosen path such as `guidance/` remains valid.

```text
Prayfile
prayers/notes/
  notes.prayspec
  exports/notes.md
```

```text
source "local", path: "prayers"
pray "local/notes"
```

The name `v1` is reserved. There is no catalog until you publish.

## Publisher

Keep those sources beside `prayers/v1/`. Run `pray prayer init` and `pray repo init` in the same project. A catalog of many prayers uses the same tree: one named directory per prayer.

```text
Prayfile
prayers/notes/
prayers/prayer-publisher/
prayers/v1/
```

```text
source "local", path: "prayers"
publish "prayers", path: "prayers"
pray "local/notes"
```

A declaration may still use `path:` when the package token is not under a path source, for example `pray "kiskolabs/prayer-publisher", path: "prayers/prayer-publisher"`.

Use `namespace/name` for registry packages. Put [licenses and notices](package-licenses.md) in each package directory and list them in `spec.files`. A repository-level license outside the directory stays outside the archive.

Add `spec.version` before `pray package` or `pray publish`. Git install of this repository reads the published catalog under `prayers/v1/`.

Do not add a second top-level source folder. `packages/`, `dist/`, and `shared/` are ordinary names in other tools and are not pray source conventions.

## Host package

A gem, npm package, crate, Hex app, or PyPI distribution may ship the same prayer layout under its install root. The consumer declares the host package as a source (RFC 0122). Nested `Prayfile` compose in that package is not merged into the consumer.

```text
<package-root>/
  prayers/
    working-rules/
      working-rules.prayspec
      exports/...
```

```text
source "kisko", gem: "kisko-guidance"
source "acme", npm: "@acme/agent-rules"
source "ops", crate: "acme-pray-ops"
source "team", hex: "acme_guidance"
source "ml", pypi: "acme-agent-rules"
pray "kisko/working-rules"
```

| Keyword | Kind | Install-root probe |
|---------|------|--------------------|
| `gem:` | `gem` | Installed gem in the frozen Bundler project |
| `npm:` | `npm` | `node_modules` package directory |
| `crate:` | `crate` | Unique crate in the installed graph reported by `cargo metadata --frozen` |
| `hex:` | `hex` | Mix `deps/<app>` |
| `pypi:` | `pypi` | Matching module directory in the environment reported by `pip show` |

Optional `subdir:` selects a directory under the install root. The default is `prayers`. Activate the intended package-manager environment before running `pray`. Host metadata tools can load project configuration, so resolve these sources in projects you trust. A plain `path:` source to a known install tree remains valid.

## Standalone package

`pray prayer init` without a Prayfile writes a versioned package in the current directory.

See [static-distribution.md](static-distribution.md) for the files inside `v1/`.
