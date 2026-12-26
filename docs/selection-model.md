# Executable checks for Prayfile and prayspec

Run `make model-check` at the repository root with the Rust toolchain, the
bundle in `rubygems/pray-cli` and the npm workspace dependencies installed.
It builds the CLIs, runs the model and checks interoperability. A disagreement
fails the command. The [coverage guide](../spec/README.md) describes the
separate implementation suites.

## Resolution checks and existing locks

The [CLI regression checks](../usr/scripts/resolution-contracts.rb) run on all three clients.
They supplement the finite selection model with local archives, publication,
version ranges, disputed marker IDs, destination order and text analysis.

- A fresh wildcard selection skips prereleases. Pin an exact prerelease or use
  `"~> 2.0.beta", prerelease: true` as in RFC 0010. The clients normalize
  this form to `~> 2.0-beta` and compare against `2.0.0-beta` within major 2.
  On ordinary releases, `> 1.2` excludes the entire 1.2 line and `<= 1.2`
  includes it. The shared numeric tests stop at 9,007,199,254,740,991 per component.
- A legacy destination consumes declaration order. Changing that order can
  change both the manifest digest and the order of the rendered spans.
- A registry or tarball lock identifies the archive bytes separately from
  the package tree. For a path package the tree hash fills both fields.
  A cache hit needs the selected archive digest recorded at extraction and
  a matching tree. The local `.pray-artifact-hash` file is cache metadata.
  A direct tarball has no registry tree digest, so resolution unpacks the
  archive again before using its files.

Older registry and tarball locks can have the tree hash in both fields.
With the original distribution available, run `pray plan`, review the
sources and versions, then run `pray install` and inspect the lock diff.
Rebuild vendored copies with `pray vendor` where applicable. Test
`pray install --frozen --offline` before disconnecting if the source
supports offline replay. Frozen mode leaves a stale lock unchanged.
A locked upstream with a different digest requires a reviewed update.
Remote metadata held only in process memory is lost on exit.

## What counts as a valid selection

The [model](../usr/scripts/selection-model.rb) constructs a local catalog
with one ordinary release per package. Let R be the declared roots in
Prayfile order, E the required edges in prayspec and O the optional edges.
Each edge has a constraint. For reachability, ignore its label. E+ denotes
paths containing at least one required edge.

```text
S = set(R) union { v | some u in R has (u,v) in E+ }
active = { (u,v,c) in E union O | u in S and v in S }
valid = every v in S exists
        and no v in S has (v,v) in E+
        and every root satisfies its pin
        and for every (u,v,c) in active, version(v) belongs to c
```

S is the least set containing R and closed under required edges. Optional
edges constrain a selected target without adding it to S or closing a
required cycle. The model calculates reachability and uses a finite table
of accepted versions independently of the production queues and parsers.

For example, let A require B at `~> 1.0` and pin B at `1.0.0`. Both root
orders must succeed. Changing the edge to `~> 2.0` must reject both orders.
Making B implicit removes its output while keeping it in the lock. Making
that edge optional as well removes B from the selection.

A successful fresh install must lock exactly the selected names and versions.
The test checks managed owners and bodies in declaration order. On a
resolution error it expects exit 3 and neither lock nor destination.
The shared dependency examples vary the number of parents. A separate
Rust test counts resolver calls for a missing shared target. Each distinct
name needs at most one lookup for this workload.

When an existing destination changes, the managed blocks must follow
the new declaration order. The [patch tests](../crates/pray-core/src/render.rs)
check every nonempty ordering of up to three distinct blocks against
every new ordering containing all the old blocks. The result must keep
the local prefix and suffix, and replay must leave it unchanged. The
[span matrix](../usr/scripts/span-model.rb) additionally checks text between
blocks, unknown markers, retirement and reintroduction.

