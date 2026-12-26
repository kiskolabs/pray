# Cargo fails to verify a local dependency in an offline workspace package

## Participants

Andrei Makarov

## Dependency

Cargo 1.99.1 (5f94df478) from the [pinned toolchain](../../rust-toolchain.toml) on Darwin arm64. Cargo itself has no entry in the project lockfile.

## Symptom

`cargo package --locked --workspace --exclude pray-bench --allow-dirty --offline` packaged the three Rust archives. Verification built pray-core, then stopped at pray-transport with `no hash listed for pray-core v1.31.0` while unpacking from Cargo's temporary registry. Cargo classified this as an internal error.

## Evidence

A separate workspace with two minimal library packages and no third-party dependencies reproduced the same error for the first package. Run these commands in a new temporary directory.

```sh
mkdir -p one/src two/src
printf '[workspace]\nmembers = ["one", "two"]\nresolver = "2"\n' > Cargo.toml
for pkg in one two; do
  printf '[package]\nname = "pray-check-%s"\nversion = "0.1.0"\nedition = "2021"\n' "$pkg" > "$pkg/Cargo.toml"
  printf 'pub fn value() -> u8 { 1 }\n' > "$pkg/src/lib.rs"
done
printf '[dependencies]\npray-check-one = { version = "0.1.0", path = "../one" }\n' >> two/Cargo.toml
cargo +1.99.1 generate-lockfile --offline
cargo +1.99.1 package --workspace --locked --allow-dirty --offline
```

The registry publish dry-run has a separate, expected dependency-order constraint until the new core version exists on crates.io.

The [2.0.0 candidate](../reviews/20261225114533_pray-2-local-release-candidate.md#rust-package-verification) reproduced the internal error with `cargo package --locked --offline --allow-dirty -p pray-core -p pray-transport -p pray-cli`. The affected version was now `pray-core v2.0.0`.

## Suggested fix

Use the repository release dry-run and the [staged registry verification](../../usr/scripts/verification/crates.rb). It uses the archives and temporary index Cargo produces during packaging, then independently builds against an isolated local registry in release order using the packaged locks. The [December 26 check](../issues/20261226064441_release-timing-and-staged-crates.md#rust-registry) supersedes the earlier local path workaround. Preserve live registry verification during an authorized release.

## Next

Report the two-package reproducer to Cargo after review. Recheck it on a later toolchain before changing the project pin.

## Source

- [1.31.0 preparation](../changelogs/20261220212326_prepare-1-31-0-release.md)
- [Rust release helper](../../scripts/release/crates.sh)
- [Cargo issue tracker](https://github.com/rust-lang/cargo/issues)
