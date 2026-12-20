# Biome fails on a sibling package path

## Participants

- Andrei Makarov (@amkisko)

## Dependency

Both npm packages request `@biomejs/biome` at `^2.6.5`.
The [workspace lock](../../npmjs/package-lock.json) resolves 2.6.5.

## Symptom

Biome exits 101 while checking a source file in a sibling package.

## Evidence

From the checkout root, run
`(cd npmjs/pray-cli && ../node_modules/.bin/biome check ../pray-core/src/transaction/journal.ts)`.
The workspace worker reports `path is expected to be under the root`
at `ignore-0.4.25/src/gitignore.rs:232`. The panic does not establish
which component is responsible for the path.

## Suggested fix

Run `npm run lint` inside each package. Both checks passed.
For a focused check run
`(cd npmjs/pray-core && ../node_modules/.bin/biome check src/transaction/journal.ts)`.

## Next

Retest the sibling path when upgrading Biome. Keep the per-package
commands while this invocation fails.

## Source

- [Core package scripts](../../npmjs/pray-core/package.json)
- [CLI package scripts](../../npmjs/pray-cli/package.json)
