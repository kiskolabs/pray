# How far Pray enforces zero trust

Pray provides useful integrity checks once a consumer has trusted inputs. The weak point is deciding whose inputs to accept. A successful strict install can begin with an unsigned package. Even after an operator requires signatures, the three clients can disagree about whether to install the same package. The 2.0.0 release notes should qualify publisher enforcement by client until the policy checks agree.

## Participants

Andrei Makarov

## Decisions

Assess the local 2.0.0 working tree on 2026-12-25, based on `0423091` with uncommitted changes. Use [RFC 0050](../../rfcs/0050-security-and-trust.md) and [RFC 0060 §29.4](../../rfcs/0060-distribution.md#294-zero-trust-verification-and-engine-agnostic-annotations) as the product contract. Treat [RFC 0104](../../rfcs/0104-federation-transports.md) as experimental. This review records evidence and recommendations. It changes no release decision.

Use [NIST SP 800-207 §2.1](https://nvlpubs.nist.gov/nistpubs/SpecialPublications/NIST.SP.800-207.pdf) to ask which subject may act on which resource, under what policy, and when the system checks again. Pray controls part of the path from publisher to agent. An enterprise architecture score would require evidence about identities, devices, deployments and downstream tools outside this repository.

Assume the consumer controls the verifier, its policy, the starting lock and the review of changes to those files. Treat the catalog, package data, peer annotations, cached copies and submitted feedback as separate inputs. A repository that supplies both the instructions and a replacement lock still needs independent review.

## Effects

### Client policy

A fresh install compares the archive and declared tree with metadata. On reuse, a receipt can tie a directory to an earlier archive hash while the client recomputes the declared tree. A receipt does not recover the original archive. See [Rust](../../crates/pray-core/src/registry_cache.rs), [Ruby](../../rubygems/pray-cli/lib/pray/registry_integrity.rb) and [TypeScript](../../npmjs/pray-core/src/registry/install.ts).

When one source supplies the bytes, hashes and signing key, matching them establishes consistency. To identify an authorized publisher, the consumer needs an independently approved key and scope. The [README](../../README.md#publishing-and-signatures) makes that distinction. [SLSA v1.2 verification steps 1–2](https://slsa.dev/spec/v1.2/verifying-artifacts) likewise separate trusted identities from expected inputs. Pray's package signature covers the artifact and tree hashes. This review establishes no build provenance level.

**Observed exit codes** in Rust, Ruby, TypeScript order. Each setting gave the same three results for a fresh `install --strict`, and for both `verify --strict` and `install --offline --frozen` after tightening policy on an existing installation. Each setting ran alone against the unsigned local catalog.

- Default policy gave `0 / 0 / 0`. Signatures are optional by default. [RFC 0020](../../rfcs/0020-resolve-and-lock.md) also uses strict installation to reject yanked versions.
- `require_signed_packages = true` gave `3 / 0 / 3`. Rust and TypeScript reported signature errors.
- A nonempty `allowed_publishers` list gave `3 / 0 / 3`.
- `allow = false` gave `0 / 0 / 3`. [RFC 0060 §29.6](../../rfcs/0060-distribution.md#296-client-git-source-trust-policy) describes optional policies in the context of Git and remote sources. Local registry scope needs an explicit decision. These results establish neither Git behavior nor a violation on every transport.

**Confirmed, observed** · `policy-omission/registry/Pray::Registry.resolve_selected/managed-output`. The Ruby client accepted an unsigned version supplied by a catalog author under an explicit signature requirement. It wrote both `Prayfile.lock` and `INSTRUCTIONS.md` on first use. Both other clients left those files absent. All three preserved their existing files on the two subsequent checks, but Ruby reported success.

The [Ruby policy reader](../../rubygems/pray-cli/lib/pray/trust.rb#L60-L88) selected the required rule in an isolated check. Its list formatter omits this field. Local and fetched metadata converge in [resolve_selected](../../rubygems/pray-cli/lib/pray/registry.rb#L55-L100). This path checks hash fields and can reuse the package without enforcing the rule. The [publisher check](../../rubygems/pray-cli/lib/pray/trust.rb#L122-L138) returns early if signature or fingerprint is absent. The [legacy digest check](../../rubygems/pray-cli/lib/pray/registry.rb#L176-L193) cannot authenticate an Ed25519 publisher.

Compare [Rust selection](../../crates/pray-core/src/registry_resolution.rs), [signature verification](../../crates/pray-core/src/package_integrity.rs) and [publisher policy](../../crates/pray-core/src/client_trust/ssh_host.rs) with [TypeScript selection](../../npmjs/pray-core/src/registry/index.ts) and [verified signer policy](../../npmjs/pray-core/src/registry/signature.ts). Both reject this input before reuse. This example does not establish that every valid or invalid signer is handled identically.

Severity is moderate for the demonstrated local policy failure. Confidence is high and the result repeated whenever the stated inputs were present. The policy failure matters most when an operator relies on Ruby as the only publisher check. No remote compromise or execution was observed. The Ruby registry resolver should enforce the effective rule before accepting any copy and explicitly refuse unsupported assurance modes. The [policy regression criteria](../issues/20261225101200_zero-trust-policy-and-distribution.md#client-policy) cover the accepting and refusing cases.

### Peer import

[RFC 0060](../../rfcs/0060-distribution.md#summary) requires both hashes at every hop. An install check protects that consumer. A mirror needs a separate decision before it republishes a peer's claims.

- [Rust sync](../../crates/pray-cli/src/sync_command.rs#L163-L220) hashes new archive bytes and passes the supplied tree hash to signature verification. [Deriving metadata](../../crates/pray-core/src/derived_metadata.rs) does not compare the unpacked tree to that claim. Matching local versions can merge annotations without refetching.
- [Ruby sync](../../rubygems/pray-cli/lib/pray/sync.rb#L78-L105) checks conflicts and the new artifact hash before writing. This path lacks the installer's independent tree and signature checks.
- [TypeScript sync](../../npmjs/pray-core/src/sync/index.ts#L44-L90) selects the last non-yanked entry in peer order. Its [installer](../../npmjs/pray-core/src/registry/install.ts#L81-L113) checks a supplied signature, package identity and recomputed tree. That refutes a blanket claim that all mirrors omit tree checks. The writer copies metadata for the whole package after checking the selected artifact. It does not apply the client's `trustedRegistrySigner` decision to every advertised version.

**Needs validation** · `incomplete-verification/peer/sync/catalog`. These are source observations. Whether a lower-trust peer's inconsistent version becomes usable depends on the import path, stored state and later client checks. The missing evidence is a controlled peer run that inspects the durable catalog, index and consumer result independently after acceptance, refusal and interruption.

### Registry writes

[Rust push authorization](../../crates/pray-core/src/push_auth.rs) considers bearer credentials, stdio and SSH publishers. With no configured publishers or supplied credentials, its tests admit a loopback bind and deny a public bind without explicit open push. [Static writes](../../crates/pray-cli/src/server_static.rs) and [federation writes](../../crates/pray-cli/src/server_federation.rs) call this policy. [TypeScript PUT](../../npmjs/pray-core/src/serve/index.ts) also depends on the bind host. [Ruby dispatch](../../rubygems/pray-cli/lib/pray/serve.rb#L101-L122) accepts feedback and lacks an equivalent package PUT route.

**Needs validation** · `implicit-trust/http/authorize_distribution_push/distribution`. The bind decision is observed. Exposure through a proxy is an inference. The [tunnel guide](../../README.md#local-serve-behind-cloudflare-zero-trust-tunnel) recommends extra protection for writes, but its localhost example alone establishes no caller identity. [Cloudflare Access protection](https://developers.cloudflare.com/cloudflare-one/access-controls/access-settings/require-access-protection/) is a separately configured control. The review had no deployment configuration or authorization trace to establish which external callers could reach those routes. Check the effective route policy and verify denials in an isolated deployment before exposing mutations.

### Managed instructions and feedback

[Strict verification](../../rfcs/0020-resolve-and-lock.md#322-verify-and-drift-contract) rejected changed span owners, exports and source checksums with exit 6 in all three clients. Duplicate package rows failed with 2. Unsupported verification records, render digests and annotation provenance failed with 8. This protects against silently accepting unsupported evidence. It does not establish verification of those claims. A license-only edit in a path package's unlisted specification still passed strict verification and changed license inspection.

With the [path fixture](../../fixtures/resolver/path-package), a managed text edit made `verify --strict` and `drift` return 6 everywhere. Changing only LF to CRLF made both return 0 everywhere, while `install --offline --frozen` returned 5 and preserved the file. Managed span checks normalize line endings in [Rust](../../crates/pray-core/src/hashing.rs#L34-L69), [Ruby](../../rubygems/pray-cli/lib/pray/hashing.rb#L25-L37) and [TypeScript](../../npmjs/pray-core/src/hashing.ts#L15-L31). Exclusive files have separate byte checks in [Rust](../../crates/pray-core/src/verify/provisioned.rs), [Ruby](../../rubygems/pray-cli/lib/pray/verify_provisioned.rb) and [TypeScript](../../npmjs/pray-core/src/verify/provisioned.ts). RFC 0060 allows equivalent deterministic checks. The newline result distinguishes two guarantees and does not show that an edited instruction passed. User-authored prose outside spans has separate ownership.

The [README feedback description](../../README.md#confession-feedback) and RFC 0050 describe signed feedback. [Rust](../../crates/pray-cli/src/confess.rs#L102-L120), [Ruby](../../rubygems/pray-cli/lib/pray/confess.rb#L32-L47) and [TypeScript](../../npmjs/pray-core/src/confess/index.ts#L46-L73) compute an unkeyed SHA-256 digest of serialized data. The claim that this field proves sender identity is **rejected**. A signer label and timestamp supply no independent authentication. No evidence here shows that feedback grants access.

### Reproduction and limits

1. Build with `cargo build --offline --locked -p pray-cli` and use the TypeScript build from `make test-ts`. Run `target/debug/pray`, `ruby rubygems/pray-cli/bin/pray` and `node npmjs/pray-cli/bin/pray.js` with `--path` pointing to separate copies of [registry-distribution](../../fixtures/resolver/registry-distribution). Use a new empty home outside each project for `HOME`, `PRAY_HOME` and `PRAY_USER_HOME`. Disable version checks with `PRAY_NO_VERSION_CHECK=1`. The unsigned `sample/base` entry has both hashes.
2. Run the three client commands above under defaults. Write a single setting under `[default]` in `$PRAY_HOME/trust.toml`. For the publisher case use a one-element string array containing `SHA256:` followed by 64 uppercase A characters. Run the verification and frozen commands again. Separately install with the rule present from the start. Check exit status and compare lock and target bytes. Inspect `trust list` and check Ruby's `Pray::Trust.best_rule(Pray::Trust.load_policy_or_default, "distribution").require_signed_packages` directly.
3. For the path control run `install --offline`. From the original output separately convert LF to CRLF and replace `resolver fixture` with `local edit`. Compare the three checks and ensure they preserve the file. Rerunning the policy and output experiments after the Rust build gave identical results.
4. `ruby usr/scripts/verification/observations.rb` passed its lock, inspection and catalog controls. The following focused suites also passed.

```sh
cargo test --offline --locked -p pray-core --all-features --lib push_auth::tests
cargo test --offline --locked -p pray-core --all-features --test package_signature --test require_signed_packages --test publish_tokens
(cd rubygems/pray-cli && bundle exec rspec spec/pray/trust_spec.rb spec/pray/registry_spec.rb:125)
node --test npmjs/pray-core/dist-test/registry/{cache,install,signature}.test.js npmjs/pray-cli/dist-test/install-signed.integration.test.js
```

Rust ran 2 authorization tests and 11 integration tests, Ruby 9 examples and Node 6 tests. These suites did not catch the Ruby policy difference. An independent source review challenged the findings, including the delegated TypeScript tree check and the distinction between local bind and public access. No live service, real credentials, downstream agent, remote CI or performance gate was exercised.

## Next

Use the [prioritized acceptance checks](../issues/20261225101200_zero-trust-policy-and-distribution.md#next). Until the clients agree, use an independently configured verifier on a tested path with both required signatures and approved publisher keys. Review changes to the lock and resulting instructions before granting an agent access to tools. Serve a read-only distribution where only downloads are needed.

## Source

The linked contracts, implementations and local checks above support the assessment. Related work includes the [original output verification issue](../issues/20260627104529_zero_trust_render_verification.md) and the [formal review and its limits](../issues/20261225095057_pray-2-refinement-and-replay.md).
