# Host package source audit and pressure measurements

## Participants

- Andrei Makarov (@amkisko)

## Decisions

Reviewed all 53 paths in the incoming diff against HEAD ab2bf77, including the
13 untracked paths. The review covered the RFC and registrar, command syntax
and formatting, source resolution and upstream paths, lockfile provenance,
diagnostics, and tests for Rust, Ruby, and npm.

The data path runs from Prayfile through an allowlisted host-manager lookup,
a checked installation directory, and the path-source reader to the rendered
output and lockfile. The manifest declares what to use, the host environment
provides installed bytes, and the lockfile records what was accepted. A new
resolution rebuilds the in-memory lookup index from the installed graph. A
missing install remains a resolution error. The audit covered contracts,
lineage, local application security, boundaries, terminal use, privacy,
identification, availability, and resources. The changed path adds no
database, worker, service observability, HTTP identity, browser control,
tenant data, or model execution. It crosses the filesystem and subprocess
interfaces and leaves CLI artifact packaging on the existing build path.

## Effects

- High confidence, medium impact, observed resolution error. Cargo's initial
  workspace-only query omitted a locked path dependency. Resolve from the
  full frozen graph. Fail with the requested package name when the graph
  has multiple matching packages. The regression test builds a two-package
  graph using `cargo generate-lockfile --offline`.
- High confidence, medium impact, confirmed local boundary mismatch in the
  original host directory selection. A host installation could supply a
  linked prayers directory, and the package reader started its checks below
  that directory. Check each declared directory from the manager-selected
  root and keep a manager/package error for missing directories. Accept
  npm workspace links when the manager uses them as the install root. The
  Rust boundary test observes the rejection of a fixture directory link.
- High confidence, medium impact, observed lockfile data disclosure and
  portability defect. A Rust lockfile stored the synthetic installation's
  absolute path, and the npm lockfile normalizer likewise preserved roots
  outside the project. Ruby could encode a checkout-relative route to the
  install. Lock artifacts now record host kind, package, and package-relative
  directory. The tree hash still identifies content. Package versions and
  source names are declared dependency data. Lockfiles contain no new
  machine identifier, and these probes add no telemetry destination.
- High confidence, medium impact, observed parser and manager mismatch. A
  positional URL alongside a host keyword was silently ignored. All parsers
  reject that combination, symbol-valued host names, malformed package
  names, and nonportable subdirectories. Resolve a Bundler gem from the
  project's own frozen Gemfile, including when the Ruby CLI itself runs in
  a different bundle. Parse PyPI metadata by field and require the
  distribution's own module directory.
- High confidence, medium impact, measured process fan-out. The original
  resolver probed unused declarations and repeated the same package lookup
  across aliases. The first Ruby change reduced 10 calls to one for aliases
  and unused declarations. Ten distinct crates still made ten full metadata
  calls. Cache one Cargo index per resolution pass and reuse it across
  distinct sources. Indexing costs one scan of Cargo's reported graph and
  one indexed lookup per requested crate. Rust also uses one context for
  the upstream planning and refresh passes.

The person-facing surface is the CLI. Local install reports, an unknown
package, a missing prayers directory, and lock replay were exercised. An
error identifies the requested source and the project stays in place. The
tool calls run synchronously. Terminal width, screen-reader use, Windows
execution, and public registry availability were outside the local run.

### Pressure measurements

Run on Darwin arm64 on December 2, 2026, from about 11:55 to 12:19 EET. Build with
`cargo build --release --locked -p pray-cli --bin pray` and
`cargo build --release --locked -p pray-bench --example compat_bench`.
Rust 1.99.1, Ruby 4.0.7, and Node 22.14.0. The comparison for new host paths
uses the incoming diff. The ordinary path comparison uses HEAD ab2bf77.

`ruby scripts/pressure-bench.rb --self-test` passed. A stage reader also
verified four distinct synthetic p95 values, 9.5/100584.04/20/4714.04 us, and
kept them distinct from 3.5 ms wall and 2.25 ms CPU totals. The direct Ruby
compat harness produced separate parse, resolve, render, and lock p95
series. The ordinary comparison used 50 iterations, five warmups, and
three alternating samples for each build and each load of 1, 10, and 100.
Both paired runs produced 54 samples each. Every sample agreed on the
rendered digest within its load. Input and
output bytes at load 100 were 25,523 and 4,899 on all paths.

The targeted probes used local Cargo workspaces or npm install directories
with 1, 10, and 100 declarations. Rust and Ruby ran `pray plan`. npm ran
its public resolve and render functions. Each probe ran one warmup, then
three paired samples in alternating order. The expensive unit was a real
`cargo metadata` child process. The wrapper counted calls and `wait4`
measured CPU and maximum resident memory for the process invocation.
RSS is process-lifetime data. CPU time is the energy proxy. Network is
outside the local fixture. No network bytes or energy in joules were
measured.

