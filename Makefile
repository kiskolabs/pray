.PHONY: build clean install test test-rs test-rb test-ts test-release ruby-test model-check formal-check verification-clis \
	bench bench-compat bench-scaling pressure-bench size-check loc-check rfc-ids \
	audit audit-rust audit-ruby audit-npm \
	libyears libyears-rust libyears-ruby libyears-npm bump-homebrew bump-aur \
	release-dry-run release-crates release-npm release-jsr release-rubygems release-distribution release-all \
	release-tag release-github release-github-sync \
	coverage coverage-rust mutants fuzz-build

HOMEBREW_TAP ?= $(abspath ../../amkisko/homebrew-tap)
VERSION ?= $(shell sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -1)
TAG ?= v$(VERSION)
ROOT ?= ./prayers
SERVER ?=
SIGNING_KEY ?=
FROM ?=
ONLY ?=

build:
	cargo build --workspace

clean:
	cargo clean

install:
	cargo install --path crates/pray-cli --locked --force

test: test-rs test-rb test-ts test-release

# Both checks read dist throughout their runs. Build it once for a joint invocation.
verification-clis:
	cargo build --locked -p pray-cli
	npm --prefix npmjs/pray-cli run build

# Opt-in proofs and conformance audit. Report all disagreements in one run.
formal-check: verification-clis
	@failed=0; for check in prove compare frozen observations surface legacy replay refinement feedback registry signing trust distribution; do \
		echo "==> $$check"; \
		ruby "usr/scripts/verification/$$check.rb" || failed=1; \
	done; ruby scripts/check-write-recovery.rb --refinement || failed=1; exit $$failed

model-check: verification-clis
	ruby scripts/pressure-bench.rb --self-test
	PROPTEST_RNG_SEED=$${PROPTEST_RNG_SEED:-1} cargo test --locked -p pray-core --test selection_properties
	cargo test --locked -p pray-core --lib shared_dependency_
	ruby rubygems/pray-cli/benchmarks/choice_search_bench.rb
	ruby scripts/check-write-recovery.rb
	ruby usr/scripts/selection-check.rb
	ruby usr/scripts/resolution-contracts.rb
	ruby usr/scripts/lock-matrix.rb
	ruby usr/scripts/license-matrix.rb

test-rs:
	cargo test --workspace --locked

test-rb:
	$(MAKE) -C rubygems/pray-cli test

test-ts:
	npm --prefix npmjs/pray-core test
	npm --prefix npmjs/pray-cli test

test-release:
	$(MAKE) -C scripts/release test

# Alias kept for older scripts and muscle memory.
ruby-test: test-rb

# Soft warn at 150 LOC; hard fail above 300 unless ratcheted in scripts/loc-limits.allowlist.
loc-check:
	./scripts/check-loc-limits.sh

rfc-ids:
	cargo test -p pray-core --test rfc_ids

bench:
	cargo bench -p pray-bench

bench-compat:
	cargo run --release -q -p pray-bench --example compat_bench
	ruby rubygems/pray-cli/benchmarks/compat_bench.rb
	cd npmjs/pray-cli && npm run --silent build && node scripts/compat-bench.mjs

bench-scaling:
	cargo test -p pray-bench -- --ignored --nocapture

# Load ladder across rust/ruby/npm + optional ceiling gate.
# Example: make pressure-bench PRESSURE_ARGS='--gate'
# Subset: PRAY_PRESSURE_IMPLS=rust make pressure-bench
PRESSURE_ARGS ?=
pressure-bench:
	ruby scripts/pressure-bench.rb $(PRESSURE_ARGS)

size-check:
	ruby scripts/check-package-sizes.rb

coverage: coverage-rust

coverage-rust:
	cargo llvm-cov --workspace --summary-only --fail-under-lines 65

mutants:
	cargo mutants -p pray-core --timeout 60 \
		-f 'manifest.rs' -f 'package_spec.rs' -f 'dependency_graph.rs' \
		-f 'resolve.rs' -f 'hashing.rs' -f 'package_integrity.rs' \
		-f 'package_archive.rs' -f 'paths.rs'

fuzz-build:
	cargo +nightly fuzz build --fuzz-dir fuzz

audit: audit-rust audit-ruby audit-npm

audit-rust:
	cargo deny check advisories licenses bans sources

audit-ruby:
	cd rubygems/pray-cli && bundle exec bundler-audit check --update

audit-npm:
	cd npmjs/pray-cli && npm audit --omit=dev

libyears: libyears-rust libyears-ruby libyears-npm

libyears-rust:
	cargo-libyear --sort libyear --top 10

libyears-ruby:
	cd rubygems/pray-cli && bundle exec rake libyears

libyears-npm:
	cd npmjs/pray-cli && npm run libyears

# Requires the GitHub tag to exist. Updates sibling amkisko/homebrew-tap.
bump-homebrew:
	@test -n "$(VERSION)" || (echo "could not read version from Cargo.toml" >&2; exit 2)
	$(HOMEBREW_TAP)/scripts/bump-formula.sh \
		--formula pray \
		--tag "$(TAG)" \
		--repository kiskolabs/pray \
		--commit

# Manual release helpers. Language registries default to dry-run / build-only.
# Use scripts/release/*.sh --publish (or make release-* with care) to push.
release-dry-run:
	./scripts/release/all.sh --dry-run --root "$(ROOT)"

release-crates:
	./scripts/release/crates.sh --publish

release-npm:
	./scripts/release/npm.sh --publish

release-jsr:
	./scripts/release/jsr.sh --publish

release-rubygems:
	./scripts/release/rubygems.sh --publish

# Requires GitHub tag v$(VERSION). Rewrites packaging/aur/pray-cli/PKGBUILD.
bump-aur:
	./scripts/release/aur_bump.sh

release-distribution:
	@args="--root $(ROOT)"; \
	if [ -n "$(SERVER)" ]; then args="$$args --server $(SERVER)"; fi; \
	if [ -n "$(SIGNING_KEY)" ]; then args="$$args --signing-key $(SIGNING_KEY)"; fi; \
	./scripts/release/distribution.sh $$args

# Registries, then annotated tag, then GitHub Release (all.sh). Wipe target/ after.
# Resume: make release-all FROM=npm  or  make release-all ONLY=github
release-all:
	@args="--publish --root $(ROOT)"; \
	if [ -n "$(SERVER)" ]; then args="$$args --server $(SERVER)"; fi; \
	if [ -n "$(SIGNING_KEY)" ]; then args="$$args --signing-key $(SIGNING_KEY)"; fi; \
	if [ -n "$(FROM)" ]; then args="$$args --from $(FROM)"; fi; \
	if [ -n "$(ONLY)" ]; then args="$$args --only $(ONLY)"; fi; \
	./scripts/release/all.sh $$args
	$(MAKE) clean

# Annotated tag vX.Y.Z at HEAD from CHANGELOG. Pushes github.com URLs before mirrors.
release-tag:
	./scripts/release/tag.sh --publish

# GitHub Release notes for the workspace version (after the tag is on github.com).
release-github:
	./scripts/release/github.sh --publish

release-github-sync:
	./scripts/release/github.sh --publish --all
