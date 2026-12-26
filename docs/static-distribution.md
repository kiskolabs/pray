# Static distribution discovery

Pray v1 distribution points are a static file tree. No server API is required for install.

Where that tree sits in a git repository, and where package sources live beside it, is described in [repository-layouts.md](repository-layouts.md).

Export only the public catalog files. Never copy a server's entire storage directory to a static host. Exclude private records such as `v1/confessions.jsonl`.

## Layout

Given a distribution root (directory or HTTP origin):

```text
v1/index.json
v1/packages/{namespace}/{name}.json
v1/artifacts/{namespace}/{name}/{version}/{name-slug}-{version}.praypkg
```

Discovery from a root URL or path:

| Role | Location |
|------|----------|
| Package list | `{root}/v1/index.json` |
| Package metadata (versions, hashes, yanked, signatures) | `{root}/v1/packages/{ns}/{name}.json` |
| Immutable artifact bytes | `{root}/v1/artifacts/.../*.praypkg` |
| Optional write / sync | `pray serve`, `pray publish --server`, or `pray+ssh` |

Clients verify `artifact_hash` and `tree_hash` on remote installs. Signatures are optional in v1 but verified when present.

## Publish without a server (CI-friendly)

```bash
pray package --strict
pray publish --strict --root ./distribution --signing-key "$PRAY_SIGNING_KEY"
```

This writes index, metadata, and bytes under `./distribution`. Host that tree with any static file server, object storage, or `pray serve --root ./distribution`. Git is not required.

New version records include the declared `license`, `homepage`, `source_code_uri` and `changelog_uri` when available. Follow the [package license checklist](package-licenses.md) before publishing. Release a new version to correct a missing file or add metadata.

All three CLIs read a raw 32-byte Ed25519 seed file. Set `PRAY_SIGNING_KEY` to its path or pass `--signing-key PATH` to override it. Keep the file outside the package. A dry run validates the selected key without uploading or writing a release.

An ordinary local publish preserves a valid signature or legacy digest on unchanged content, even with a different key. To upgrade a digest or rotate the signing key, run `pray publish --root ./distribution --signing-key "$PRAY_SIGNING_KEY" --resign`. This rebuilds from local sources and keeps the yank state and first-publish time for unchanged content. Use a local destination and omit `--dry-run` when running `--resign`.

Prayfile may name the dest with `publish "prayers", path: "distribution"`. Then `pray publish` uses that remote when `--root` and `--server` are omitted. Those flags, when present, must match a declared remote.

A consumer Prayfile points `source` at the HTTP origin:

```
source "public", "https://prayers.a403e82c"
pray "sample/base", "~> 1.4"
```

Install GETs `{origin}/v1/index.json`, package metadata, and the `.praypkg`. It verifies `artifact_hash` and `tree_hash`. Publish into a static host is a file upload or object sync, not `pray publish --server`.

### Cloudflare Pages

Deploy the published directory as a Pages project.

Add a top-level `404.html` in that directory. Without it, Pages treats the upload as a single-page app and can serve `/` HTML for `/v1/index.json`.

Pages currently answers Range requests with `200` and the full file. `pray install` accepts that: RFC 0062 says a 200 full body is the whole artifact, then hashes still run. Spec-compliant `206` is not required for install.

### Cloudflare R2

Upload the same `v1/` keys into an R2 bucket. Enable a custom domain on a zone in the same account for production. The `*.r2.dev` development URL is rate-limited and not a production origin.

Install never lists the bucket root. Known paths are enough.

### Amazon S3

Upload the same keys. Prefer the REST object endpoint, or CloudFront HTTPS in front of the bucket. S3 website endpoints (`s3-website.<region>.amazonaws.com`) do not support SSL and return HTML errors.

S3 GetObject honors a single `Range` and returns `206 Partial Content`. That matches piece fetch when `v1/distribution.json` lists `protocols: ["torrent"]`.

### Direct archive

A single package can skip the index with `tarball: "https://pray-fixture.7c3e9a1b/sample-base-1.4.3.praypkg"` or a local `.praypkg` path. That is one artifact, not a versioned catalog.

### `pray serve` and tunnels

Use `pray serve` when you need HTTP publish, confess, or sync. A Cloudflare Tunnel in front of localhost `pray serve` is documented in the README. That path still runs a process. Pages and object storage replace only GET of the tree.

### Private origins on the public internet

