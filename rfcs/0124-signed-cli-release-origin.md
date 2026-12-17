# RFC 0124: Signed CLI release origin

- Type: Standards Track
- Status: Draft
- Created: 2026-12-16
- Author: Codex
- Relates: RFC 0050, RFC 0060, RFC 0040

## Summary

Publish signed platform archives, a machine-readable release index, and a release feed under the same HTTPS origin. A CLI upgrader verifies the selected archive before replacing the installed executable.

## Motivation

Language registries offer reproducible source releases. Direct downloads let an operator install the supported executable on a host without a language toolchain. The download origin and signer verification need a contract before the upgrader can select these archives automatically.

## Guide-level explanation

The release operator obtains platform builds for the release tag, verifies their build identity, and signs the executable or archive using the platform's signing process. The operator uploads the signed release objects and then updates the release index and RSS feed. Users can inspect the feed at `https://pray.kisko.dev/releases/feed.xml`.

## Reference-level explanation

### Paths and media types

- `/releases/index.json` is the release discovery document. Serve it as `application/json`.
- `/releases/feed.xml` is the human-facing RSS 2.0 feed. Serve it as `application/rss+xml`.
- `/releases/v{version}/manifest.json` describes immutable archives for one release. Serve it as `application/json`.
- `/releases/v{version}/manifest.json.sig` holds the detached signature over the exact manifest response body.
- Archives and platform verification sidecars live under the same version directory. Use `application/gzip` for `.tar.gz` and `application/zip` for `.zip`.

All paths MUST use HTTPS. Asset names in a manifest MUST be single relative path components. The upgrader MUST limit its downloads to the configured release origin and reject redirects to other origins. The origin MUST serve immutable versioned objects with stable bytes. A missing object MUST return HTTP 404. The index and feed MUST support revalidation.

### Discovery and manifest

The index has a `format` field with value `1` and a `releases` array with `version` and `published_at` entries. Versions use SemVer and publication times use UTC RFC 3339. The array lists versions available for direct download in descending version order. The feed derives from these entries and MAY link to the corresponding release notes.

A version manifest has a `format` field with value `1`, the `version`, the source Git commit in `commit`, and an `assets` array. Each asset MUST specify a target architecture and operating system in `platform`, a `file` name, its `bytes` length, its `sha256` digest as lowercase hexadecimal, and the relative executable path in `executable`. It MAY name additional verification objects in `verification_files`. Two assets MUST NOT claim the same platform. The initial platforms are macOS universal, Linux x86_64, and Windows x86_64.

### Publishing and verification

The publisher MUST upload and verify every archive, sidecar, manifest, and manifest signature before listing the version in the index. The index MUST withdraw a version before its objects are removed. Keep at least the ten latest direct-download releases once that many exist. A failed stage MUST leave the previously published index usable.

The upgrader MUST verify the manifest against its configured release publisher identity, check that its version matches the selected version, and verify archive length and SHA-256 before extraction. It MUST reject paths that escape the staging directory and MUST validate the staged executable for the selected platform before replacing the active executable. A failed verification MUST preserve the installed binary and report a failure. The upgrader MAY override the default origin with an operator-configured HTTPS release origin that serves this path contract. When the configured or default origin is unavailable or has no archive for the platform, the upgrader MAY try a configured GitHub Releases repository for the same platform archive names and sha256 sidecars, then MAY use the documented Cargo workflow. A failed signature or digest MUST stop that upgrade attempt and MUST NOT fall through to a weaker source for the same attempt.

GitHub Actions may produce unsigned archives. Only operator-signed release objects may be listed on the install origin. The operator MUST keep signing credentials local.

## Registrar

- `/releases/index.json`
- `/releases/feed.xml`
- Versioned release manifest, signature, archive, and verification files

## Drawbacks

Adding a platform requires a supported signing and verification process. Older direct-download releases may age out of the index while their language packages remain available.

## Rationale and alternatives

The index is discovery metadata. A detached signature over the immutable version manifest lets the upgrader verify content independently of the index and RSS feed.

## Prior art

RFC 0060 binds a version to artifact hashes at the distribution boundary. The release manifest applies a similar check to platform archives and also binds the allowed archive paths and lengths.

## Unresolved questions

- Choose publisher signing keys, detached signature encoding, verifier key distribution and rotation, and the platform identity checks before enabling direct upgrades.
- Decide which operator tool signs Windows artifacts from non-Windows hosts and verify it on a tagged build.
- Choose storage and routing for the fixed origin paths. The current deployment candidate is an R2 bucket behind the existing hostname.
