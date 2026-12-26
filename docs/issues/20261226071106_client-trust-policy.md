# Client trust decisions before Pray 2.0.0

## Participants

Andrei Makarov

## Decisions

Check the effective local rule before and after each CLI edit. Keep the longest-prefix selection in RFC 0060. Materialize the previous decision when creating a child with an edit. A hand-written rule still replaces its parent. Reject ambiguous instructions and invalid policy state before changing policy or accepting guidance. Use disposable homes and the local unsigned registry fixture.

## Effects

Started 2026-12-26 07:11 UTC at 0423091 plus the existing working changes. Ranked observations and the order for the pressure trials follow.

1. Rust and Ruby accepted a previously denied registry after a scoped commit-signing edit. Restore the inherited restrictions in Rust, then Ruby. Check Ruby key command dispatch separately.
2. TypeScript changed the global policy when passed a key scope or a scoped switch. Check key edits first, then switches. Preserve valid explicit global boolean commands.
3. Unrecognized or incomplete policy entries left unsigned installation enabled. Check parsing and validation in each reader.
4. Absent and invalid policy files produced the same decision in several paths. Check the original home and the temporary copy.
5. Contradictory CLI switches succeeded. Check refusal before persistence and exercise the package switch from RFC 0050.

Use zero unexpected decisions or unintended writes at 100 additional unrelated rules as the primary security target per trial. Reuse the release pressure harness with 50 iterations and unchanged limits as a separate regression gate. Keep the 100-package measurement observational.

### Findings and corrections

The [CLI regression matrix](../../usr/scripts/verification/trust.rb) uses local files, a disposable policy home and the registry fixture. Run `make verification-clis` and `ruby usr/scripts/verification/trust.rb`. The initial matrix stopped each group at the first discrepancy. Separate probes checked individual commands, normal and temporary homes, and policy syntax. Independent review caught the difference between sparse TOML and explicit defaults, the Ruby dispatch failure and the direct TypeScript directory refusal. The following ratings describe the working tree before this pass. They assume an operator makes the named change. They do not assume remote control over the policy file.

