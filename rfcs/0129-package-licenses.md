# RFC 0129: Package licenses and notices

- Type: Standards Track
- Status: Experimental
- Created: 2026-12-24
- Author: Andrei Makarov
- Relates: RFC 0011, RFC 0020, RFC 0040, RFC 0060, RFC 0061

## Summary

Check redistribution documents when building and publishing local packages. Expose the declared license before rendering and let consumers find the documents for a locked version.

## Motivation

A consumer may receive only an archive. A license in the enclosing repository can be absent from every package in the catalog. Different packages can carry different terms.

## Guide-level explanation

Place the applicable text in the package root. List it in `spec.files`, set `spec.license` and name the authors or copyright holder. For converted material, identify the package source, retain upstream credits and describe the changes. Check the intended selection with `pray publish --strict --dry-run --root catalog`. After installation, run `pray license` and review the listed documents before copying the guidance elsewhere.

## Reference-level explanation

The RFC 0011 prayspec gains five optional string fields. `upstream_uri` identifies the original source, `upstream_license` states its license, `copyright` records attribution, `modified` describes changes and `notice` names a listed root file called `NOTICE`. These fields do not select a dependency or request an export.

A license document is a root file called `LICENSE` or `LICENSE-` followed by a nonblank filename suffix. Names are case sensitive. Listed license documents and `NOTICE` MUST contain nonblank UTF-8 text without NUL. The packer MUST preserve their bytes. It MUST NOT infer a file from a repository or a license identifier.

* `package` MUST require at least one listed license document when a license is declared. A declared identifier MUST be nonblank.
* `publish` MUST also require a license and at least one nonblank author or copyright statement. A declaration of a path or Git upstream, `upstream_uri`, `upstream_license` or `modified` MUST additionally supply `source_code_uri`. A package MAY use an SPDX expression.
* When supplied, the homepage, package source, upstream and changelog URIs MUST have a scheme and nonempty remainder. They MUST NOT contain whitespace, controls or authority user information.
* `--strict` applies the publish requirements to either command. It MUST reject any recognized license or notice name present in the package root but absent from the file list.
* `--metadata-only` requires an identifier and waives only the requirement to list a license document. It MUST conflict with `--strict`. A listed missing file remains an error.
* Check the entire selected set before writing an archive or publishing to any destination. Apply the same checks to a publish dry run. This preflight makes no guarantee of atomic delivery across destinations.

For a new version, copy the declared `license`, `homepage`, `source_code_uri` and `changelog_uri` into the RFC 0060 version object. Preserve missing fields on unchanged historical rows under RFC 0061. Search with metadata selects the license and summary from the same latest non-yanked version. Plan and install display available declarations before writing rendered outputs unless quiet.

`pray license` reads locked project-relative installations without resolving new versions. It MUST reject an inaccessible package, mismatched name or version, missing listed file, tree mismatch or mismatched registry cache receipt. Report package identity, declared license or its absence, available source and attribution fields, and document paths. Keep license text out of the lock. Installing a package alone does not add documents to a rendered target.

## Security considerations

Catalog labels are publisher claims. The tree hash covers the declared files. A cache receipt records a prior artifact check. Neither authenticates subsequent edits to an unlisted prayspec. Readers must still enforce path confinement. Treat public metadata as untrusted display text.

## Drawbacks

Older packages may require a new release. Strict checking reads package directory entries. Offline inspection rereads the locked payload.

## Rationale and alternatives

Automatic inclusion could attach the wrong terms to an independently licensed package. Explicit lists keep archive membership reviewable. Filename and presence checks cannot match legal obligations to content.

## Prior art

RFC 0011 defines the archive file list. RFC 0060 describes per-version registry fields. RFC 0061 preserves unchanged versions.

## Unresolved questions

Should a future lock format bind standalone prayspec bytes for offline inspection? How should a registry indicate an intentional metadata-only release?
