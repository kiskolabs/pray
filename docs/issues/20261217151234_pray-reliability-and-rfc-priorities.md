# Pray reliability fixes and RFC priorities

## Participants

Andrei Makarov (@amkisko)

## Decisions

This checkout implements the reliability work from the [maintainer assessment](../reviews/20261217151233_pray-maintainer-assessment.md). The assessment describes the earlier state at `46398d7` and the published release. Keep all existing RFC numbers and statuses. No release or remote publication took place.

- Use the exact destination listed in the previous lock as ownership evidence. Refuse adoption of a different nonempty file even when the new marker ID matches. Provide the same recovery in plan and install. A valid lock with a completely unmarked, damaged output still permits regeneration. Back up local edits first.
- Compare complete canonical locks except for the nonempty producer label. Preserve the bytes of an equivalent lock. Keep the entire original lock in the plan hash. Restore missing collections only from known project state. The Ruby library still parses partial records in memory. Loading a project lock requires the complete header and arrays.
- Require an independently distributed Ed25519 key for a selected origin manifest. A configured key blocks automatic fallback. See [RFC 0124](../../rfcs/0124-signed-cli-release-origin.md) for rotation, rollback and identity checks.
- Use the [versioned JSON preview](../../rfcs/0125-update-preview.md) for consumer CI. A reviewer supplies the approved ID separately. Keep the [offline span report](../../usr/reports/locked-span.rb) as a maintainer experiment before adding CLI flags. Reserve a common format for verify, drift, plan and outdated until their findings, exit codes and source availability can be represented consistently.

## Effects

### Correctness and recovery

- High impact, reproduced. The first run of `ruby usr/scripts/lock-matrix.rb` failed all 15 writer and fixture groups and all three adoption groups. A further pass found that a partial Ruby lock could authorize replacement. All three readers now refuse that case without changing the lock or destination. A corrupt lock no longer permits automatic repair of a different nonempty output. Restoring a valid lock permits repair.
- High impact, reproduced. Replacing all marker IDs lost local headings and footers. Adding a leading marker lost headings even when another marker survived. The three patchers preserve unmarked text around recognized spans. The old Rust expectation that an unmarked paragraph was obsolete had no lock evidence. The TypeScript check now verifies that preserving edited and unknown spans does not change the file.
- The Ruby writer now emits the required empty arrays. All three tools originally rewrote an annotated lock on a no-op update. Rust also rewrote it on render. The matrix checks byte preservation, changed tree hashes, missing headers, exact-byte IDs and application with the reviewed ID.
- All three CLIs originally refused JSON dry runs. A second pass found ordinary output before Ruby JSON in latest mode. Git conflict tests caught a false negative after Rust and TypeScript wrapped resolution errors. Both package and Git fork tests require no applicable ID on a conflict. The report omits excerpts. Text diffs remain opt-in.
- Cache recovery remains subject to source trust. Tests exercise local Git recovery after cache loss, original source recovery without advancing the pin, missing bases, changed mappings, conflicting edits, and independent edits. A lock records identity. Restoring missing Git objects still requires an available repository, bundle or original source containing the locked commit.

### Security and delivery

- High impact, reproduced in local fixtures. All three lock adapters accepted a destination outside the project. They now reuse the destination path and ancestor checks. The report maps a locked line or marker to its package, export and hashes. Findings cover the destination. Source evidence stays `not_checked` even with no local findings.
- High impact, reproduced. Duplicate platforms passed parsing, multiple staged executables could select the first and an offline client with an explicit publisher key returned an ordinary binary miss. The upgrader now checks the signature over exact bytes, selected version, commit, asset metadata, transfer size, archive digest, executable uniqueness and platform header before replacement. The tests use fixture keys and synthetic executable headers. `cargo test --locked -p pray-cli --test cli_upgrade` passed four tests after extending the fallback check. Both the offline and rejected-origin cases preserved a disposable copy of the binary byte for byte. These checks do not prove native signing, origin freshness or production key custody.
- The Windows release failure was observed upstream. The Unix socket implementation is isolated. The Windows job builds the release CLI and tests the unsupported SSH agent route. The release workflow checks tag, commit, three archives and matching digests before attachment and checks for six nonempty assets afterward. Four local cases with simulated Git and GitHub commands covered a matching build, wrong commit, corrupt archive and missing archive. No Windows host, production key or live release was used.

### Performance and scope

The [pressure record](20261217151932_pray-lock-pressure.md) contains the calibration, ten alternating experiments, raw samples, rejected variants and stop decision. Ruby lock p95 at 100 packages improved in both integrated runs. The isolated gate failed nine limits. Keep the limits unchanged and investigate the remaining series independently.