1. High impact, high confidence. In Rust and Ruby, setting commit signing under a denied parent admitted an unsigned package. The new child started with permissive defaults. Both now copy the most specific existing rule before changing one field. The key import and interactive paths use the same operation. Ruby also passed keyword arguments to four positional CLI handlers. The original key command exited 1 before writing. Its subsequent install could only be checked after fixing dispatch.
2. High impact, high confidence. TypeScript used a global edit for a scoped key and changed a global denial to approval. It now targets the requested scope. The first correction inadvertently narrowed unscoped revocation. A failing compatibility case restored its historical all-scope behavior. The [operator guide](../static-distribution.md#require-signed-packages) explains how later edits to a parent interact with saved copies and how to deny a source.
3. Medium impact, high confidence. Contradictory flags returned success. The commands now reject repeated prefixes and repeated decisions before saving, including duplicate prefixes on imports. Ruby and TypeScript now implement the package switch independently of the commit switch. A default-deny project can allow one registry, require signing, reject frozen reuse, then deliberately clear only the package requirement and retry.
4. Medium impact, high confidence. Unknown requirements, missing prefixes and duplicate prefixes allowed unsigned installs. Ruby additionally accepted wrong field types. The readers validate all rules, including unmatched entries. The write path checks the policy before saving. The matrix checks nine malformed shapes per client and unchanged project and policy bytes on refusal.
5. Medium impact, high confidence. All three treated a dangling policy link as absence. A directory enabled acceptance in all temporary homes and directly in Rust and Ruby. TypeScript already rejected a directory directly. Only an absent entry now selects defaults. A link to an existing regular file remains supported. The test did not simulate every permission error or concurrent file replacement.
6. Low impact, high confidence. A synthetic invalid TOML literal appeared on all three error streams. Ruby also printed the temporary home. The new diagnostics omit the value and path. The CLI test checks these separately and requires exit 2. A successful `trust show` intentionally displays policy. The review covers console text and error status only. No browser interface changed.

The local policy is durable user state. The temporary home is a per-command copy. The registry cache can be discarded. Restoring detached packages requires the approved lock and complete vendor snapshot. Every new command must recheck the effective rule even when the bytes are already available. Signature controls in `ruby usr/scripts/verification/registry.rb` cover signed and unsigned sources, an unapproved publisher, a legacy digest and changed snapshot bytes.

### Pressure trials

One primary outcome per trial was the number of incorrect decisions or unintended writes in the indicated cases. The limit was zero. The probes used three fresh processes per case with 100 unrelated prefix rules for edits and duplicate flags. Shape probes used malformed inputs and the filesystem probes used a directory or link in place of a file. The full matrix subsequently ran with 100 unrelated rules in valid and malformed files. No live registry was used.

1. Rust scoped switches and key edits passed 9 checks.
2. Ruby inherited restrictions passed 6 checks.
3. Ruby key command dispatch passed 6 checks.
4. TypeScript scoped key edits and rejected prefixes passed 12 checks.
5. TypeScript switch targeting and validation passed 18 checks.
6. Rust policy shape passed 27 checks.
7. Ruby policy shape passed 27 checks.
8. TypeScript policy shape passed 27 checks.
9. Rust file handling passed 12 checks.
10. Ruby file handling passed 12 checks.
11. TypeScript file handling passed 12 checks.
12. Rust switch validation passed 24 checks.
13. Ruby switch validation passed 24 checks.

The first Rust edit failed compilation and was corrected before measurement. The first file probe misclassified resolution exit 3 as failure. The original results showed no accepted lock. The corrected probe distinguishes direct resolution exit 3 from temporary copy exit 4. The first full stress run also compared the new rule against the first unrelated rule. The corrected expectation uses the declared parent. All 216 individual outcomes matched. Three successive `PRAY_TRUST_EXTRA_RULES=100 ruby usr/scripts/verification/trust.rb` runs passed 84 groups including TypeScript compatibility. The extra fixture tests signatures only through policy refusal. The separate registry suite exercises real signatures.

14. Rust frozen reuse, primary series child CPU milliseconds. The metadata preflight accepted a missing publisher in isolation. A separate caller check already guarded the full resolver. Keep the signature and artifact checks on cache, vendor and fresh paths. Apply both policy requirements from the same parsed rule. The new test in `cargo test --locked -p pray-core --test require_signed_packages` failed before the change and passed afterwards. The initial implementation retained a second read and gave no measured improvement. After removing that read from three call sites, eight alternating pairs on the debug CLI at 1,000 unrelated rules gave median CPU 19.04 to 12.40 ms and elapsed 29.77 to 23.48 ms. At ten rules CPU was 8.37 to 8.28 ms and elapsed 20.42 to 20.14 ms. Use the registry fixture, install once with `--strict`, then run `install --offline --frozen` with the same home. The observation applies to this local workload. No long-lived policy cache was added.

### Closed output

A full Rust run returned 0 for `trust show` with closed stdout instead of 1. This repeats the [earlier observation](20261222150339_git-update-progress.md). A separate experiment created a pipe, dropped the reader and wrote one byte 8,000 times. Zero writes succeeded in isolation. Eight succeeded while four threads spawned short-lived processes. This establishes that concurrent process creation can invalidate the fixture on the tested host. It cannot identify which process held the original reader. The [three pipe tests](../../crates/pray-cli/tests/closed_pipes.rs) now run in a separate executable. Every invocation waits for the only reader to close before spawning. The production output code and status assertions are unchanged. `cargo test --locked -p pray-cli --test cli_exit_codes --test closed_pipes` passed all eleven cases. Twenty further runs of the pipe group passed all sixty cases.

### Registry and installation controls

The prior [local bundle](20261226064441_release-timing-and-staged-crates.md#final-verification) predates these fixes. Rebuild any release artifacts from the chosen final source.

Run `ruby usr/scripts/lock-matrix.rb pressure` with both Pray homes set to the same disposable directory. Set the default to deny, add 100 unrelated deny rules and allow only the prefix `distribution`. All 27 cases passed across one, ten and 100 parents plus a shared pin. The checks compared versions, rendered bodies and span owners, then required an unchanged lock and output on frozen offline replay. With 100 parents the medians in milliseconds for first and frozen install were 416.64 and 46.63 in Rust, 2867.28 and 363.70 in Ruby, and 3292.18 and 257.16 in TypeScript. Three rotated samples per client overlapped model checks. These are observations without release thresholds.

`ruby usr/scripts/verification/installed.rb OUTPUT` passed with the local npm cache after the first sandboxed attempt returned EPERM. The release executable, gem and two npm packages passed `shasum -a 256 -c SHA256SUMS`. Reinstalling the four files into temporary directories and selecting those executables in the same CLI harness passed all 28 groups. No publication or installation into the user's persistent environment was performed.

### Validation record

The commands below used macOS ARM64. Sandbox listener restrictions affected the Rust and TypeScript suites. RuboCop initially lacked a writable cache. The successful runs used loopback test listeners and a project-local Ruby cache. The Rust suite found the separate pipe fixture failure before isolation.

- `CI=1 make test-rs` passed after pipe isolation.
- `make test-rb` with `RUBOCOP_CACHE_ROOT` under the run directory passed 636 property cases and eight invariants. `make -C rubygems/pray-cli mutate` killed all nine mutations.
- `make test-ts` passed 324 core and 110 CLI tests. `npm --prefix npmjs/pray-core run lint` and `npm --prefix npmjs/pray-cli run lint` passed.
- `cargo fmt --all -- --check`, `cargo clippy --workspace --all-targets --all-features --locked -- -D warnings`, `make loc-check rfc-ids` and `git diff --check` passed.
- `ruby .agents/skills/security-audit/scripts/validate_run.rb --target target/verification/20261226071106/before --run-directory target/verification/20261226071106` passed. The validator checks the six finding records, coverage and source locations against the saved pre-change client files. It does not check the truth of the findings. The checked artifacts are local and disposable.

- `make -j2 -k formal-check model-check` passed. The run included 43 model claims, six expected counterexamples, 75,258 range, catalog and package comparisons without disagreements, 324 frozen transitions, 18 detached transfers and all 28 policy groups. The models do not prove the implementation correct on arbitrary inputs.
- `make size-check` passed all five limits. The Rust executable was 9,306,624 bytes. The gem used its entire 147,456-byte allowance. The npm core archive used 161,693 bytes packed, 491,372 unpacked and 399 of 400 entries.

### Release pressure checks

`ruby scripts/pressure-bench.rb --self-test` passed. The direct ten-package Ruby probe separated parse, resolve, render and lock p95 at 627.46, 1634.12, 122.71 and 171.29 microseconds. Its total elapsed and CPU times were 99.54 and 99.51 milliseconds. The baseline and two final `PRAY_PRESSURE_SAMPLES=5 make -s pressure-bench PRESSURE_ARGS="--gate --json"` runs all passed with matching output digests at one, ten and 100 packages. Each run used 45 processes, five warmups and 50 measured iterations. Timing and process-lifetime peak RSS ceilings stayed unchanged. The 100-package results are observational.

Median elapsed times at ten packages in milliseconds, baseline then final runs, were Rust 35.18, 36.72 and 36.69, Ruby 104.80, 108.31 and 113.07, and Node 70.49, 75.94 and 74.65. The final medians were higher in all three clients. The release fixture is distinct from the 1,000-rule experiment. These runs do not establish an overall speedup or isolate the reason for the change. The raw local record is `target/verification/20261226071106/measurements.json`. Finished at 07:36 UTC.

## Next

Use the [remaining zero-trust work](20261225101200_zero-trust-policy-and-distribution.md#next) for per-package rights, network services, mirror acceptance and freshness. Test concurrent policy replacement and interrupted policy writes separately. These checks assume stable homes during a command. A trusted signature cannot grant tool permissions. No external registry, production service, remote CI or Windows deployment was assessed.

## Source

[Client policy](20261225101200_zero-trust-policy-and-distribution.md#client-policy) and [RFC 0050](../../rfcs/0050-security-and-trust.md).
