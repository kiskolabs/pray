# npm coverage under a file size limit

## Participants

Andrei Makarov

## Decisions

Apply the test change from [PR 85](https://github.com/kiskolabs/pray/pull/85) locally. Clear `NODE_V8_COVERAGE` only in the shell that launches the size-limited Node process. Keep `ulimit -f 32`, both I/O error assertions, the empty-directory check and the 60% line coverage threshold. The child no longer contributes coverage. The parent test still runs under coverage.

## Effects

The [preceding npm job](https://github.com/kiskolabs/pray/actions/runs/50616678359/job/156184923075) passed. Both main pushes from [16a2dd9](https://github.com/kiskolabs/pray/actions/runs/50819334979/job/156837485352) through [f885926](https://github.com/kiskolabs/pray/actions/runs/51281836169/job/158411145097) passed 322 tests, then failed to parse coverage JSON at byte 16384. Both skipped the CLI tests and subsequent npm checks. The [PR job](https://github.com/kiskolabs/pray/actions/runs/51308264617/job/158500441325) completed with 74.63% line coverage and 109 passing CLI tests. The local test file matches the PR at `7be3896`.

On macOS with Node 22.14.0, ran the following from `npmjs/pray-core` before and after the change.

```sh
../node_modules/.bin/tsc -p tsconfig.test.json
node --test --experimental-test-coverage --test-coverage-include='dist-test/**/*.js' --test-coverage-exclude='dist-test/**/*.test.js' --test-name-pattern='reports scratch creation' dist-test/archive/praypkg.test.js
```

The test passed both times. The reporter first exited 1 with incomplete JSON at byte 32768, then exited 0 with a complete report. A separate run with `NODE_V8_COVERAGE` pointing to a fresh directory confirmed one valid file and one truncated file before the change, then one valid file after it.

On the 1.33.0 working tree, `npm run test:coverage` in pray-core passed 322 tests with 74.73% line coverage. `npm test` in pray-cli passed 109 tests. Both packages passed `npm run lint`, `npx --yes jsr publish --dry-run --allow-dirty`, `npm run test:bun`, `npm run test:deno` and `npm run test:workers-parse`. The replay started at coverage and used existing dependencies.

## Next

Confirm the npm job completes on the first main push containing the fix. The PR run covers its own revision.

## Source

- [Archive test](../../npmjs/pray-core/src/archive/praypkg.test.ts)
- [CI workflow](../../.github/workflows/ci.yml)
- [1.33.0 preparation](../issues/20261223114320_prepare-1-33-0-release.md)
