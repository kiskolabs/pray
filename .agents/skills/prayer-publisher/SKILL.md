---
name: prayer-publisher
description: Package guidance or a skill, check redistribution notices, and publish an approved release with the Rust pray CLI.
---

# Publish a prayer

## Check the source

Identify the files, source revision, authors, applicable terms and any changes.
Confirm permission to redistribute each part. Stop if the terms or ownership
are unclear. A license label in a README alone may leave the copyright notice
or the scope of permission unclear. Never guess a holder or rewrite terms.

## Prepare the package

1. Keep the entry point at `skills/<name>/SKILL.md`. Place support files inside
   that folder. Keep scripts inert. Use a `folder` export for the skill.
2. Put the applicable license text in the package root as `LICENSE` or
   `LICENSE-<label>`. List each file in `spec.files`. A repository license
   outside the package does not travel in the archive automatically.
3. Set `spec.name`, a new `spec.version`, `spec.authors` or `spec.copyright`,
   and `spec.license`. Use `namespace/name` for registry packages.
   Prefer an SPDX identifier or expression. It identifies
   the terms. The packaged file supplies the text. Review each package
   independently when a catalog contains several licenses.
4. For conversions and forks, set `spec.source_code_uri` to the package source.
   Record the original URI and license in `spec.upstream_uri` and
   `spec.upstream_license`. Retain the upstream license, copyright and
   attribution. Describe changes in `spec.modified` and mark changed files
   where required. Keep applicable notices in a listed `NOTICE` and set
   `spec.notice = "NOTICE"`. State that an unofficial fork is independent
   and has no upstream endorsement. Keep that disclaimer with the attribution.
5. Declare every payload path explicitly. Review the tree against the source.
   Leave the prayspec out of `spec.files`. Pray includes it automatically.

## Check the release

Use the Rust CLI. Run `pray package --strict` and
`pray publish --strict --dry-run` with the intended destination. Review the
actual archive and each selected package. The checks cannot establish whether
the terms cover the material or whether the notices are sufficient.

Test a local distribution in a disposable consumer before a public release.
Declare the source in its Prayfile and select the skill in a
`tree ".agents/skills"` block. Run `pray plan`, `pray install`, `pray license`
and `pray verify`. Check the listed notice paths and exported files. Retain
required credits in copies that leave the cache.

## Publish

With approval for the destination and release, run `pray publish --strict`
with the same destination. Verify the version, hashes and license in the
catalog. For a correction, publish a new version. Review whether to yank
the earlier version. Existing locks may still select it.