At load 100, these are original to fixed medians of wall milliseconds.
All nine Cargo pairs reduced the metadata count from 100 to 1.

1. Rust, aliases of one crate, 2646 to 328 ms.
2. Ruby, aliases of one crate, 3025 to 505 ms.
3. npm, aliases of one crate, 2966 to 498 ms.
4. Rust, one crate used and 99 declarations unused, 2807 to 355 ms.
5. Ruby, one crate used and 99 declarations unused, 2841 to 459 ms.
6. npm, one crate used and 99 declarations unused, 2891 to 469 ms.
7. Rust, 100 distinct crates, 4086 to 316 ms.
8. Ruby, 100 distinct crates, 4144 to 534 ms.
9. npm, 100 distinct crates, 3949 to 489 ms.

Three controls used 100 npm packages and made zero Cargo calls on both
revisions. Median wall values were 246 to 256 ms in Rust, 495 to 443 ms
in Ruby, and 383 to 414 ms in npm. The ordinary path ceiling check also covered all three
implementations. At load 100 with distinct crates, process CPU medians
fell from 3217 to 91 ms in Rust, 3476 to 288 ms in Ruby, and 3255 to 271 ms
in npm. Rust's process peak RSS rose from 19.5 to 38.5 MB for this fixture.
Ruby's fell from 46.7 to 38.5 MB and npm's from 79.8 to 76.2 MB. Input was
38,902 bytes in both revisions. Rust and Ruby plan output byte counts
matched across revisions.

`PRAY_PRESSURE_SAMPLES=3 make pressure-bench PRESSURE_ARGS=--gate`
exceeded 16 ceilings on the first run and 17 on the repeat at loads 1 and
10. The alternating HEAD comparisons reproduced the original 16 failures
and varied near the resolve p95 thresholds. The second gate also exceeded
the Ruby RSS ceiling at load 1. There is no ceiling at load 100.
The ceiling file keeps its current values. This episode exercised 36
implementation, workload, and load combinations. Two optimization rounds
were completed, below the ten-round threshold for accepting a new ceiling.

### Validation

- The parser and host directory regression tests failed on the incoming
  diff. The provenance test first observed a machine-specific lock artifact.
  A separate Bundler fixture reproduced the nested bundle error before
  using the unbundled child environment.
- `cargo test`, `cargo clippy`, `cargo fmt --check`, `git diff --check`,
  and `make loc-check` completed successfully. Rust passed 623 tests, with
  11 ignored. The LOC check reported 140 warnings and no failures.
- `npm test --workspace pray-core --workspace pray-cli` passed 268 core and
  71 CLI tests. `npm run lint --workspace pray-core` passed. The standard
  `npm run test:workers-parse --workspace pray-core` could not fetch esbuild
  in this environment. A local `bun build npmjs/pray-core/src/parse.ts
  --target browser --format esm` build and import parsed a scoped npm
  source successfully.
- `bundle exec rspec` passed 395 examples under Ruby 4.0.7. The changed Ruby files passed
  `bundle exec rubocop --cache false --format simple`.
- `make size-check` passed all five limits. The base sizes were 8,943,472
  Rust bytes, 119,296 gem bytes, 133,537 packed npm bytes, 575,583 unpacked
  npm bytes, and 339 npm entries. The fixed sizes were 8,976,832 Rust bytes,
  122,368 gem bytes, 137,344 packed npm bytes, 590,841 unpacked npm bytes,
  and 345 npm entries.
- Each CLI installed local packages from all five managers with
  `pray install --offline` and replayed the lock with
  `pray install --locked --offline`. The three CLIs agreed on source and tree hashes for all five prayers. All three
  CLIs refused replay after changing the npm host version alone.
- Localhost test servers needed an execution environment with loopback
  bind permission. The initial isolated runs reported EPERM on those tests.

## Next

- Recalibrate ordinary path ceilings with an agreed machine and iteration
  count before using them as a release gate. There is no accepted host
  ceiling ratchet from this run.
- Check hosted package archive layouts and Windows package-manager behavior
  before advancing RFC 0122 from Experimental.

## Source

- [RFC 0122](../../rfcs/0122-host-package-prayers.md)
- [Host package layout](../repository-layouts.md#host-package)
- [Rust resolution regressions](../../crates/pray-core/tests/host_package_boundaries.rs)
- [Compatibility pressure harness](../../scripts/pressure-bench.rb)
- [Pressure ceilings](../../scripts/pressure-ceilings.json)
