# Destination review and pressure checks

## Participants

Andrei Makarov (@amkisko)

## Decisions

Work from 46398d7 plus local reliability changes. Exercise disposable projects. Keep new review workflows in maintainer reports until their contracts are ready. Keep existing version 1 approval semantics.

## Effects

### Initial audit

- High impact, high confidence. The three conflict scanners indexed by marker ID accept a clean second copy after an edited first copy. `ruby usr/scripts/lock-matrix.rb damaged redirected` observed all three plans offering an update. Validate complete unique pairs before indexing or writing. Test nested and unfinished markers too.
- Full verification joins locked paths directly in the three project verifiers. The redirected parent case did not report a path refusal. Check the same boundary for provisioned files. Reuse the locked destination path checks before reading. Treat lock and manifest paths as untrusted.
- Locked line numbers become stale after local inserts. Test current positions separately. An unchecked source cannot establish integrity. Avoid matching identifiers from arbitrary text.
- Pressure candidates in priority order are repeated reads and hashing in lookup, line allocation and marker parsing, then avoidable per-span scans. Measure the actual path before choosing a change. Measure the compatibility workload separately.

### Correctness and recovery

- Reproduced the overwrite risk before the repair. Rust, Ruby and TypeScript now validate marker pairs during verification, layout and writing. The conflict check works on the same content used to prepare the replacement. It compares current content with both the locked and freshly rendered bodies for that target. The shared damaged cases exercise edited, duplicate, nested and incomplete pairs. Refusals leave both destination and lock unchanged. A nested export also failed before first installation.
- The stricter checks exposed a frozen install diagnostic regression in Rust and an exit status change from 6 to 5 in TypeScript. Restored actionable recovery guidance and the existing frozen conflict status. Previously locked unmarked destinations retain the existing regeneration rules. Back up local text before removing all markers.
- The workspace tests cover retry after a refused provisioned write, rollback of updated and pruned files after a late lock failure, and Git base recovery without advancing the pin. A process kill in the middle of a multi-file install can still leave partial writes. Do not infer crash atomicity from handled failure tests.
- A final malformed-input probe using `source = [false]` returned a Ruby exception and empty stdout. The library regression failed one of nine examples. The report check failed to parse JSON. The decoder now rejects non-table records and invalid upstream table shapes before accessing their fields. `(cd rubygems/pray-cli && bundle exec rspec spec/pray/lockfile_spec.rb)` passed all nine. The report returned an unknown result without package attribution.

### Safety and delivery

- High impact, reproduced. Strict verification previously accepted a provisioned file under a redirected parent. The project verifiers now check managed and provisioned paths before reading. Added a Windows junction case to the Windows CI job. The Unix checks cover existing links and special files. They do not prove safety against every concurrent parent replacement.
- `ruby tmp/episode/fifo.rb` and `ruby tmp/episode/fifo-matrix.rb` exercised named pipes. The durable review check bounds the wait and requires refusal on platforms supporting FIFOs. `ruby tmp/episode/unlisted.rb` changed the local package file list while leaving the export on disk. Rust and Ruby refused with status 3. Node went from success to 3. Node now renders from the declared file buffers already used for integrity checking.
- Replacement now creates an exclusive staging file and syncs it before renaming. Unix uses one rename. Windows retains the backup procedure and refuses an existing recovery copy. `cargo test --locked -p pray-core --lib cli_upgrade` passed 19 tests including synthetic signing, key changes and interrupted replacement. `ruby tmp/harden/upload.rb` passed four simulated attachment cases. No production key, release upload or native Windows execution was involved.

### Maintainer workflows

