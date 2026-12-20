# Pray maintainer assessment

## Participants

Andrei Makarov (@amkisko)

## Decisions

Assess the workflow of a team that shares instructions across repositories, maintains local changes and reviews upstream updates. Separate the [1.29.0 release](https://github.com/kiskolabs/pray/releases/tag/v1.29.0) at `0930cd2` from the [preview implementation](https://github.com/kiskolabs/pray/commit/46398d7) at `46398d7`. Both report version 1.29.0. The comparison used public documentation accessed on 2026-12-17. Only Pray was exercised locally.

## Effects

These observations predate the [checkout fixes and repeat measurements](../issues/20261217151234_pray-reliability-and-rfc-priorities.md).

### What worked

A marker identifies a managed span. Its lock record relates the package and export to a source checksum, expected body checksum and line positions. This makes a paragraph a useful starting point for investigating a change. `verify` checks the installed state against the lock. `drift` also compares a fresh render.

The Git fork tests covered merging independent edits, refusing conflicts, restoring an exact base from a local repository and installing a published fork without the origin. After loss of the retained Git objects, recovery needs the locked commit and mapped files from the origin, another repository or a bundle.

On the preview build all three CLIs returned the same plan ID for the same Rust lock in the compose case below. [RFC 0125](../../rfcs/0125-update-preview.md) includes the exact input lock bytes in the ID. Two locks describing equivalent packages can therefore produce different IDs.

### First install and lock portability

The following procedure reproduced the same results on the tag and the preview checkout. Use separate disposable copies of [compose-fragment](../../fixtures/render/compose-fragment/) for each writer. The fixture has one local package and no named source. Set `PRAY_OFFLINE=1` and `PRAY_NO_VERSION_CHECK=1`. Run each CLI from the workspace root with `--path` pointing to the copy.

1. Write `Local preamble.` followed by LF to `INSTRUCTIONS.md` before the first install. Run `plan` and then `install`. Plan reported a change without showing that the sentence would disappear. Each CLI exited successfully and replaced the sentence with the managed block.
2. Save the destination and lock. With each reader run `verify --strict` and `install --frozen` against each writer's unchanged files. On the preview build also run `update --dry-run --diff`. Confirm that neither file changes.
3. In separate copies, supply the missing empty source array and match the reader's generator label wherever they differ. Repeat the frozen checks. Every previously failing pair passed with these changes.
4. Restore the original generated files. Prepend the same sentence above the managed block and install again with the original writer. All three kept it. In another copy, change `Keep the lock` to `Edit the lock` inside the managed block. Each writer returned 6 from strict verification and 5 from install, preserving both the edit and the lock.
5. Restore the original files and move the package directory aside. Both `verify --strict` and `explain sample/base` failed on every CLI. [RFC 0106](../../rfcs/0106-host-language-lock-adapter.md) already defines a narrower library check that needs no resolution.

Frozen install exit codes follow. Columns identify the reader.

```text
writer       Rust         Ruby         TypeScript
Rust         0            0            3
Ruby         2            0            2
TypeScript   6            6            0
```

All three rendered files were byte-identical. [Ruby's serializer](../../rubygems/pray-cli/lib/pray/lockfile_serialize.rb) omitted `source = []`, required by the [lock schema](../../schema/lockfile.schema.json). Rust and TypeScript rejected that lock during parsing. The TypeScript lock differed from Rust's only by the ` (typescript)` suffix in `generated_by`. Only Rust to Ruby passed across implementations. The sample does not establish compatibility for other sources.

The Rust [reconciliation code](../../crates/pray-core/src/render_patch.rs) selects the fresh layout when there is no shared marker. The [existing test](../../crates/pray-core/src/render.rs) expects wholesale replacement in that case. [RFC 0030](../../rfcs/0030-render-markers-ownership.md) describes preservation of unmarked text. [RFC 0031](../../rfcs/0031-ownership-and-generated-output.md) describes generated roots. First adoption needs an explicit ownership decision.

### Distribution on 2026-12-17

The [crate index](https://index.crates.io/pr/ay/pray-cli), [npm](https://registry.npmjs.org/pray-cli/latest), [RubyGems](https://rubygems.org/api/v1/gems/pray-cli.json) and [JSR core library](https://jsr.io/@kiskolabs/pray-core/meta.json) showed 1.29.0. GitHub listed no release assets at inspection time. The [Windows job](https://github.com/kiskolabs/pray/actions/runs/50036882993/job/154248713761) failed with Rust E0433 on `std::os::unix` at lines 167, 239 and 251 of `crates/pray-cli/src/auth_client.rs`. Linux and macOS built successfully. The [workflow](https://github.com/kiskolabs/pray/actions/runs/50036882993) skipped attachment.

The [origin index](https://pray.kisko.dev/releases/index.json), versioned `manifest.json` and `manifest.json.sig` for 1.29.0 returned HTTP 404. The [Rust upgrader](../../crates/pray-cli/src/cli_upgrade.rs) checked origin archive size and digest without requesting the detached manifest signature described in [Draft RFC 0124](../../rfcs/0124-signed-cli-release-origin.md). Auto mode can fall back to Cargo when both binary sources are unavailable. No live upgrade was attempted.

### Comparable products

- [Microsoft APM](https://github.com/microsoft/apm) is the closest broad comparison in this sample. It locks transitive dependencies and deployed file hashes. Its [compiler](https://microsoft.github.io/apm/reference/cli/compile/) preserves unmarked existing roots during full-file compilation. Its [CI audit](https://microsoft.github.io/apm/reference/cli/audit/) and [patch export](https://microsoft.github.io/apm/reference/cli/export-patch/) illustrate how to review changes and contribute edits upstream.
- [Rulesync](https://rulesync.dyoshikawa.com/guide/declarative-sources.html) locks Git revisions, selected artifacts and hashes. Its [CLI](https://rulesync.dyoshikawa.com/reference/cli-commands.html) imports existing rules. A [consumer question](https://github.com/dyoshikawa/rulesync/issues/2983) about updating multiple repositories has a corresponding [workflow in the FAQ](https://rulesync.dyoshikawa.com/faq.html).
- [Vercel skills](https://github.com/vercel-labs/skills/blob/main/docs/commands.md) documents inventory and frozen sync. GitHub CLI supports [inspection before installation](https://cli.github.com/manual/gh_skill_preview) and [source repository checks during updates](https://cli.github.com/manual/gh_skill_update) when identity was recorded.
- [Ruler](https://github.com/intellectronica/ruler) supports nested rules. [Kasetto](https://github.com/pivoshenko/kasetto) combines organization, team and project configuration. A monorepo example would help determine whether Pray needs additional inheritance rules.

### Validation scope

- `cargo test --locked -p pray-core --test rfc_ids --test update_preview --test locked_dest` passed 9 tests.
- `cargo test --locked -p pray-cli --test install_drift --test install_lock_layout --test provisioned_dest_cli --test cli_upgrade` passed 14 tests. Upgrade coverage here concerns help and notices.
- `GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false cargo test --locked -p pray-cli --test git_path_fork --test package_upstream -- --test-threads=1` passed 27 Git tests. Sandbox permissions blocked the cache lock for all 9 package tests.
- `GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false cargo test --locked -p pray-cli --test package_upstream -- --test-threads=1` passed all 9 with cache access.

This was a focused run. The CLI assessment covered captured output and exit status. Managed-edit errors identified the marker and a recovery step. Interactive prompts, narrow terminals and actual agent loading remain untested.

## Next

See the [maintainer queue](../issues/20261217151234_pray-reliability-and-rfc-priorities.md) for proposed priorities and acceptance checks.

## Source

- [Earlier frozen install layout regression](../issues/20261216111716_frozen-install-lock-layout.md)
- [Fork provenance, merge reporting and preview](../issues/20261217115032_fork-provenance-merge-reporting-and-preview.md)
- [Signed platform binaries](../issues/20261027144200_signed-platform-binaries-on-tag.md)
