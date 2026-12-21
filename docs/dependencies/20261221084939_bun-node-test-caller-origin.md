# Bun 1.2.9 fails to load node:test in the additional source-path check

## Participants

Andrei Makarov

## Dependency

Bun 1.2.9, pinned by [CI](../../.github/workflows/ci.yml). This is a separate runtime from the npm dependency lock.

## Symptom

On Darwin arm64, Bun stops before executing the source-path examples when the compiled test imports `it` from `node:test`. The two normal Bun runtime smoke tests pass.

## Evidence

`bun test dist-test/source-symlink.test.js` and `bun dist-test/source-symlink.test.js` failed in a clean copy of `npmjs/pray-core` with `Failed to get caller source origin` at `node:test:199:11`. Node and Deno passed the same three examples. A temporary copy importing `it` from `bun:test` passed all three under Bun.

A standalone `bun test tmp/iteration/node-test.bun.test.mjs` reproduced the same error with zero passing tests and no product imports.

```js
import { it } from "node:test";
it("runs a test", () => {});
```

## Suggested fix

Keep the existing Node suite and the Bun runtime checks. For additional Bun checks use its native test runner API in a temporary harness until the minimal case passes directly.

## Next

At the next Bun pin review, try the minimal case first. If it passes, run the unmodified source-path suite before dropping the workaround. Otherwise check upstream support for this API and prepare a minimal report.

## Source

- [Source-path regressions](../../npmjs/pray-core/src/source-symlink.test.ts)
- [Release follow-up](../issues/20261221084622_release-limits-and-sync-follow-up.md)
