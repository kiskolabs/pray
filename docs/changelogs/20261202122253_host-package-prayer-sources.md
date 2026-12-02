# Host package prayer sources

## Participants

- Andrei Makarov (@amkisko)

## Decisions

Let people reuse prayers shipped inside installed language packages without
writing an installation path into Prayfile. RFC 0122 defines experimental
`gem:`, `npm:`, `crate:`, `hex:`, and `pypi:` sources with optional
`subdir:`. The default content directory is `prayers/`.

## Effects

Rust, Ruby, and TypeScript resolve the host package through the active
package-manager environment and use the path-source rules inside the
installation directory. Required sources are looked up on demand. A
resolution pass shares the frozen Cargo graph across crate sources.
Prayfile.lock records portable host artifact references and stores the host
version when the lookup reports one.

To exercise the CLI, put a prayer under an installed package's
`prayers/` directory, add a host source as shown in the repository layout
guide, and run `pray install --offline`. Run
`pray install --locked --offline` to verify the result against the lock.

Users encounter the change in Prayfile, command diagnostics, and the
lockfile. The CLI reports a missing package or prayers directory by
manager and package name. The audit record contains the test results and
pressure measurements.

### Verification

- `cargo test --workspace --locked` passed. The fixture repositories used
  unsigned commits to isolate the tests from the local 1Password signer.
  `cargo llvm-cov --workspace --summary-only --fail-under-lines 65`
  passed with 75.35 percent line coverage.
- `cargo clippy --workspace --all-targets --all-features --locked -- -D
  warnings`, `cargo fmt --all --check`, `cargo machete`, `make loc-check`,
  and `PRAY_NO_VERSION_CHECK=1 target/release/pray drift` passed.
- `make lint` and `POLYRUN_COVERAGE=1 bundle exec polyrun parallel-rspec
  --workers 5 --merge-failures` passed in the Ruby CLI. The committed
  spec path list includes the new test file.
- `npm run test:coverage --workspace pray-core` passed 268 tests at
  77.11 percent line coverage. `npm test --workspace pray-cli` passed 71
  tests. Both workspaces passed `npm run lint`, `npm run test:bun`,
  `npm run test:deno`, and `npm run test:workers-parse`.
- `make size-check` passed for all three packages. The release changelog,
  coordinated version, registry status, and RubyGems environment tests
  under `scripts/release/` passed.
- `npx --yes jsr publish --dry-run --allow-dirty` passed for both npm
  packages. The CLI package succeeded on a sequential retry after the
  shared tool download finished.

## Source

- [RFC 0122](../../rfcs/0122-host-package-prayers.md)
- [Host package layout](../repository-layouts.md#host-package)
- [Engineering audit and pressure measurements](../issues/20261202121536_host-package-source-audit.md)
- [JSR dry run download race](../dependencies/20261202122854_jsr-shared-download-race.md)
