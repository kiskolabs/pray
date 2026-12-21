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

## Suggested fix

Use the repository release dry-run and additionally check extracted archives together in an isolated workspace with local dependency paths. Preserve the real release dependency order and registry verification. The local check cannot certify the eventual registry packages.

## Next

Report the two-package reproducer to Cargo after review. Recheck it on a later toolchain before changing the project pin.

## Source

- [1.31.0 preparation](../changelogs/20261220212326_prepare-1-31-0-release.md)
- [Rust release helper](../../scripts/release/crates.sh)
- [Cargo issue tracker](https://github.com/rust-lang/cargo/issues)