See [core formats](../rfcs/0010-core-formats.md#16-version-constraints),
[prayspec](../rfcs/0011-prayspec-and-package.md),
[resolution](../rfcs/0020-resolve-and-lock.md) and the experimental
[optional referrals](../rfcs/0120-optional-dependency-referrals.md).
The tests use the zero-major caret behavior of the Rust and npm readers.
The examples cover a subset of the grammar. They do not establish completeness
of registry search, prerelease policy or all source choices.

## Multiple registry releases

The [registry model](../usr/scripts/registry-model.rb) enumerates a small
acyclic catalog. A choice for each package is either absent or one of its
published versions. The outgoing edges depend on that choice.

```text
f in product over p of ({absent} union releases(p))
S(f) = { p | f(p) != absent }
E(f) = union of required edges of release f(p) for p in S(f)
S(f) = set(R) union targets(E(f))
```

The last equality eliminates unused packages because the catalog is
acyclic. Every selected version must satisfy all applicable root and edge
constraints. For fresh choices the model excludes withdrawn versions.
The first catalog ranks feasible assignments by a compatible prior pin for C,
then by release tuples for A, H and C. This ordering is specific to these
fixtures. Only A, H and C have multiple versions.

For example, G requires A 1.0, which requires C 1.0. Starting with A 1.1
would allow C 2.0 and pull in X. Choosing C 1.5 instead would pull in Y.
For roots C, A, G the final lock must contain neither X nor Y.

The [CLI checks](../usr/scripts/registry-check.rb) build real archives in
a temporary local distribution. Each scenario starts cold. A second process
uses the warmed cache and lock for a frozen offline install. Checks compare
the selected graph, actual bodies, root order and refusal side effects.

### Relaxing a parent constraint

For fixed roots and a fixed catalog, let F(P) contain all feasible assignments
under required constraints P. If P' only widens one allowed version set, then
F(P) is a subset of F(P'). Each former witness still satisfies the new rule
with its original outgoing edges. This property concerns existence. It does
not require selecting the same witness when several are available.

H 1.0 requires C 1.0.0 and H 1.1 requires C 2.0.0. Keep C pinned to 1.0.0,
either explicitly or through D. Changing the pin on H from 1.0.0 to
`~> 1.0` must still permit H 1.0.0 in these tests. Pinning H to 1.1.0
must fail. Adding A must keep the compatible version of A when an
alternative would only tighten A's constraint on C.

### Multiple conflicts and changed dependencies

The second catalog, `SEARCH`, has nine names and 7,776 assignments including
absence. The model enumerates all combinations before comparing the CLI
result. Each positive example must have exactly one solution. Each negative
example must have none. The latter starts with a working installation of C.
A rejected change must preserve the lock and destination byte for byte.

- A 1.5 and 1.1 both require C 2 and X. A 1.0 requires C 1 and Y.
  B 1.1 requires C 2 and B 1.0 requires C 1. Pin C to 1.0.0. All six
  root orders must select both older parents, remove X and include Y.
- D and B can independently conflict with pinned M and C. G can pin B,
  so changing G may be the only way to select a compatible B.
- Z requires A 1.0.0. Choosing that release introduces Y, which requires
  M 1.0.0. For roots A, M, Z the provisional choices of A and then M
  become invalid on different passes.

The resolvers rebuild from the roots in parent-first order and reuse
packages with unchanged declarations. A late contradiction can trigger
another pass when a new pair of releases disagrees. Between parent changes
the same pair cannot trigger repeated rebuilds.

When all failures are empty registry version sets, search follows required
edges back to the parents, in name order at each target. It can reach an
ancestor through an exactly pinned dependency. An exact parent pin stays
fixed. For an exact root version, every explicit parent must either accept
that version or drop the edge. The search can change those parents together.
Otherwise ordinary search rebuilds after a single change. Temporary bounds stay
out of the declarations. An archive or source error stops this search.

The [branch checks](registry-search.md) cover newer releases, undoing
earlier choices, retrying after a peer changes and composing independent
graphs. They also cover the final attempt to combine observed release
pairs for explicit parents. The full four-parent enumeration runs separately
from `make model-check`. The search tracks failed choices per command
and can miss solutions requiring the same choice in a different context.
Failure of the CLI alone cannot establish that the graph has no solution.

The shared dependency tests count calls at 1, 10 and 100 parents.
For n exactly pinned roots with one unavailable shared release the budget
is n + 1 calls. Reselecting a shared root after late constraints permits
one extra call. If n roots each need one lower release to accept an exact
shared pin, the test expects 2n + 2 calls. Each root is resolved twice and
the shared target is checked twice. These counts do not measure bytes.

### Withdrawal and offline installation

The withdrawal check starts with a compatible lock and then withdraws
its selected release. A strict install must refuse. Ordinary frozen
installation must warn and keep the lock. Moving the project's registry
cache aside forces an offline miss. The local distribution's metadata
and archives must rebuild the cache under `--locked`.

The HTTP check uses a loopback listener and counts connections during a
cold offline install. It requires permission to bind a local port.
HTTP metadata lives in the process. A new process without metadata must
refuse offline resolution even when artifact files remain. The Rust SSH
test substitutes local programs for host discovery and session startup.

## Independent properties

For ordinary version triples v ordered lexicographically, the
[Rust tests](../crates/pray-core/tests/selection_properties.rs) check

```text
v in ~> M.m   iff v >= (M,m,0) and v.major = M
v in ~> M.m.p iff v >= (M,m,p) and (v.major,v.minor) = (M,m)
v in a,b      iff v in a and v in b
```

A fixed prefix also handles the largest representable major or minor.
The graph test enumerates all 2^9 directed graphs on three labeled vertices,
including loops. It compares cycle detection with positive-length reachability
and checks that a returned witness is closed and follows actual edges.

Adding indentation and a trailing comment in the generated positions preserves
the canonical Prayfile hash and the parsed prayspec. A quoted `#` remains
data. Exact file bytes still matter for approval of a reviewed update.

## Named updates and destination changes

The [catalog checks](../usr/scripts/update-scope.rb) start with a lock L and
advance two local Git catalogs independently. Let U initially contain just
the requested package. For each required edge (u, v, c) with u in U, add v
if L lacks v or its locked version does not satisfy c. Repeat until U stops
growing. Optional edges do not expand U. The fixtures check these properties.

- A path-only update preserves both Git revisions. A catalog update can
  advance the selected source. A second source can advance if its pinned
  revision lacks a release required by the new selection.
- For every retained package outside U, compare the complete locked record,
  including hashes. When a shared catalog drops or replaces its locked
  release, preview and apply must refuse without changing project bytes.
- The reviewed plan includes the changed dependency. Publishing a different
  matching dependency before apply invalidates the earlier plan ID. Replay
  the accepted result with an empty cache and the pinned Git repositories.

The [output checks](../usr/scripts/update-outputs.rb) use the applied bytes
as an independent reference. For each destination p, treat absence as a
distinct value. The expected summary is the set of p for which before(p)
differs from after(p). Compare ordinary, latest and diff previews with the
applied summary. A dropped tree member with local edits stays on disk.
The fork diff still names paths in the mapped tree. First import must reject
a differing file and accept identical bytes in both plan and install.

### Recovering a fork base

Both forms of fork need the exact old input B to combine local changes
with a new upstream. For a package, use the source, version, tree hash
and artifact hash in `package.upstream`. For a Git fork, use the declared
origin, locked commit, mapping and mapped tree hash in `package.git_upstream`.
A later version or the current branch tip does not establish B.

- [Package case](../usr/scripts/registry-check.rb). Clear the local
  registry cache and withdraw 1.0.0 from the fixture, leaving only 1.1.0.
  Recovery with the Git command, preview and update must each refuse
  without changing the manifest, lock, fork spec, content or destination.
  Restore the distribution with both releases. Preview must preserve those
  bytes. Update must produce the new content and pass offline frozen install.
- [Git case](../crates/pray-cli/tests/git_path_fork/protection.rs).
  Retain the old commit through cleanup and garbage collection. After
  cache loss, restore it from the origin or a local repository or bundle
  containing that commit. Reject a different base or changed mapping.
  Recovery is cache-only. It must not advance the pin or update the fork.

See [RFC 0114](../rfcs/0114-package-upstream.md) and
[RFC 0123](../rfcs/0123-git-path-fork-upstream.md). These checks give no
guarantee that an external source will retain a release or commit.

## State transitions

- The [update checks](../usr/scripts/selection-transitions.rb) hold sources
  fixed and start each command with an empty cache. Local inputs and the lock
  supply the project state. Frozen install, strict verification, render check,
  ordinary install and preview must preserve the tested files. Readers must
  agree on the plan identifier for the same bytes. An unchanged approved update
  preserves those bytes. A subsequent manifest edit invalidates that approval.
- The [render checks](../usr/scripts/render-transitions.rb) vary a recognized
  span between old, fresh and independently edited content, with and without
  surrounding local text. Check mode only accepts the fresh result and must
  preserve bytes. Installation replaces old content, accepts fresh content and
  refuses a conflicting edit without changing the lock or destination.
- The [multi-span checks](../usr/scripts/span-model.rb) vary two active
  bodies independently and retire a third, unchanged or edited. The expected
  result keeps local CRLF bytes, an unknown block including blank lines,
  and a footer with no final newline. Any active conflict aborts the whole
  change. Frozen installation can preserve an orphan while strict verification
  reports it. If the retired package returns, a divergent orphan must survive
  a refused install. Matching bytes allow adoption.
- The [recovery checks](../usr/scripts/recovery-check.rb) materialize two
  writes at successive journal and disk boundaries. Before commit the expected
  result is the initial state. After commit it is the new state. For n writes
  and k completed undo records, the next undo index is n - 1 - k with k < n.
  A partial last record does not commit. Invalid undo order and conflicting
  edits require exit 5 and preservation of the journal and tested files.
  For repeated pending writes to one path, the predecessor's recorded result
  must match the next saved input before any file is restored. Absence is an
  explicit null. An omitted snapshot must not authorize file removal.
  During a live transaction, let i and j be consecutive changes to the same
  path, even if other paths change between them. Require H(before_j) =
  after_hash_i before recording j, where H(absent) = null and H(bytes)
  is the tagged SHA-256 digest. The [cross-process checks](../scripts/check-write-recovery.rb)
  insert a local edit between changes, save it after refusal and recover
  with a different implementation. They also terminate a real writer.
  For a live change from B to A, move the existing file into private
  recovery storage when B is present. Let M be the bytes actually moved.
  Discard M only when M = B. On mismatch, link M back at a vacant
  destination or keep both files if another writer claimed the name.
  Publish A by exclusive link, or verify absence for removal. A known
  refusal before publication cancels the last pending entry with its
  undo index. Equality with A alone cannot establish who wrote it.
  The cancellation applies only to a forward write. Undo must leave
  its entry pending on failure.
  After interruption, restore a held file to an empty name before
  applying the journal rules. A differing occupant blocks recovery.
  If a process stops before recording a refusal, the journal cannot
  distinguish identical writes or attribute absence to a writer.
  This model assumes stable parent directories and private recovery
  state. Readers can observe a missing name. It excludes later writes
  through already open file descriptors.
- With a pending journal J and project bytes P, a check or update preview
  must return 5 and leave (P, J) unchanged. The fixture then runs `plan`
  to recover and retries each of the five commands on the restored project.
  A check can take a temporary owner in an initialized project. Without a
  write-state directory, it does not exclude a concurrent first writer.
- The [owner checks](../usr/scripts/owner-check.rb) use a reaped process
  on the local host. On Unix, a dead owner allows recovery only after
  acquiring its claim. A dead claim can itself be reclaimed. A live claim,
  a live or foreign owner and malformed records must block the install.
  These tests do not establish Windows behavior or power-loss durability.

See [markers](../rfcs/0030-render-markers-ownership.md),
[ownership](../rfcs/0031-ownership-and-generated-output.md) and the experimental
[adoption](../rfcs/0121-managed-span-adopt-if-identical.md),
[preview](../rfcs/0125-update-preview.md) and
[conformance](../rfcs/0100-conformance.md) proposals.

## Reproduce and reduce a failure

The default property seed is 1. Keep the seed, case count, tool versions and
revision alongside a failure. After building, narrow the run as needed.
The first listed CLI writes the initial lock for the update checks.

```sh
PROPTEST_RNG_SEED=42 PROPTEST_CASES=2048 cargo test --locked -p pray-core --test selection_properties
ruby usr/scripts/selection-check.rb ruby
ruby usr/scripts/selection-check.rb --transitions npm rust ruby
ruby usr/scripts/lock-matrix.rb local selected cross compatible missing replaced all
ruby usr/scripts/lock-matrix.rb file tree prune compose
ruby usr/scripts/lock-matrix.rb package-base owner recovery reconcile
ruby usr/scripts/lock-matrix.rb registry spans
ruby usr/scripts/lock-matrix.rb branches search
ruby usr/scripts/lock-matrix.rb downloads
ruby usr/scripts/lock-matrix.rb parents withdrawal offline recovery
cargo test --locked -p pray-cli --test install_ssh_stdio offline_install_never_probes_an_ssh_registry
cargo test --locked -p pray-core --lib shared_dependency_
ruby scripts/check-write-recovery.rb
```

Reduce the failing input while preserving the disagreement. Check the RFC
before changing an expectation. Record a minimal graph in
[graphs.json](../fixtures/resolver/selection/graphs.json) or retain a minimal
state trace or property counterexample. Demonstrate the failure first, fix the
implementation, then rerun the focused test, the matrix and affected suites.
Agreement between implementations alone cannot settle an ambiguous rule.

## Compare costs

Calibrate first. For each revision use the same host, toolchains, load order,
warmup, iterations and sample count. Save the two reports separately.

```sh
ruby scripts/pressure-bench.rb --self-test
export PRAY_BENCH_ITERATIONS=50 PRAY_BENCH_WARMUP=5
PRAY_PRESSURE_SAMPLES=3 make --silent pressure-bench PRESSURE_ARGS='--gate --json' > before.json
PRAY_PRESSURE_SAMPLES=3 make --silent pressure-bench PRESSURE_ARGS='--gate --json' > after.json
ruby usr/reports/pressure-delta.rb before.json after.json
ruby rubygems/pray-cli/benchmarks/parent_search_bench.rb
ruby rubygems/pray-cli/benchmarks/parent_search_bench.rb --prior-pin
ruby rubygems/pray-cli/benchmarks/disjoint_search_bench.rb
cargo build --release --locked -p pray-cli
ruby usr/scripts/lock-matrix.rb pressure
ruby rubygems/pray-cli/benchmarks/reconciliation_search_bench.rb --adjacent
make size-check
```

A ceiling failure returns nonzero and still emits the report. Check
`gate_failures` in both reports. The comparison rejects mismatched workloads,
byte counts and output digests. It returns the difference of sample medians
(after minus before) in each series' original units. Inspect the raw spread.
Stage timings are per-run p95 values. Wall and CPU time cover the workload,
and peak RSS covers the process lifetime. Network cost is outside this probe.
Only loads and series in [the ceilings](../scripts/pressure-ceilings.json)
have absolute limits. Keep performance measurements separate from the
deterministic lookup count and correctness checks. A partial proposal
keeps limits for unmeasured implementations, loads and series. With
`--gate --propose --write`, a failed gate leaves the limits file unchanged.
The [current limits](issues/20261226064441_release-timing-and-staged-crates.md)
bind the legacy fixture to 50 measured iterations and five warmups. The
gate checks these inputs before launching a probe. Use `--json` alone
for observations with different workloads. A separate limits file can
be selected with `PRAY_PRESSURE_CEILINGS`. The historical 15-iteration
ladder and the current workload have different time totals.

The [parent search benchmark](../rubygems/pray-cli/benchmarks/parent_search_bench.rb)
uses in-memory registry metadata. The two highest releases of every parent
reject the shared pin. The third accepts it. With `--prior-pin`, the locked
and newest releases reject the pin and only the middle release accepts it.
Every iteration checks 3n + 2
lookups, declaration order, restored constraints and versions for n equal to
1, 10 and 100. Timings include selection and validation. Archive retrieval,
parsing, rendering and lock writes are outside this measurement.

The [independent groups benchmark](../rubygems/pray-cli/benchmarks/disjoint_search_bench.rb)
solves 1, 10 and 20 copies of the A, B, E graph in memory. It reports
process CPU milliseconds per solve and p95 elapsed milliseconds. Each
solve checks the selected versions, root declarations and 14-call budget
per group. Both Ruby benchmarks use `PRAY_BENCH_WARMUP` and
`PRAY_BENCH_ITERATIONS`, defaulting to 5 and 50 respectively.

The [CLI pressure check](../usr/scripts/registry-pressure.rb) publishes a
local catalog with those same three parent releases. Build the ordinary
CLIs first as for `make model-check`. This check uses the release Rust
binary. Each JSON line records a fresh install and its frozen offline replay
in milliseconds, including process startup. The check rotates the three CLIs
over three repetitions per load. Each fresh install has a private project
and cache. The operating system may cache files between runs. Publication,
fixture setup and checking the resulting files are outside both timers.
Any incorrect graph, rendered content or frozen rewrite fails the check.

The adjacent-span benchmark removes all separators between recognized
blocks, checks the exact repaired output on every iteration and reports
timings at 10, 100 and 1,000 spans. Run it separately because the ordinary
render benchmark composes a fresh destination without reading an old one.