`pray install` GETs the v1 tree with no `Authorization` header. Ed25519 signatures authenticate the two hashes under the signing key. The package bytes remain readable.

Working today:

- Overlay: bind `pray serve` or a static file server to localhost, publish it on Tailscale Serve or WireGuard. Prayfile `source` is the tailnet HTTPS URL. The public internet carries tunnel packets, not a public v1 listener.
- `pray+ssh://` with host-key pinning. The SSH host is public; the session is not.

Not working today for install:

- Cloudflare Access identity-provider login (browser 302)
- Access service-token headers (`CF-Access-Client-Id` / `CF-Access-Client-Secret`)
- HTTP Basic at a reverse proxy
- CloudFront or R2 pre-signed URLs (expiry and per-object query strings do not match a committed source origin)
- Public BitTorrent DHT (peer IPs under an infohash). Keep DHT off for private roots.

Create a Cloudflare Access application before attaching an R2 custom domain, or the bucket becomes public. That Access gate still only helps browsers until install-auth exists.

### Torrent, trackers, DHT, magnet

`protocols: ["torrent"]` writes `.praytorrent.json` beside the artifact. Install then Range-GETs pieces from the same HTTP origin, or accepts a 200 full body.

That is not BitTorrent. Tracker URLs in `bootstrap_trackers` are copied into the descriptor and are not announced. `enable_dht: true` fails. Magnet URIs are not a source kind. Swarm announce, DHT, and magnet remain future work (RFC 0062, RFC 0104).

## Yank

```bash
pray yank sample/base 1.4.3 --root ./distribution
pray yank sample/base 1.4.3 --root ./distribution --undo
```

All three CLIs support `yank` and `--undo` for a local distribution root or a named path remote. Ruby and TypeScript leave version control and synchronization to the operator. Rust uses its existing distribution revision settings.

Yank flips the `yanked` flag in package metadata only. Artifact bytes stay immutable. New resolves skip yanked versions. Locked installs may continue with a warning; `pray install --strict` refuses them.

## Local override for offline roots

In `PRAY_CONFIG` / `$PRAY_HOME/config.toml`:

```toml
[local.source]
default = "../distribution"
```

Use with a Prayfile `source "default", "https://pray-offline.a403e82c"` (or any registry URL) so resolve reads the local tree without HTTP.

## Scoped publish tokens (HTTP `--server`)

Mint a pasteable token against a distribution root auth database (user must already exist):

```bash
pray token create --root ./distribution --email publisher@pray-fixture.7c3e9a1b --scope publish
export PRAY_PUBLISH_TOKEN='…'
pray publish --server https://prayers.a403e82c --signing-key "$PRAY_SIGNING_KEY"
```

The client sends `Authorization: Bearer …` on artifact upload and sync push. Loopback bind and `--allow-open-push` remain available for local development. Revoke with `pray token revoke --root ./distribution TOKEN`.

## Require signed packages

```bash
pray trust set-require-signed-packages --match-prefix https://prayers.a403e82c --enabled true
```

Rust, Ruby and TypeScript require a verified Ed25519 signature for registry packages under this prefix. A legacy digest is insufficient. To restrict who may sign, configure `allowed_publishers` with fingerprints obtained independently of the catalog. A key trusted for the source covers all its packages. Git commit checks and local path inputs have separate policies.

The longest matching prefix wins. When a CLI edit creates a more specific rule, it copies the effective settings at that time and changes the requested field. Later edits to the parent do not change that copy. Review narrower rules when revoking access. A manually written rule still replaces its parent. Inspect the result with `pray trust show`.

Use one `--match-prefix PREFIX` per scoped edit. Rejecting invalid `trust.toml` files also applies to temporary homes and offline registry reuse. Check for unknown fields, wrong types, blank keys, duplicate prefixes and broken links. A missing policy uses defaults that permit unsigned packages. Keep the policy in an independently controlled home.

For cross-client key removal specify the exact prefix. Without a prefix, the TypeScript client's historical revocation command removes the key from every scope. Rust and Ruby edit the default rule. An empty key list removes that list's restriction. Use `pray trust set-allow --match-prefix PREFIX --allow false` to deny a source and review any narrower rules.

## Search

```bash
pray search base --root ./distribution
pray search web --url https://prayers.a403e82c
pray search sample --source default
```

Substring match on package names from `v1/index.json`. Search displays the available license and summary from the latest non-yanked version. No ranking.