The user-facing surfaces reviewed were terminal help, adoption errors, JSON success and failure output, and the [README workflow](../../README.md#review-an-update). The tests cover missing inputs, clean projects, unchanged files and conflicts. There is no interactive loading state. Narrow-terminal wrapping and native Windows messages still need human review.

### Validation from the repository root

- `cargo fmt --all --check`, `cargo clippy --workspace --all-targets --locked -- -D warnings` and `make loc-check` passed. The line check reported 154 warnings and no failures.
- `PRAY_CACHE=$(mktemp -d) GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false cargo test --locked --no-fail-fast --workspace -- --test-threads=3` passed 689 tests with 11 ignored by default. `PRAY_CACHE=$(mktemp -d) GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false cargo test --workspace --locked --no-fail-fast -- --ignored --test-threads=1 --nocapture` passed all 11 scaling and fetch-size checks.
- `cd rubygems/pray-cli && PRAY_CACHE=$(mktemp -d) bundle exec rspec` passed 431 examples. `cd rubygems/pray-cli && bundle exec rubocop --cache false && bundle exec rbs -I sig validate` passed. RuboCop inspected 238 files.
- For Node, run `export PRAY_CACHE=$(mktemp -d) GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false` in a fresh shell. The first unrestricted core run stalled in the derived metadata fixture. The isolated fixture passed. `cd npmjs/pray-core && ../node_modules/.bin/tsc -p tsconfig.test.json && node --test --test-concurrency=3 --test-timeout=90000 'dist-test/**/*.test.js'` passed 287 tests. From the root `npm --prefix npmjs/pray-cli test` passed 87 tests.
- Run `../node_modules/.bin/biome check $(git diff --name-only --relative -- '*.ts')` separately in `npmjs/pray-core` and `npmjs/pray-cli`. All 17 changed TypeScript files passed. The parent directory combines nested root configurations and cannot lint them together.
- `cargo build --locked -p pray-cli`, `npm --prefix npmjs/pray-cli run build` and `ruby usr/scripts/lock-matrix.rb` passed. The 31 groups include 45 writer and reader combinations over compose, provisioned, registry, archive and Git distribution fixtures. Each combination ran strict verification, frozen, locked and ordinary install. The report test moved sources aside and then introduced a local edit.
- `make size-check` passed. Rust binary 9364816 bytes, Ruby gem 138240 bytes, npm packed 160031 bytes, unpacked 676445 bytes and 377 entries.
- `ruby tmp/harden/upload.rb` passed four local workflow simulations. The scratch harness parsed the attachment step from YAML and checked its shell syntax with `bash -n`. The real attachment and post-upload API response remain untested.

### Adoption experiments

- `ruby tmp/harden/skills.rb` checked 22 installed skill directories. All had a nonempty body, parseable YAML, matching names within the syntax and length limits, nonempty descriptions of at most 1024 characters and valid sampled optional metadata. This subset of the [Agent Skills specification](https://agentskills.io/specification) caught no mistakes. Description usefulness was outside this mechanical check. No validation mode proposed.
- `tar -tf fixtures/resolver/tarball-package/packages/sample-base-1.0.0.praypkg` listed a spec and one export before installation. In a disposable fixture, install and frozen install passed. The local tarball lock used the extracted tree hash as its artifact hash. A direct archive digest comparison failed. Do not treat this field as independent verification of compressed bytes. A separate copy of the export obtained with `tar -xOf` served as a Git index base. After a local edit, `git diff -- exports/note.md >../proposal.patch` and `git apply --cached --check ../proposal.patch` succeeded. `shasum -a 256 -c original` confirmed unchanged consumer manifest, lock and destination. Nothing was submitted.

### Fork recovery follow-up

`ruby usr/scripts/lock-matrix.rb package-base` passed on Rust, Ruby and
TypeScript. The [fork base checks](../selection-model.md#recovering-a-fork-base)
distinguish restoring a distribution release from recovering a retained
Git commit. After cache loss the resolver needs the exact package release
or a verified source of the locked Git objects. Both cases preserve project
bytes on a missing base. Only the Git case has a cache recovery command.
The package test uses a local distribution and does not establish remote
retention or a new recovery contract.

## Next

Use the [implementation and validation plan](../plans/20261217161244_pray-implementation-and-validation.md) for the proposed order and acceptance cases. See the [destination audit](20261217162435_pray-destination-review-and-pressure.md) for subsequent results and open checks.

1. Run Windows CI, verify the release attachment on a real tag, distribute the production key and rehearse rotation and failed verification against an installed test copy. Keep native platform signing and publication in [platform release work](20261027144200_signed-platform-binaries-on-tag.md).
2. Keep [RFC 0033](../../rfcs/0033-provisioned-destination-safety.md) Experimental pending native platform checks including Windows reparse points. Confirm whether users need explicit import after trying the documented backup and local input workflow.
3. Decide whether package forks need an explicit retention and cache recovery contract before promoting [RFC 0114](../../rfcs/0114-package-upstream.md) or [RFC 0123](../../rfcs/0123-git-path-fork-upstream.md). Decide whether a tarball contract should carry both compressed and extracted digests. Preserve data-only packages.
4. Evaluate [RFC 0051](../../rfcs/0051-registry-authentication.md) with an authorized private deployment. No deployment was supplied or modified. Defer organization-wide policy, fleet automation, additional CLI languages and marketplace work until consumer evidence warrants them.

## Source

- [Product boundaries and proposed priorities](../plans/20261217155831_pray-product-boundaries-and-rfc-priorities.md)
- [Maintainer assessment before implementation](../reviews/20261217151233_pray-maintainer-assessment.md)
- [Lock semantics](../../rfcs/0020-resolve-and-lock.md), [adoption](../../rfcs/0030-render-markers-ownership.md) and [ownership](../../rfcs/0031-ownership-and-generated-output.md)
- [Conformance](../../rfcs/0100-conformance.md), [cross-CLI checks](../../usr/scripts/lock-matrix.rb) and [lock adapter](../../rfcs/0106-host-language-lock-adapter.md)
- [Fork merge pressure and CI calibration](20261216112600_fork-merge-pressure-and-ci-calibration.md)
