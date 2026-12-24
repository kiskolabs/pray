# pray-cli

Ruby `pray` CLI and library for [Prayfile](https://pray.kisko.dev): a package manager for the language placed before inference.

Resolve, lock, render, verify, and publish shared instructions, policies, templates, and related input as versioned packages. Consumes path, git, and registry distribution points. The installed executable is `pray`.

**Website:** [pray.kisko.dev](https://pray.kisko.dev)

**Maintainer:** Andrei Makarov ([contact@kiskolabs.com](mailto:contact@kiskolabs.com))

**Repository:** [kiskolabs/pray](https://github.com/kiskolabs/pray)

**Package:** [rubygems.org/gems/pray-cli](https://rubygems.org/gems/pray-cli)

**Community docs:** [CHANGELOG.md](CHANGELOG.md) · [LICENSE.md](LICENSE.md) · [SECURITY.md](SECURITY.md)

## Install

```bash
gem install pray-cli
```

From this repository:

```bash
cd rubygems/pray-cli
bundle install
bundle exec pray version
```

## Redistribution

List `LICENSE` or `LICENSE-<suffix>` in `spec.files` when declaring a license. Publication requires an identifier, an author or copyright statement and a source URI for declared conversions and forks. Use `--strict` to detect omitted notices. Review the [redistribution checklist](https://github.com/kiskolabs/pray/blob/main/docs/package-licenses.md) before publishing.

Run `pray license` offline after installation. To withdraw a release from new installations, run `pray yank sample/base 1.0.0 --root ./prayers`. Add `--undo` to restore it. Existing locks may retain that version.

## Library vs CLI

`require "pray"` loads the core library and does not define `Pray::CLI`.

`require "pray-cli"` (or the `pray` executable) loads the library plus CLI dispatch.

```ruby
require "pray"

manifest = Pray.parse_manifest(File.read("Prayfile"))
project = Pray.resolve_project
```

Both `Pray::Publish.publish_to_root` and `Pray::Publish.publish_to_server` check all selected packages before delivery. Pass `mode: :strict` to catch omitted files or `mode: :metadata` to permit an identifier without packaged text. The default is `:standard`.

The release build and its tests use `libdeflate-gzip` (`libdeflate-tools` on Ubuntu or `libdeflate` on Homebrew). Installing and running the gem requires no external gzip tool.

## Commands

Core workflow:

```bash
pray init
pray install
pray update --dry-run --diff
pray update --expect "$PLAN_ID"
pray plan
pray verify
pray drift
pray manifest
```

Package management:

```bash
pray add sample/base "~> 1.0" --path packages/base
pray remove sample/base
pray update
pray unlock sample/base
pray list
pray search base --source default
pray license
pray tree
pray explain sample/base
pray outdated
```

Package authoring:

```bash
pray prayer init
pray package --strict
pray publish --strict --dry-run --root ./prayers
```

Auth, trust, and federation:

```bash
pray login --server URL --email EMAIL --passkey-key PATH --credential-id ID
pray confess sample/base --accepted
pray sync --root PATH --peer URL
pray trust list
pray trust show
pray trust add-key KEY --match-prefix PREFIX
pray trust check [SOURCE]
```

Maintenance:

```bash
pray render
pray format
pray clean
```

Deferred in this release (clear unsupported errors): `pray_ssh` sources, `serve --stdio`, confess/sync over `pray+ssh`, trust `--host-key` for `pray+ssh`.

Git sources clone into `.pray/cache/git`, discover distribution roots at `v1/packages` or `prayers/v1/packages`, and resolve packages through registry metadata.

Local publish writes `v1/index.json`, package metadata, and `.praypkg` artifacts. `serve` exposes the distribution tree over HTTP, including federation discovery and sync endpoints.

## Layout

```
lib/pray/
  literal.rb       Prayfile and prayspec literal parser
  manifest.rb      Prayfile parser and model
  package_spec.rb  prayspec parser
  lockfile.rb      Prayfile.lock read/write
  resolve.rb       dependency resolution
  render.rb        target rendering and skill materialization
  verify.rb        verify and drift checks
  registry.rb      HTTP and local registry resolution
  archive.rb       .praypkg archive read/write (requires tar and zstd)
  cli.rb           command dispatch
```

## Tests

```bash
make lint
make test
```

`make test` runs the parallel suite and the seeded property and invariant checks.
`make mutate` checks those subjects against operator edits.

Coverage-gated parallel run:

```bash
POLYRUN_COVERAGE=1 bundle exec polyrun parallel-rspec --workers 5 --merge-failures
```

From the repository root:

```bash
make ruby-test
```

## Compatibility

Manifest hashing, lockfile fields, pray markers, and tree hashes match the Rust reference for path-based projects. Registry resolution uses HTTP or a local distribution tree with `v1/packages/*.json` metadata.
