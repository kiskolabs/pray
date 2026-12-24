# Ship licenses with guidance packages

A consumer may receive only a `.praypkg`. Put the applicable license and credits in each package you redistribute. Pray never copies a repository license into a package automatically. The identifier in `spec.license` tells readers which terms you declare. The files carry the terms.

The Rust, Ruby and TypeScript CLIs support these commands in 2.0.0. See [RFC 0129](../rfcs/0129-package-licenses.md) for the experimental contract. Older clients and direct registry uploads can bypass the release checks.

## Prepare one package at a time

Start with the exact source revision and check the terms for each file, including images and embedded examples. A catalog can contain original MIT tooling and converted Apache-2.0 guidance. Check each package independently.

1. Copy the applicable license text into the package root as `LICENSE` or use separate files such as `LICENSE-MIT` and `LICENSE-Apache-2.0`. Keep the original copyright notices. List every file in `spec.files`.
2. Prefer an SPDX identifier or expression. Supply the actual authors or a copyright statement. Never guess a holder. Resolve unclear permissions before publishing.
3. For a conversion or fork, identify both the source of the package and the original work. Retain the upstream terms and credits. Describe what changed, mark the affected files where required and include a statement that the unofficial package has no upstream endorsement. Put the disclaimer with the attribution so it travels with copies.
4. Use only public links. Remove private query parameters, credentials and local paths. Review the archive before distribution.

For a conversion, adapt these lines inside the package specification. Replace the illustrative links and attribution with verified details. Include the actual guidance and exports.

```ruby
spec.name = "sample/review"
spec.version = "0.1.1"
spec.license = "Apache-2.0"
spec.copyright = "Replace with the original copyright notice"
spec.source_code_uri = "https://catalog.5ce91e/review"
spec.upstream_uri = "https://guides.5ce91e/review"
spec.upstream_license = "Apache-2.0"
spec.modified = "Split the review guide into checklist items."
spec.notice = "NOTICE"
spec.files = ["LICENSE", "NOTICE", "checklist.md"]
```

## Check before release

```sh
pray package --strict
pray publish --strict --dry-run --root ./distribution
```

Use a registry name of the form `namespace/name`. Review the selected versions and destinations. To publish an approved release, repeat the second command without `--dry-run`.

* `package` allows a local package without a license declaration. Once you set one, include a listed license file.
* `publish` requires a license, its file and an author or copyright statement. It also requires `source_code_uri` for declared upstreams, forks and packages with a change statement.
* `--strict` applies the publish checks to either command and finds unlisted root files named `LICENSE`, `LICENSE-<suffix>` or `NOTICE`. Listed documents must contain nonblank UTF-8 text without NUL. If you set `spec.notice`, list `NOTICE`.
* `--metadata-only` allows an identifier without a listed license document. It cannot be combined with `--strict`. It never excuses a missing listed file or supplies permission to redistribute.

These checks cannot establish whether the named terms match the bytes or whether a notice is complete. A package can pass with the wrong text. Read the actual documents.

## Inspect and retain copies

```sh
pray search review --root ./distribution
pray plan
pray install
pray license
pray verify
```

Run the last four commands in the consumer project. Search shows a catalog claim for the latest non-yanked version when available. Plan and install show the resolved declarations before rendering unless quiet. Resolution may already have populated a cache. Use plan as the review step.

`pray license` reads installed packages offline. It prints locked names and versions, available license and source details, credit and change statements, and paths to the documents. If no source URI is declared, it prints the locked source name or package path. Check the command’s exit status before using a partial report. It checks declared file contents against the locked tree and checks registry receipts. A receipt records an earlier archive check. Changes to metadata alone in an unlisted prayspec can go undetected. Inspect a verified original archive when provenance matters.

If a listed license disappears from an unpacked registry package, `pray verify` fails. Restore the exact locked package from the trusted distribution or a verified vendor copy. Review the documents again. Keep the lock and the archive together when archiving a release.

The cache can be removed. Copies of rendered guidance outside it may need accompanying notices. To keep a separate file, the publisher can expose a listed license as a file export.

```ruby
spec.exports = { "terms" => { type: "file", path: "LICENSE" } }
```

The consumer can request that export explicitly. Use distinct paths for each package and document.

```ruby
pray "sample/publisher", path: "prayer-publisher", export: "terms", file: ".pray/licenses/publisher/LICENSE"
```

Check what your delivery process actually includes. It may ignore `.pray/`. Install never appends license files to `AGENTS.md` simply because they are listed.

## Correct an earlier version

Publish a new version with the missing documents. Unchanged versions retain their recorded metadata. Consider [yanking the earlier version](static-distribution.md) and tell consumers to review `pray update`. Existing locks can still select it. A fresh online resolution of an unpinned Git source refreshes the shared mirror. Offline resolution depends on the available local revision.

## Review the upstream terms

Pray's release policy is a packaging safeguard. Check the actual license and scope for the revision you distribute.

* The [MIT license](https://opensource.org/license/mit) calls for the copyright and permission notice in copies or substantial portions.
* [Apache-2.0 section 4](https://www.apache.org/licenses/LICENSE-2.0) requires a license copy and prominent change notices in modified files. Retain applicable notices. If the original distribution includes a NOTICE file, preserve the relevant attribution in a permitted location. A package-level change summary alone cannot mark each changed file.
* [CC BY 3.0 sections 3 and 4](https://creativecommons.org/licenses/by/3.0/legalcode.en) cover credit, retained notices, identification of adaptations and a license copy or URI. Keep the supplied title, attribution and relevant links where applicable. Avoid implying endorsement. Pray's default release check also asks for packaged license text.