- The [offline lookup](../../usr/reports/locked-span.rb) implements [draft RFC 0126](../../rfcs/0126-destination-provenance.md). The matrix removes the source and inserts six local lines. Current line 2 is local. Current line 8, locked line 2 and the marker identify the same export at 7-9 on disk and 1-3 in the lock. The report checks one destination snapshot. It reports edits and leaves source integrity unchecked. Duplicate markers yield no owner.
- The [destination preview](../../usr/reports/destination-plan.rb) uses offline resolution. It may fill the cache. Content is opt-in via `--diff`. Two proposed hashes matched the installed files. An existing owner and a missing local input were refused. A local paragraph outside a block left the version 1 ID unchanged. Editing a managed block still blocked application with that ID. A preview is advisory and does not bind destination bytes for approval.
- The [README](../../README.md#offline-destination-reports-for-maintainers) now distinguishes the two coordinate systems. Current writers have no separate omission record. A missing managed passage remains a verification failure. No lock format, approval version or dependency changed in this pass.
- Reviewed terminal help with `COLUMNS=50 target/debug/pray help update`. The usage and option lines exceed 50 columns. The command describes dry runs, approval and recovery. The automated checks exercise success, refusal, missing inputs and unchanged destinations. There is no interactive loading state. Check actual wrapping and readability on narrow terminals and Windows before promoting the reports.
- `ruby tmp/episode/trials.rb` ran two installs, frozen install and strict verification in each implementation. A shared file followed by a team file in each compose block preserved order. Only the API target selected the package. All three rejected local deletion. Retain explicit composition. No importer needed for this example.
- `ruby tmp/episode/patch.rb` recompressed the same tar with Zstandard. The compressed digest changed while the recorded hashes stayed equal. A patch for one untransformed export passed `git apply --cached --check` against its base and failed on different content. Defer archive identity changes and automated patch export until a consumer needs them and the reverse mapping is unambiguous. Scratch trials are local observations. Only repository tests are repeatable CI evidence.

### Validation from the repository root

Use isolated fixture copies and `export PRAY_CACHE=$(mktemp -d) GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false` for the suites. The network fixtures need permission to bind a local test socket.

- `cargo build --locked -p pray-cli` and `npm --prefix npmjs/pray-cli run build` succeeded. `ruby usr/scripts/lock-matrix.rb damaged redirected provision-link nested preview` passed 15 groups. `ruby usr/scripts/review-checks.rb` passed.
- `cargo test --locked -p pray-core --test rfc_ids --test conformance_render --test locked_dest` passed. `cargo test --locked --no-fail-fast --workspace -- --test-threads=3` passed 691 tests. `cargo test --workspace --locked --no-fail-fast -- --ignored --test-threads=1 --nocapture` passed the 11 excluded by default.
- `(cd npmjs/pray-core && ../node_modules/.bin/tsc -p tsconfig.test.json && node --test --test-concurrency=3 --test-timeout=90000 'dist-test/**/*.test.js')` passed 289 tests. `npm --prefix npmjs/pray-cli test` passed 87.
- `cargo fmt --all --check`, `cargo clippy --workspace --all-targets --locked -- -D warnings` and `git diff --check` passed. `(cd rubygems/pray-cli && bundle exec rubocop --cache false && bundle exec rbs -I sig validate)` passed after removing a blank line and keeping the parser under the file limit.
- Ran `../node_modules/.bin/biome check $(git diff --name-only --relative -- '*.ts') && npm run lint:cycles` separately in `npmjs/pray-core` and `npmjs/pray-cli`. Both passed after moving the shared guard into the existing path module to eliminate an import cycle.
- `(cd rubygems/pray-cli && bundle exec rspec)` passed 433 examples. `ruby usr/scripts/lock-matrix.rb` passed 43 groups including all 45 writer and reader combinations over five fixtures. Each combination ran strict verification, frozen, locked and ordinary install.
- `make loc-check` reported 154 warnings and no failures. `make size-check` passed all five limits. The [pressure record](20261217163227_pray-destination-measurements.md) records ten controlled lookup trials and the failed compatibility checks. All three implementations produced the same digest at each load.

### Interrupted install, 2026-12-18

Worktree at 739c52d plus local changes. Darwin arm64, Rust 1.99.1, Ruby 4.0.7, Node 22.14.0. Local path sources in disposable projects. The CLI already keeps the lock write in the same transaction through Rust `run_project_command`, Ruby `Transaction.run` and TypeScript `materializeProject`. No journal format change or cross-writer recovery dependency.

- High impact, high confidence, observed in all three journal recovery loops. A child exited with 91 after replacing two leaves and before writing the lock. Editing the last leaf stopped recovery immediately. Editing the first leaf let reverse replay restore the second to old bytes before refusing. The original lock survived.
- On restart check the latest pending entry for each path before any rollback. Skip undone entries. Check again during replay. This adds at most one snapshot per distinct pending path for multi-entry startup recovery. Ordinary successful installs do not take this pass. A concurrent change during replay can still interrupt recovery.
- `cargo test --locked -p pray-cli --bin pray commands_materialize::tests`, `(cd rubygems/pray-cli && bundle exec rspec spec/pray/update_destinations_spec.rb)`, `npm --prefix npmjs/pray-cli run build` then `(cd npmjs/pray-cli && ../node_modules/.bin/tsc -p tsconfig.test.json && node --test dist-test/materialization.integration.test.js)`. Each test suite reproduced the partial rollback before the fix. Afterward 2 Rust tests including the child, 10 Ruby examples and 1 Node test passed. The first Node harness missed the interruption due to differing absolute path forms. Matching the lock filename fixed the harness before testing the product.
- Operator recovery under RFC 0071. Preserve the journal and back up changed files outside the destination tree. Stop competing writers. Move a conflicting edit aside after review. The next `pray plan` can undo uncommitted writes. Compare the restored files and original lock with the exact source before retry. A path package can change without a version change. Keep the saved edit and review the plan before accepting new bytes. Use `pray install --locked` for the recorded pin. Do not clear write-state as a cache.

### Concurrent changes and platform checks

- Confirmed, high confidence. High impact on project integrity, medium likelihood with another editor. In `commands_materialize.rs`, `materialize.rb` and `materialize.ts`, ordinary install could accept an input edit after destination writes. Its unconditional lock writer took a new snapshot at write time and could replace another writer's lock. The corresponding update checks already refused. The new tests change the recipe, lock or local package file at that boundary. The original Rust loop failed on the recipe. All three Node and Ruby installation cases failed. Install now compares the original recipe and lock, verifies local package files after writing and uses the original lock bytes for checked replacement. The additional verification reads the local package descriptions and declared files once per writing install. The compatibility benchmark does not include that write path.
- Confirmed, high confidence, medium impact, low likelihood. Rust `ResolvedPackage::verify_local` followed a substituted prayspec link during the final check. The test accepted a link to identical bytes before the fix. Resolution and final verification now share the no-follow reader. `cargo test --locked -p pray-cli --bin pray install_refuses_a_redirected_spec` reproduced the issue. The expanded materialization suite passed after fixing a collision in the test's clock-based directory names with a per-process sequence.
- Replacement and pruning tests inject an edit after the ownership check and before journal replacement. All three implementations refused, retained the edit and kept the prior lock. Ruby initially compared different absolute path spellings. Matching by file identity exercised the intended race. This does not prove atomic comparison and rename or unlink against another process in the final syscall interval. RFC 0033 remains Experimental.
- Repeated the interrupted installation with `install --locked` after moving aside the edit. The same package version with different bytes was refused, with both old files and the old lock intact. Ordinary installation then applied the reviewed source and verification succeeded.
- `cargo test --locked -p pray-cli --bin pray commands_materialize::tests` passed 5. `cargo test --locked -p pray-core --lib transaction::destination_tests` passed 1. `cargo test --locked -p pray-core --test locked_dest --test provisioned_dest --test write_transaction` passed 19. `cargo test --locked -p pray-core --test source_symlink --test package_tree_hash --test conformance_resolve` passed 8. The Ruby destination command above passed 15 examples. `npm --prefix npmjs/pray-cli test` passed 96, including 9 materialization cases.
- Windows evidence pending. `gh api repos/kiskolabs/pray/contents/.github/workflows/ci.yml --jq '.content' | base64 -D | head -21` showed push to main and pull requests only. No dispatch trigger. The local Windows job now includes provisioned creation, replacement, pruning, junctions including write-state, competing writers, handled rollback and the interrupted install. Unix symlink creation tests are Unix-only. Non-Unix owner detection conservatively reports a live writer. The Windows crash fixture checks refusal and removes only its own reaped child's owner file to test replay. Automatic stale-owner recovery remains unproven under RFC 0071. No Windows run ID or cross-platform inference from Darwin.
- Audit scope covered project inputs, resolution, destination checks, local journal, lock, terminal refusal and retry. The private journal can contain original file contents. Only disposable inputs were used. No new telemetry, network calls or persistent identifiers in the change. No database, worker, browser, tenant service, account lifecycle, cloud deployment or model execution on this local path. No new UI. Terminal checks cover success and actionable errors. Long paths can wrap and native Windows terminal layout remains unassessed.

### Release evidence

`cargo test --locked -p pray-cli --test update_destinations --test cli_upgrade --test provisioned_dest_cli` passed 13 tests including rejection without fallback on an installed test copy. `cargo test --locked -p pray-core --lib cli_upgrade` passed 19 including test signer rotation, rejection and replacement. `ruby tmp/harden/upload.rb` passed four local attachment simulations with stubbed commands. The release workflow separates unsigned builds from attachment. These simulations do not verify a published release. No production key, tag, upload, distribution change or private deployment. Keep RFC 0124 Draft and retain the [release checklist](20261027144200_signed-platform-binaries-on-tag.md).

### Locked installation and final checks

- Confirmed in all three implementations, high impact and high confidence. After removing one installed file, modifying its local package during repair let `install --locked` succeed against a changed source. The writing path now verifies local inputs in locked mode too. It undoes the repair on refusal, retains the edit and leaves the lock unchanged. Frozen checks still do not repair files. The cost is another read of local package inputs on a writing command. Changed the package conflict message to direct the operator to `pray plan` for either command.
- The earlier refusal of symlinks now stops a pre-existing lock link before writes. Added an explicit check for a replaced file and a pruned file before changing the lock in Rust and Ruby. Both roll back the file changes and preserve the operator's lock. The Rust update test for a pre-existing lock link covers early refusal.
- `cargo test --locked -p pray-cli --bin pray commands_materialize::tests` passed 7. `(cd rubygems/pray-cli && bundle exec rspec spec/pray/update_destinations_spec.rb)` passed 16. The Node CLI suite below included 12 materialization cases. `cargo test --locked -p pray-core --lib -- transaction::destination_tests cli_upgrade::tests::replace` passed 3 and `cargo test --locked -p pray-core --test write_transaction -- rolls_back excludes_a_second_writer` passed 2 on Darwin. The Windows junction test checks the reparse attribute and actual target. Windows directory sync is a no-op and Unix permission checks are excluded on that platform.
- Full suites used `export PRAY_CACHE=$(mktemp -d) GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false` separately for each run. Local test servers could not bind in the sandbox. The initial Rust, Ruby and Node core runs needed host access for those fixtures. The sandbox runs had 28 failed Rust tests, 5 failed Ruby examples and 1 failed Node core test. Host results follow.
- `cargo test --locked --no-fail-fast --workspace -- --test-threads=3` passed 699 tests on the host. A separate `cargo test --workspace --locked --no-fail-fast -- --ignored --test-threads=1 --nocapture` passed all 11 scaling tests in the sandbox.
- `(cd rubygems/pray-cli && bundle exec rspec)` passed 440 examples. `(cd npmjs/pray-core && ../node_modules/.bin/tsc -p tsconfig.test.json && node --test --test-concurrency=3 --test-timeout=90000 'dist-test/**/*.test.js')` passed 289. `npm --prefix npmjs/pray-cli test` passed 99.
- `cargo build --locked -p pray-cli && npm --prefix npmjs/pray-cli run build && ruby usr/scripts/lock-matrix.rb && ruby usr/scripts/review-checks.rb` passed 43 matrix groups including 45 writer and reader combinations over five fixtures. The report and special file checks returned `destination review OK`.
- `cargo fmt --all --check`, `cargo clippy --workspace --all-targets --locked -- -D warnings` and `git diff --check` passed. `make loc-check` reported 156 warnings, zero failures. `make size-check` passed all five limits. Rust 9363472 bytes, gem 138752 bytes, npm 160650 packed and 677744 unpacked bytes, 377 entries.
- `(cd npmjs/pray-core && ../node_modules/.bin/biome check src/materialize.ts src/resolve/update-plan.ts src/transaction/journal.ts && npm run lint:cycles)` and `(cd npmjs/pray-cli && ../node_modules/.bin/biome check src/materialization.integration.test.ts && npm run lint:cycles)` and `(cd rubygems/pray-cli && bundle exec rubocop --cache false lib/pray/materialize.rb lib/pray/update_preview.rb lib/pray/transaction/journal.rb spec/pray/update_destinations_spec.rb && bundle exec rbs -I sig validate)` passed.
- The [measurement log](20261217163227_pray-destination-measurements.md#disposition) records ten independent trials and two repeats. Reverted the experiments. Seven final breaches remain. No change to the ceilings or release status.

### December 19. Checks during interrupted writes

All three implementations overwrote a local edit between successive writes
to one path. They now verify the [same-path invariant](../selection-model.md#state-transitions)
before saving a second change. `ruby scripts/check-write-recovery.rb` passed
three live edit cases and twelve cross-implementation crash cases. A saved
edit survived recovery. The [later syscall tests](#december-19-concurrent-destination-changes)
cover changes after that check.

`ruby usr/scripts/lock-matrix.rb owner recovery` passed all six groups on
Darwin. Before the fix, Rust accepted an uppercase owner token. Node returned
status 1 for null and coerced an array token to text. The owner matrix
tests eight states per CLI, including an interrupted attempt to reclaim
a dead writer. A reused PID is treated conservatively as live.

An uncommitted journal changed the project during 13 of 15 read operations.
Node also accepted two checks with a pending journal. The five commands in
[the recovery guide](../../README.md#pray-plan) now stop with status 5.
The tests compare original journal, pending file, lock and destination
bytes, then run `plan` and repeat the check. The retry exposed a nested
owner acquisition on frozen Ruby installs. The materializer now owns that
check for CLI and library callers. Checks use temporary ownership when
write-state exists. They do not create it on first use.

The first fix returned status 5 without a JSON object in Ruby and Node.
Moving the guard into the update error handler restored the failure
contract. `ruby usr/scripts/lock-matrix.rb recovery preview` passed all
six groups. With a pending journal and `COLUMNS=50`, text previews advised
saving edits and running `pray plan`. The line exceeds 50 columns. JSON
stdout in all three CLIs contained one version 1 object with null plan
and ID, error 5 and conflicts false. Ruby and Node also wrote a generic
failure on stderr. Actual wrapping and Windows remain unverified.

### December 19. Validation

Darwin arm64, 739c52d plus working changes. Test suites with local Git
fixtures and loopback servers used a fresh cache per invocation and
disabled signing of temporary commits. Use this environment for each.

```sh
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false PRAY_CACHE=$(mktemp -d)
```

- `cargo test --workspace --locked --no-fail-fast` passed 715, ignored 12.
  `cargo fmt --all --check` and
  `cargo clippy --workspace --all-targets --locked -- -D warnings` passed.
- `(cd rubygems/pray-cli && bundle exec rubocop --cache false && bundle exec rbs -I sig validate && bundle exec rspec)`
  passed 247 inspected files, signature validation and 512 examples.
  `(cd rubygems/pray-cli && bundle exec rspec spec/pray/hashing_spec.rb)`
  passed before and after the provider change. A fresh Ruby process signed
  and verified a test message with a disposable key.
- `(cd npmjs/pray-core && npm run typecheck && npm run lint && ../node_modules/.bin/tsc -p tsconfig.test.json && node --test 'dist-test/**/*.test.js')`
  passed 294 tests.
  `(cd npmjs/pray-cli && npm run typecheck && npm run lint && ../node_modules/.bin/tsc -p tsconfig.test.json && node --test 'dist-test/**/*.test.js')`
  passed 99 tests after the JSON fix. Both packages passed lint and type checking.
- The first `make model-check` caught the frozen Ruby retry regression.
  The repeat passed 195 selections, four transition groups, the span
  lookup, 111 implementation groups, the crash tests and the Rust
  properties. The focused recovery and preview rerun above includes
  the final JSON assertions. `ruby usr/scripts/review-checks.rb` passed.
- `make test-release` passed 27 examples. `make loc-check` reported 165
  warnings and no failures. `git diff --check` passed. The
  [release draft](../changelogs/20261219115719_prepare-1-30-0-release.md#named-updates-and-destination-reports)
  records `make size-check`. The [pressure record](20261217163227_pray-destination-measurements.md#december-19-guarding-budgets-and-separating-startup-costs)
  lists the separate failed limits.

### December 19. Concurrent destination changes

The previous comparison left the destination open to edits immediately
before replacement or removal. The Rust, Ruby and TypeScript tests
first observed a successful command overwriting an injected edit.
The next tests found that rollback could restore the old file after
another writer deleted it or supplied the very bytes being installed.
All three implementations failed those cases before the cancellation
fix. The [model](../selection-model.md) gives the forward and undo rules.

A held file uses the lower-case SHA-256 hex of the UTF-8 project-relative
path with slash separators and the suffix `.held` inside
`.pray/write-state`. Interrupting the move leaves enough information
for another implementation to recover the file. An occupied name
with different bytes preserves both files and blocks recovery. See
[operator steps](../../README.md#pray-plan). Use the updated CLIs for
recovery. Older readers do not know about held files.

- `cargo test --workspace --locked --no-fail-fast` passed 717 tests with 12 ignored.
- `cargo test -p pray-core --locked --lib transaction::destination_tests`
  passed three tests including replacement, pruning, deletion, a competing
  publication and rollback of an earlier unrelated write.
- `ruby scripts/check-write-recovery.rb` passed 25 cases including four
  forced process exits immediately after displacement, six simultaneous
  edit or deletion cases and all six ordered pairs of distinct writers
  and readers with and without edits.
- `ruby usr/scripts/lock-matrix.rb recovery owner` passed both groups on
  all three CLIs. The recovery cases include a held original, a held
  result, an operator edit and two competing files.
- `make model-check` passed during development. The focused commands
  above retested the additional cancellation cases separately.
- `(cd rubygems/pray-cli && bundle exec rspec)` passed 514 examples.
  `(cd rubygems/pray-cli && bundle exec rubocop --cache false && bundle exec rbs -I sig validate)`
  passed after moving journal append beside journal read.
- `for package in pray-core pray-cli; do (cd npmjs/$package && npm run typecheck && npm run lint && ../node_modules/.bin/tsc -p tsconfig.test.json && node --test 'dist-test/**/*.test.js') || exit 1; done`
  passed both package checks and 295 core and 101 CLI tests.
  See the [Biome workaround](../dependencies/20261219231747_biome-sibling-package-check.md).
- `(cd npmjs/pray-core && npm run test:workers-parse)` and
  `(cd npmjs/pray-core && bun scripts/runtime-smoke.mjs)` passed.
  `(cd npmjs/pray-core && deno test --frozen --cached-only --node-modules-dir=manual --allow-all dist-test/parse.test.js dist-test/parse-graph.test.js dist-test/hashing.test.js)`
  refused the existing stale Deno lock. With `--no-lock` replacing
  `--frozen`, all three tests passed, including five steps.
  `(cd npmjs/pray-core && deno run --no-lock --cached-only --node-modules-dir=manual --allow-all scripts/runtime-smoke.mjs)`
  passed. The frozen run remains unverified.
- `cargo fmt --all --check` and
  `cargo clippy --workspace --all-targets --locked -- -D warnings`
  passed. `make test-release` passed 27 examples. `make loc-check`
  reported 165 warnings and no failures. `make size-check` passed
  all five limits. See the [release measurements](../changelogs/20261219115719_prepare-1-30-0-release.md).
  `ruby usr/scripts/review-checks.rb` and `git diff --check` passed.
## Next

1. Keep the [pressure failures](20261217163227_pray-destination-measurements.md#next) open. Recheck the Rust time and memory limits on an idle host. Keep 15-iteration results separate from the failing default run. Roll back a measured optimization independently of ownership, lock and file safety checks if it regresses the control.
2. Keep [RFC 0033](../../rfcs/0033-provisioned-destination-safety.md) Experimental. Obtain the Windows job URL and result for this revision. Test native Windows stale-owner behavior separately and test file publication on its filesystems. The current protection assumes stable parents, private recovery state and same-filesystem hard links. Concurrent parent replacement, edits via an open descriptor after capture, interruption before the refusal record and power loss remain outside the guarantee. After a partial write, preserve the old lock and changed destinations, compare with the exact source pin and review the plan before retrying. Do not discard local edits.
3. Keep [RFC 0124](../../rfcs/0124-signed-cli-release-origin.md) in draft pending real release verification, publisher key distribution, native upgrade, rotation and recovery. Exercise [RFC 0051](../../rfcs/0051-registry-authentication.md) only against an authorized private deployment.
4. Before proposing public report flags, assess line lookup and preview with actual users. Check text and JSON parity across implementations, unavailable sources and conflicts. Keep destination approval, omission evidence and a common verify, drift, plan and outdated schema open pending separate contract decisions. Withdrawing the reports requires no data migration.

## Source

- [Implementation plan](../plans/20261217161244_pray-implementation-and-validation.md) and [earlier reliability results](20261217151234_pray-reliability-and-rfc-priorities.md)
- [Cross-CLI cases](../../usr/scripts/lock-matrix.rb), [review checks](../../usr/scripts/review-checks.rb) and [ambiguous markers](../../fixtures/lockfile/span-ambiguous/)
- [Lock adapter](../../rfcs/0106-host-language-lock-adapter.md) and [approval scope](../../rfcs/0125-update-preview.md)
