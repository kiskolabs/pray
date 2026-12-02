# url and curve25519-dalek advisories during 1.27.0 prep

## Participants

- Andrei Makarov (@amkisko)

## Dependency

- `url` 2.5.8 in `Cargo.lock`, pulled through `reqwest` and
  `tower-http`.
- `curve25519-dalek` 5.0.0 in `Cargo.lock`, pulled through
  `ed25519-dalek` used by `pray-cli` and `pray-core`.

## Symptom

`cargo deny check advisories` failed during 1.27.0 release preparation.

## Evidence

- RUSTSEC-2026-0592: stack overflow in `Url::origin()` on nested `blob:`
  URLs. Solution published as upgrade to `url` >= 2.5.9.
- RUSTSEC-2026-0620: scalar multiplication arithmetic bug in the
  AVX-512 backend of `curve25519-dalek` 5.0.0. Solution published as
  upgrade to >= 5.1.0.
- Commands: `cargo update -p url`, `cargo update -p curve25519-dalek`,
  then `cargo deny check advisories licenses bans sources` exited 0 with
  `advisories ok, bans ok, licenses ok, sources ok`.
- Lockfile after the update: `url` 2.5.9, `curve25519-dalek` 5.1.0.

## Suggested fix

Keep the bumped lockfile pins for the 1.27.0 release. No direct
manifest change was required; both crates are transitive.

## Next

- None beyond shipping the updated `Cargo.lock` with 1.27.0.

## Source

- https://rustsec.org/advisories/RUSTSEC-2026-0592
- https://rustsec.org/advisories/RUSTSEC-2026-0620
- [Release preparation issue](../issues/20261202133000_prepare-1-27-0-release.md)
