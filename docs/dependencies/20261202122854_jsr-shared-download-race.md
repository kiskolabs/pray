# JSR cold cache download race

## Participants

- Andrei Makarov (@amkisko)

## Dependency

The JSR npm CLI, `jsr@0.14.3`, resolved by `npx --yes jsr` for the
package dry runs. The tool is invoked by CI and the release script.

## Symptom

Two JSR dry runs started together with the same empty npm cache on
Darwin arm64. One completed and the other failed during tool setup with
`ENOENT` while renaming the shared Deno archive's `.zip.part` file.

## Evidence

In the installed npm tool, `dist/download.js` opens a temporary filename
derived from the binary archive name and renames it after streaming the
download. Both invocations used the same temporary filename. Running
the failed package dry run again after the first invocation finished
succeeded in the warmed cache.

## Suggested fix

Run JSR dry runs sequentially when they share an npm cache. An upstream
fix could give each download its own temporary file and coordinate
installation of the verified binary. The existing CI steps run
sequentially within their npm job.

## Source

- [JSR npm CLI upstream](https://github.com/jsr-io/jsr-npm)
- [CI JSR dry runs](../../.github/workflows/ci.yml)
- [JSR release helper](../../scripts/release/jsr.sh)
