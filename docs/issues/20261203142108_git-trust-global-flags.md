# Git trust and temporary home review

## Participants

- Andrei Makarov (@amkisko)

## Decisions

- Scope the review from argument parsing through the temporary home, Git revision selection, consent, policy writes, and catalog materialization. Apply correctness and security fixes before reducing runtime and code.
- Use the persistent trust directory as the authority for `--rm`. A temporary copy holds the policy and signer files for one invocation. Git object and catalog caches are derived from the origin and the revision selected by the manifest or lockfile.
- Require explicit terminal consent for new signer keys. Apply an approved key to the source rule or default rule chosen by the operator. Preserve the effective source restrictions when creating a more specific rule.

## Effects

- The CLI regression tests reproduced rejected Ruby and npm flags, missing Rust global scope, temporary home cleanup on early errors, and ambiguity with Rust's `trust list --global` option. Git child process checks verify the Rust environment during an actual command.
- Real SSH-signed commits reproduced incorrect signer selection on a pinned Rust revision and missing import hooks in Ruby and npm. The clients inspect the selected commit before materializing its catalog. The regression fixtures include an unsigned tip, no-input refusal, policy preservation, and an already approved signer. Ruby and npm preserve `require_signed_packages` when writing policy files shared with Rust.
- A pseudoterminal reproduced npm exiting on `EAGAIN` before the operator entered a response. After the fix, all three clients accepted a delayed confirmation and saved keys to the default rule. The terminal checks cover the prompt's scope and a pending reply. The specs cover error text for noninteractive sessions. Ruby and npm display the observed fingerprint with its original capitalization so operators can compare it with the Git signer fingerprint.
- The temp-home tests verify runtime isolation, cleanup after failure, copies of linked regular signer files, and refusal to traverse a nested directory link. The Rust regression also verifies an existing linked policy.
- Calibrated the pressure meter with `ruby scripts/pressure-bench.rb --self-test`. Distinct parse, resolve, render, and lock p95 inputs were 9.5, 100584.04, 20.0, and 4714.04 microseconds. The separate aggregate inputs were 3.5 ms wall time and 2.25 ms CPU time. The capture now retains all four stages and fixture byte counts.
- Ran `PRAY_PRESSURE_SAMPLES=3 make pressure-bench PRESSURE_ARGS='--gate --propose'` on Darwin arm64 at 1, 10, and 100 packages with five warmups and 50 iterations per sample. The comparison used an archive of `ee6b0b7` with the calibrated meter. Output digests matched across the three implementations at every load. The repository ceiling file rejected both the archived baseline and this change on the same host.
- Alternated the base and candidate in five sample pairs per load. Larger p95 swings received 11 additional sample pairs. At 100 packages, the repeated Rust resolve p95 paired median was +3.6%. At the low loads, probes with 25 warmups and 200 iterations put the Ruby render p95 at +0.0% and npm render p95 at -4.4% on the median paired change. Ruby loads its Git consent support only on the opt-in path.
- Used a separate `pray --rm trust show` probe at 1, 10, and 500 signer files of 128 bytes each. Wall time was the primary series. The 500-file step used ten alternating proof rounds with three pairs each. Ruby used a direct file copy and npm reused directory entry types. Ruby wall and CPU medians across the samples were 435.57 to 430.12 ms and 376.50 to 375.10 ms. npm medians were 281.63 to 283.37 ms and 265.79 to 262.27 ms. Process-lifetime peak RSS medians moved from 47.82 to 47.60 MB for Ruby and from 67.58 to 67.53 MB for npm. Every probe observed zero residual temporary state. Network was outside both local probes.
- `make size-check` passed. The Rust release binary, Ruby gem, and npm core archive each fit their published delivery budgets.

## Validation

- `cargo test --locked` passed 629 tests. `cargo clippy --locked --workspace --all-targets` and `cargo fmt --all --check` passed.
- `RBENV_VERSION=4.0.7 bundle exec rspec` passed 402 examples from the Ruby package. RuboCop with `--cache false` reported zero offenses across the nine changed Ruby source and spec files.
- From the npm workspace, `npm test --workspace pray-core` passed 269 tests and `npm test --workspace pray-cli` passed 74 tests. Both package lint scripts passed.
- `make loc-check` reported 140 warnings and zero failures. `git diff --check` passed.

## Next

- Confirm the published timing and RSS ceilings on their reference runner. The local gate failed on the archived baseline. The ten repeated proofs cover the two copy optimizations and provide no basis to ratchet the published ceiling.

## Source

- [Distribution and trust contract](../../rfcs/0060-distribution.md)
- [Rust CLI regression tests](../../crates/pray-cli/tests/global_flags.rs)
- [Ruby Git signer import specs](../../rubygems/pray-cli/spec/pray/git_trust_import_spec.rb)
- [npm Git signer import tests](../../npmjs/pray-core/src/trust/prompt.test.ts)
- [Pressure meter](../../scripts/pressure-bench.rb)
- [Published pressure ceilings](../../scripts/pressure-ceilings.json)
