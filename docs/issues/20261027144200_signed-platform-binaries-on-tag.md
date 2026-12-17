# Signed platform binaries on tag

## Participants

Andrei Makarov

## Decisions

- Goal: when an annotated version tag lands, publish signed `pray` CLI binaries for macOS, Linux, and Windows. Language-registry publish and CHANGELOG-backed release notes stay on the existing manual `scripts/release/` path.
- Binary publish origin (locked 2026-10-27; upgrade consumer chain updated 2026-12-17): platform binaries, release index, and release RSS publish under `https://pray.kisko.dev`, versioned by release. Keep the last 10 published versions at that origin; prune older version trees on publish. `pray upgrade` treats that origin (or `PRAY_RELEASE_ORIGIN`) as the primary binary source. GitHub Releases on `kiskolabs/pray` remain CHANGELOG-backed notes and a secondary binary fallback when the primary origin has no matching verified asset; they are not the primary install origin.
- Site and download point (locked 2026-10-27): `https://pray.kisko.dev` is the Cloudflare-fronted site whose landing today comes from [Prayfile/prayfile.github.io](https://github.com/Prayfile/prayfile.github.io) (`CNAME` = `pray.kisko.dev`). The download point is the same domain: a fresh index, an RSS feed, and versioned binary objects. Prefer object storage (Cloudflare R2 behind the same hostname or a `releases` subdomain) for binary bytes so git history does not hold the last-10 trees; index and RSS may live on Pages or beside the objects. Do not treat committed binaries in `prayfile.github.io` as the production path.
- Operator publish flow (locked 2026-10-27):
  1. GitHub Actions builds unsigned platform binaries (matrix) and stores them as workflow artifacts (or equivalent fetchable unsigned blobs). Tag alone does not publish to `pray.kisko.dev`.
  2. Operator runs a local `scripts/release/` path (dry-run by default, explicit publish flag): download those unsigned binaries, optionally codesign / notarize / Trusted Signing / cosign per platform, checksum, upload binary objects, update the public index and RSS, prune older than the last 10 versions.
  3. Users and `pray upgrade` consume the fresh index, RSS, and binaries from `pray.kisko.dev`.
- CI builds unsigned platform archives on tag and can attach them to the GitHub Release. Operator signing and `pray.kisko.dev` publish remain incomplete. `pray upgrade` (Rust) now prefers `PRAY_RELEASE_ORIGIN` / `https://pray.kisko.dev`, then GitHub Release assets with sha256 sidecars, then `cargo install` with a temporary `CARGO_TARGET_DIR` removed afterward.
- Required platform set: macOS (Apple Silicon and Intel), Linux (at least x86_64; aarch64 and musl optional until chosen), Windows (at least x86_64; aarch64 optional until chosen). Artifact naming and checksum files must be a fixed contract before the first tagged upload.
- Signing contract by platform (locked 2026-10-27): when the operator enables signing, macOS uses Apple Developer ID Application codesign with notarization and staple; Windows uses Azure Trusted Signing; Linux uses Sigstore cosign keyless (OIDC) with no long-lived signing key in repo secrets. Signing and notarization are optional steps in the operator script (unsigned publish remains possible for dry-run and early smoke tests; production consumer verify policy still to freeze).
- Local signing only (locked 2026-11-13, supersedes CI credential wiring and the earlier single-macOS-only operator path): GitHub Actions never holds Apple Developer ID material, notarization profiles, Azure Artifact Signing secrets, or long-lived cosign keys. CI builds unsigned archives and writes a `SIGNING` sidecar beside each binary as the operator anchor: `status=unsigned`, `sign_path=local`, plus the public identity for that platform from repository variables (`team_id` from `MACOS_TEAM_ID`, `cosign_identity` from `LINUX_COSIGN_IDENTITY`, `signer_subject` from `WINDOWS_SIGNER_SUBJECT`). Those identity strings are verify anchors, not credentials; empty vars warn and leave the field blank. The operator downloads those three CI binaries and signs locally: Apple codesign and notarytool on macOS for the Darwin archive; Azure Trusted Signing on Windows (or a cross-platform client such as Jsign from macOS or Linux) for the Windows archive; cosign keyless on macOS, Windows, or Linux for the Linux archive. Prefer one operator session that covers all three when tools allow; native-host signing per platform remains valid. Local-only build without Actions must still work as a fallback input to the same operator script.
- Full end-to-end GitHub Actions (build plus sign plus upload) is out of scope for the default path. Do not reintroduce signing secrets into Actions without a later explicit decision that supersedes this lock.
- Credentials for Apple Developer ID, notarization API, and Azure Artifact Signing stay with the operator on the local signing host. Cosign keyless uses interactive OIDC (browser) on that host, not GitHub Actions OIDC; consumers verify against the operator identity and issuer (see Findings).
- `pray upgrade` (locked 2026-12-17): prefer a platform binary from `PRAY_RELEASE_ORIGIN` (default `https://pray.kisko.dev`) using the RFC 0124 index/manifest; on soft miss, prefer GitHub Release assets for `PRAY_RELEASE_GITHUB` (default `kiskolabs/pray`) with sha256 sidecar checks; then fall back to `cargo install pray-cli --locked --force` unless `PRAY_UPGRADE_SOURCE=binary`. Digest failure on a selected asset must not silently fall through to a weaker source. npm/Ruby `pray upgrade` stay language-registry installs.
- Homebrew and AUR stay on source tarball until an explicit later decision retargets them at prebuilt assets.

## Findings

Research 2026-10-27 on signing all three platforms from one macOS host.

Windows / Azure Artifact Signing (formerly Trusted Signing):

- Microsoft official SignTool plus Azure.CodeSigning.Dlib path requires Windows (Windows 10 1809+, SDK SignTool, .NET 8, VC++ redistributable). Learn docs list SignTool, GitHub Actions, Azure DevOps, PowerShell, and the Artifact Signing SDK; they do not list a first-party macOS PE client.
- Cross-platform Authenticode against the same Azure service is documented by third-party tools that run on macOS without Wine. Primary candidate: Jsign (`--storetype TRUSTEDSIGNING`, Homebrew on macOS/Linux), with Azure CLI token (`az account get-access-token --resource https://codesigning.azure.net`) or equivalent. Also cited: SignUniversal.Cli (.NET tool), OSSign, Velopack 1.3+, electron-builder azure backend (may use Wine for signtool).
- Verdict: feasible on macOS via a third-party client (prefer Jsign unless dependency-policy rejects JVM). Not feasible via Microsoft SignTool alone on Darwin. Smoke-test with a real Artifact Signing account remains required before locking the script dependency.

Linux / cosign keyless:

- Cosign ships macOS binaries and Homebrew installs. `cosign sign-blob` without `--key` is keyless: Fulcio issues a short-lived cert after interactive OIDC (Google, GitHub, or Microsoft browser flow). Bundle file holds signature, cert, and Rekor proof.
- This works on a developer Mac; it does not require GitHub Actions. The certificate identity is the operator email (or provider subject), not a workflow URI. `pray upgrade` and docs must pin `--certificate-identity` and `--certificate-oidc-issuer` (or regex) to that identity. CI keyless (token.actions.githubusercontent.com) is a different identity and must not be mixed without an explicit dual-trust policy.
- Verdict: keyless from macOS is supported by Sigstore docs. Remaining work is identity policy and a real sign/verify smoke-test of the Linux release blob from the operator Mac.

macOS:

- Unchanged: codesign, notarytool, staple already require macOS; no research conflict.

## Effects

- Added `.github/workflows/build-cli-release.yml`: builds unsigned macOS universal, Linux x86_64, and Windows x86_64 CLI archives on `v*` tag push or `workflow_dispatch`; uploads workflow artifacts; ensures the GitHub Release for that tag (create from CHANGELOG when missing, otherwise upload only). Archives include a `SIGNING` sidecar with `status=unsigned`, `sign_path=local`, and the platform identity anchor from repo vars. No signing secrets or `attempt_sign` path in Actions.
- 2026-11-13: removed `attempt_sign` and macOS certificate / notary secret injection from that workflow so notarization and other signing stay local against CI-built archives. Same day: re-anchored `team_id`, `cosign_identity`, and `signer_subject` into each platform `SIGNING` sidecar from repository variables.
- Documented the operator order and asset contract in `docs/releasing.md` and `packaging/README.md`.
- Operator publish flow toward `pray.kisko.dev` (local optional sign, R2 index/RSS) is still unimplemented. Rust `pray upgrade` now consumes that origin when present, GitHub Release assets as secondary fallback, then cargo source install.

## Next

- Review the paths, signed version manifest, release index, feed, and retention in RFC 0124. Choose the production signing identity and verifier keys before requiring signatures on upgrade.
- Provision Cloudflare R2 (and Worker or `releases` subdomain if path split is chosen) for binary objects; keep landing on the existing Pages site; decide whether index and RSS are written into Pages, into R2, or both.
- Add local-first release scripts (and Makefile targets) that download those Actions artifacts, optionally sign/notarize on the operator host (macOS for Apple notary; Windows or cross-platform client for Trusted Signing; any host with cosign for Linux), checksum, upload objects, rewrite index and RSS, and prune older than the last 10 versions; dry-run by default; document credentials and publish flag in `docs/releasing.md`, `scripts/release/README.md`, and `packaging/README.md`.
- Choose the Windows signing client for non-Windows hosts (default lean: Jsign) under dependency-policy when the operator wants one session for all three; smoke-test Artifact Signing of a PE and cosign sign-blob keyless of a Linux artifact from the chosen host; freeze production verify policy (signed-required versus allow unsigned) and identity strings for `pray upgrade`.
- Provision Apple Developer ID plus notarization API credentials and an Azure Artifact Signing account plus Certificate Profile Signer role on the operator host only; document the cosign identity consumers must verify.
- Freeze production signature-required verify policy and identity strings once keys exist; keep digest-required binary installs until then.
- Prove one dry-run then a real publish (index + RSS + binaries) to `pray.kisko.dev` via the local scripts before treating the primary origin as production-ready.

## Source

- .github/workflows/build-cli-release.yml
- docs/releasing.md
- scripts/release/README.md
- scripts/release/github.sh
- packaging/README.md
- crates/pray-cli/src/cli_upgrade.rs
- crates/pray-core/src/cli_upgrade/
- ../../rfcs/0124-signed-cli-release-origin.md
- docs/issues/20261026053110_jsr-and-linux-os-packaging.md
- https://github.com/Prayfile/prayfile.github.io
- https://pray.kisko.dev/
- https://learn.microsoft.com/en-us/azure/artifact-signing/how-to-signing-integrations
- https://ebourg.github.io/jsign/
- https://stackoverflow.com/questions/78790089/how-can-i-invoke-azure-trusted-signing-from-a-linux-os
- https://docs.sigstore.dev/quickstart/quickstart-cosign/
- https://docs.velopack.io/packaging/signing
