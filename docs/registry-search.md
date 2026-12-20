# Registry search after a version conflict

Use the [selection checks](selection-model.md) for setup and reproduction.
[RFC 0020](../rfcs/0020-resolve-and-lock.md#35-resolver-behavior) gives a
compatible lock preference. These examples test the search when the initial
choices cannot satisfy all required dependencies.

## A finite oracle

The [Rust test](../crates/pray-core/src/resolve_catalogs.rs) gives each
parent A and B two releases. Each release independently requires one
version of C and one version of D. Write these requirements as pairs
A(i) and B(j), where every coordinate is 0 or 1. An optional root pin
fixes D to 0. For a fixed catalog, the set of feasible parent choices is

```text
F = { (i,j) | A(i) = B(j) and (D is free or A(i).second = 0) }
```

Four pairs of bits give 256 catalogs. Varying the pin, two prior preferences
per parent and two root orders gives 256 * 2 * 4 * 2 = 4,096 cases.
The prior preferences are selector inputs. They need not be jointly
realizable as a previous lock. The test enumerates the four parent pairs
independently, requires rejection exactly when F is empty, and checks
membership and both selected dependencies after success. The lookup
budget of 35 is the observed maximum for this domain.

With a third parent E, leave D free and use the root order A, B, E.
The independent check enumerates all eight parent assignments.

```text
F = { (i,j,k) | A(i) = B(j) = E(k) }
```

Six releases give 4^6 catalogs. Eight prior preferences give 32,768
cases, including 10,592 with a solution. The observed maximum of 85
lookups is enforced during each resolution. All domains check the root
order and require that temporary constraints stay out of parent declarations.

With four parents A, B, E and F, all four selected pairs must be equal.
The regular test fixes no prior preference and requires every parent to
offer (0,0). Seven ordered pairs of releases per parent meet this condition,
giving 7^4 = 2,401 feasible cases with a maximum of 97 lookups. The full
test covers 4^8 catalogs times 16 prior preferences. It checks all 16
assignments per catalog, including cases with no solution. Of 1,048,576
inputs, 152,128 have a solution. The enforced maximum is 112 lookups.

The [Ruby check](../rubygems/pray-cli/benchmarks/choice_search_bench.rb)
also lets each edge disappear. For each parent one release can only
require version 1 or omit each dependency. The other can also require
version 2. Thus at least one assignment exists, even when some children
are absent. The check verifies every returned requirement, root order,
the exact set of reachable names and a budget of 88 lookups. It uses
3,000 draws from seed 48. This sample can contain repeated catalogs.
For four regressions it then injects an integrity error at each lookup
in turn. Every interrupted resolution must fail. A new search with the
original data must reproduce both the selected versions and the lookup
count. Timing excludes the interruption checks. Set
`PRAY_CHOICE_CASES=30000` to exercise a longer prefix of the same stream.

Run the regular tests and then the separate full enumeration from the root.

```sh
cargo test --locked -p pray-core --lib shared_dependency_ -- --nocapture --test-threads=1
ruby rubygems/pray-cli/benchmarks/choice_search_bench.rb
cargo test --release --locked -p pray-core --lib shared_dependency_four_parents -- --ignored --nocapture
```

## Counterexamples using real packages

The [CLI matrix](../usr/scripts/registry-branches.rb) publishes a separate
catalog and checks all six orders for each of three triples of roots.

- A 1.1 and B 1.1 disagree on C. Lowering A resolves C but requires D 2
  and adds X. With D pinned to 1, the compatible change is to lower B.
- Replace D in the manifest with E, which requires D 1. The contradiction
  can now appear after choosing the older A. The final lock must contain
  A 1.1 and B 1.0, with no X.
- With H pinned at 1.1, all three roots require C. Lowering A and then B
  still leaves a conflict. After restoring A, lowering B alone works. A
  record that B was tried while A was lower must allow this new attempt.
  The matrix also starts from an actual B 1.1 lock. Fixing A and B at
  their conflicting 1.1 releases must fail even when H can change.
- Lock H 1.0, then require C 2. Both H 1.0 and H 1.5 require C 1.
  Only H 1.1 works. An exact H 1.0 pin or withdrawal of H 1.1 must prevent
  the change. A compatible prior pin must survive when C 1 is requested.
  Locked and frozen installs must refuse a required lock change without
  rewriting the destination or lock.

A four-parent example has just one common pair, C 2 and D 1. The CLI
must find it from a cold start and after locking E and F at version 2.
In the latter case the new declaration order is F, E, B, A. Reinstalling
must change the relative order of the surviving blocks as well as insert
B and A. A separate catalog removes one edge from some releases.

For disjoint catalogs with disjoint package names and independent roots,
the feasible assignments of their union are the Cartesian product of the
component assignments. Each component here has one solution. An undo in
one component must preserve the solved choice in another. The CLI test
combines two copies. The [load checks](../crates/pray-core/src/resolve_branches.rs)
allow at most 14 resolver calls per copy at 1, 2, 10 and 20 copies. Each pass still traverses the graph.
The lookup budget does not bound total CPU time.

## Search and cache scope

After a conflict the resolver can probe versions above the current choice
and then below it. A strict upper bound moves each probe past the previous
candidate. The upper interval retains its lower bound so the selector
cannot silently return to the prior pin. A replacement that already scanned
higher versions can continue downwards. Candidate requirements must respect
exact root pins.

The search records the declaration and release pair of a reversible change.
On a dead end it considers changes in reverse order among the parents and
ancestors of unresolved targets. The current declaration and chosen version
must still match. The regular resolver reloads the previous version with its
usual source and integrity checks. Search constraints stay out of the result.

The resolver remembers an empty registry version set only for an equal
declaration in the same resolution. A changed constraint or source requires
a new lookup. This assumes a stable catalog during resolution. New commands
rebuild search state from the manifest, lock and available sources.
Network and integrity failures do not count as empty version sets.

Each attempt belongs to a target, parent name and current release. For
an unchanged parent, record the first other parent in name order with
an active reversible change on that target. A change is active when its
declaration and chosen release still match. Use the unnamed attempt if
no such change exists or the parent itself already has an active change.

Allow one unnamed attempt and one under each of at most two distinct
peer names. This covers the two peers in the three-parent domain and
keeps the number of attempts per triple independent of the number of
parents. The unnamed attempt stays available even if both named attempts
occur first. Each interval shrinks and each change can be undone at most
once. These bounds assume a fixed finite catalog. Multiple changes under
the same name can be indistinguishable and larger graphs can exhaust the
two named attempts. The checks do not prove completeness or minimal lock
churn for arbitrary catalogs.

## Combining observed releases

After ordinary undo fails, the resolver makes at most one additional
attempt. For each explicit parent it remembers the first reversible
release pair, the declaration and each release's direct, required exact
pins. A parent can use its pair only if the declaration still matches
and its current release belongs to the pair. Otherwise both options
represent its current release.

This restricted problem is a Boolean formula with two literals per
clause (2-SAT). Let x and y denote release choices that require different
versions of the same child. Their clause is `not x or not y`. Choosing x
forces the opposite of y. Indexing the pins by child avoids materializing
every conflicting pair. Try the first release of each undecided parent in
manifest order, propagate implications, and discard that trial on a
contradiction. Try its other release before giving up. The propagation
stack is iterative. With n parents and m pins across both options per
parent, a trial expands at most n choices. Each child triggers at most
one scan of its claims per trial, so at most m such entries are scanned.
The search makes at most 2n trials.

The resolver reloads changed releases through the ordinary source checks
and rebuilds the graph. The projection omits ranges, optional referrals
and indirect edges. A compatible combination can still fail validation.
It neither enumerates further alternatives nor changes a successful
ordinary search. No archive bytes enter the choice records.

## Lookup and transfer budgets

For n changing parents, two additional roots X and Y require different
exact versions of a shared dependency. If X and Y are pinned, the
contradiction is permanent. The resolver stops after n + 3 lookups.
If both can change but all their releases still disagree, the fixture
allows at most 8n + 21 lookups. The tests use n in {1, 10, 100}.
These budgets count resolver calls, including empty version queries.

The [HTTP check](../usr/scripts/registry-downloads.rb) serves generated
bytes on loopback. It allows up to nine distinct archive downloads for
the five-package solution with E, requires no duplicate downloads and
requires zero archive downloads on the next frozen install. Metadata
requests remain possible. Frozen replay here uses an online source.
A separate cold project pins A and B at incompatible 1.1 releases. It
must refuse the install with exit code 3, leave the lock absent and
download at most three archives for the three roots.
