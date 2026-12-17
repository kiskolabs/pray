# Backfill missing release tags

## Participants

- Andrei Makarov (@amkisko)

## Decisions

Backfill annotated git tags for coordinated versions that already shipped
to language registries but never received a repository tag after
`v1.25.0`. Do not create GitHub Releases in this pass; decide that
separately.

Close the recurrence path: `scripts/release/all.sh` must run
`tag.sh` then `github.sh` after language registries unless the operator
passes `--skip-tag` / `--skip-github`. Refuse confirmation on those
steps exits non-zero so a registry-only cut cannot look finished.

Skip `v1.26.2`: that cut exists in git and CHANGELOG but was never
published to crates.io, npm, or RubyGems.

Optional older gap `v1.22.0` through `v1.24.0` stays out of this pass.

Tag targets (workspace version bump commits):

- `v1.26.0` -> `354b6f4`
- `v1.26.1` -> `a45ece3`
- `v1.26.3` -> `6c7ba10`
- `v1.27.0` -> `ee6b0b7`
- `v1.27.1` -> `365a02f`
- `v1.28.0` -> `4aee252`

## Effects

Annotated tags created locally and pushed to
`https://github.com/kiskolabs/pray.git` for the six versions above.
Source archives such as
`https://github.com/kiskolabs/pray/archive/refs/tags/v1.28.0.tar.gz`
resolve. AUR still points at `pkgver=1.26.0` with the old `v1.25.0`
archive checksum until `make bump-aur` runs after a chosen tagged
archive. GitLab push URL `git@gitlab.com:amkisko/pray.git` was not
updated in this pass when SSH auth failed.

Pushing `v*` tags starts `.github/workflows/build-cli-release.yml`. That
workflow creates a GitHub Release from CHANGELOG when the release is
missing, then uploads unsigned CLI archives. This pass did not run
`make release-github` manually; any new Releases come from that
workflow if Actions runs succeed. Whichever tag finishes attach last
can become Latest unless the workflow sets `--latest=false` for older
tags.

Added `scripts/release/git_tag.sh`, `tag.sh`, and `git_tag_test.sh`.
`all.sh` now plans or publishes the annotated tag and GitHub Release after
registries. `make release-tag` wraps `tag.sh --publish`. CI runs the new
unit test. `docs/releasing.md` and `scripts/release/README.md` describe
the post-registry steps. `github.sh` refuse confirmation now exits 2.

## Next

- Watch Build CLI release runs for the six tags; confirm which Release
  is Latest and whether historical releases should stay non-latest.
- If Actions should not have created Releases, delete unwanted release
  objects (tags can stay) or leave them and sync notes with
  `make release-github-sync`.
- Note: `pray` upgrade notices read `releases/latest`.
- After a chosen Latest tag exists as a GitHub Release, refresh Homebrew
  and AUR checksums.
- Optionally backfill `v1.22.0` through `v1.24.0`.
- Optionally create GitHub Releases for the six backfilled tags
  (`github.sh --publish --version …` with `--latest=false`).
- Finish npm / JSR / RubyGems for 1.28.0 if those surfaces should match
  crates.io before calling distribution packaging done.
- Commit the script fix and issue note when ready.

## Effects (follow-up)

`scripts/release/git_remote.sh` makes `tag.sh` push `github.com` URLs
before other remotes and treat non-github mirrors as best-effort, so a
broken `git@gitlab.com:…` push URL on `origin` no longer aborts
`make release-all` before `github.sh`.

`all.sh` accepts `--from` / `--only` (Makefile `FROM=` / `ONLY=`) so an
interrupted cut can restart at any surface; interrupt and failure paths
print a `FROM=` resume hint.

## Source

- docs/releasing.md
- docs/changelogs/20261026170819_tag-1-25-0-github-release-homebrew-aur.md
- docs/issues/20261102120615_prepare-1-26-1-release.md
- docs/issues/20261216154711_prepare-1-28-0-release.md
