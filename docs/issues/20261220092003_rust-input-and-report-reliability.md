# Rust input validation and write reports

## Participants

Andrei Makarov (@amkisko)

## Decisions

Audit the Rust CLI, parser, transport adapters and registry operations at 739c52d with the pending local changes. Keep the existing file formats and numeric exit codes. Test on local files, sockets and subprocesses. No dependency or published benchmark limit changes.

Use checked conversions at input boundaries. A missing value can select a default. A present value must satisfy the field type and domain. Propagate recoverable errors. Check whether a caller actually enforces the invariant before removing an assertion. Include implicit panic paths in argument decoding and output.

## Effects

Findings in priority order. Confidence is high for the observations below. The clock and scheduling risks are inferences from the source.

1. High. Closing stdout aborted the release installer before commit. The next strict verification failed. The CLI now buffers reports on the synchronous project command thread and writes them after the journal commits and the owner releases the project. Errors discard the pending report. A closed status pipe returns success after a successful write. Missing required output returns 1. The error identifies a completed write. This costs up to one buffered report per command.
2. Medium. Both target syntaxes converted -1 to the largest unsigned byte limit and ignored string values. The shared parser rejects nonpositive, noninteger and out-of-range values. A 120-byte fixture passed at 120 and failed at 119. A second pass found that formatting rejected valid limits and the proposed migration left the limit on a target without outputs. Keep the legacy targets together when shared inputs feed a limited output. Reparse and compare the resulting manifest excluding deprecation diagnostics. The regression checks enforcement before and after two formatting runs.
3. Medium. A negative sync cursor hid every package. A malformed cursor requested the entire index. The reference server accepts a missing cursor or one integer from 0 through `i64::MAX`. Invalid or repeated HTTP cursors and invalid RPC values return 400 before lookup. Compare signed seconds and format only the response. A package published at 42 appears at 41 and disappears at 42.
4. Medium. HTTP, federation, P2P and torrent construction silently replaced bad settings with defaults. The adapters now propagate a settings error without echoing the configuration. HTTP also rejects invalid header names and values. Tests exercise empty settings, valid timeouts, negative values and strings.
5. Medium. A non-Unicode argument, a closed diagnostic stream and output from version, trust and sync could panic. Argument errors now report only the position. Diagnostics preserve the primary status. Clippy rejects direct print macros in the CLI. A repeat sync with a closed pipe preserves the artifact. The single-thread runtime now drives only transport calls. Previously archive and filesystem work ran inside the future. No latency gain is assumed.
6. Medium. The SSH agent reader accepted a length over 16 MiB and tried to read the body. The shared frame reader rejects it before allocation. Request lengths are checked. The public key readers accepted trailing bytes inside a decoded key. They now share the fixed Ed25519 field layout and still allow an external comment. No signature algorithm changed.
7. Low. EOF in a partial RPC length field looked like a successful shutdown. Only EOF between frames is clean. The test covers zero through four header bytes before and after a complete frame and multiple requests on one stream.
8. Low. Archive extraction created a missing temporary root and the old name generator assumed time after the Unix epoch. Use an exclusive directory with a random name and mode 0700 on Unix. The subprocess regression isolates `TMPDIR`. No host clock changes were needed.
9. Low. Four unused functions failed strict Clippy without default features. Compile them with their auth callers. A 100-package parser fixture also exposed rejection of extra whitespace before the template block opener.

### Regression checks

The following commands reproduced failures before the corresponding fixes. The focused reruns and workspace checks cover the corrected paths. The first sandboxed HTTP fixture could not bind a local port. Rerunning with local port access exposed the expected broken pipe.

```text
cargo test --locked --no-fail-fast -p pray-core -p pray-cli --lib --test parser_fuzz --test cli_exit_codes
cargo test --locked -p pray-core --test parser_fuzz mixed_surface
cargo test --locked --all-features --no-fail-fast -p pray-transport -p pray-cli --test config --test stdio_frames --bin pray -- invalid_since accepts_eof sync_cursor rejects_malformed_settings
cargo test --locked --all-features --no-fail-fast -p pray-transport -p pray-cli --test config --bin pray -- agent_reply agent_message rejects_invalid_default_headers
cargo test --locked --no-fail-fast -p pray-core -p pray-cli --test package_signature --test cli_exit_codes -- ssh_key_readers closed_report_pipe
cargo test --locked --no-fail-fast -p pray-core -p pray-cli --test parser_fuzz --test derived_metadata --test install_sync -- quoted_values archive_extraction sync_pulls
cargo test --locked -p pray-cli --test install_sync sync_pulls
cargo test --locked -p pray-cli --test cli_exit_codes required_output
cargo clippy --locked -p pray-cli --no-deps -- -D clippy::print_stdout -D clippy::print_stderr
cargo test --locked -p pray-cli --test cli_exit_codes formatting_preserves
cargo clippy --locked -p pray-cli --no-default-features --no-deps -- -D warnings
```

### Validation

The default and all-feature suites ran concurrently. One default run failed inside the host fixture rename with `IsADirectory`. The helper used only a shared label and a timestamp to name each directory. A clock collision in that run is inferred. A fixed-time copy of the helper reproduced a shared directory, while 24 ordinary concurrent processes did not. The helper now creates a fresh directory exclusively using random bytes. The fixed-time check passed and a repeat of 24 processes created 24 distinct directories.

- The repeat of `cargo test --locked` passed 734 tests and skipped 12. All 12 ran separately and passed.
- `cargo test --locked --workspace --all-features --no-fail-fast` passed 733 tests and skipped 12 before the formatter regression was added.
- `cargo test --locked --workspace --all-features --test host_package_boundaries --test host_package_sources --test cli_exit_codes --test format_manifest --test config --test stdio_frames` passed 31 tests.
- `cargo test --locked -p pray-core --test host_package_boundaries --test host_package_sources` passed all seven tests.
- `cargo test --locked -p pray-core --no-default-features --test package_signature` passed all eight tests.
- `cargo test --locked -p pray-cli --test install_sync --test install_sync_discovery --test install_ssh_stdio --test revision` passed, including repeated sync and restart.
- `PROPTEST_CASES=4096 cargo test --locked --release -p pray-core --test parser --test parser_fuzz --test format_manifest` passed 58 tests, including escaped and unescaped Unicode strings, map keys and unterminated strings.
- `cargo test --locked -p pray-bench --test related_scaling --test scaling -- --ignored --nocapture --test-threads=1` passed five scaling checks. The related reference count increased from 1000 to 8000 and the normalized parse ratio was 1.05.
- `cargo test --locked -p pray-bench -p pray-core --test index_scaling --test source_scaling --test update_scaling --test git_source_fetch_bytes -- --ignored --nocapture --test-threads=1` passed six checks. The local Git transfer check recorded unchanged clone bytes as the unused artifact grew from 256 KiB to 1 MiB.
- `cargo test --locked --release -p pray-core --lib shared_dependency_four_parents_match_exhaustive_assignments -- --ignored --nocapture` checked 1048576 cases. The solver missed none of the 152128 feasible cases. The maximum was 112 lookups.
- `cargo build --locked --release -p pray-cli` passed. The executable grew from 9465616 to 9482064 bytes. In debug and release, a 128-output local fixture had no journal or owner at the first byte. Closing the pipe then returned 0 for install and 1 for update with JSON output. Both passed strict verification. Both forms of a 120-byte limit survived formatting.

The following checks passed. The line count check reported 167 warnings and no failures.

```text
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo clippy --workspace --all-targets --all-features --locked -- -D warnings
cargo clippy --locked -p pray-cli --no-default-features --no-deps -- -D warnings
cargo clippy --locked -p pray-cli --no-deps -- -D clippy::print_stdout -D clippy::print_stderr
cargo fmt --all --check
make loc-check
git diff --check
```

The optional Clippy inventory counted 45 explicit casts, 13 `unwrap` calls and 13 `expect` calls, down from 57, 14 and 17. Count one general conversion or method warning per occurrence, excluding pray-bench and test targets. The inventory includes guarded invariants and is not a defect count.

```text
cargo clippy --locked --workspace --all-features --lib --bins --no-deps --message-format=short -- -W clippy::unwrap_used -W clippy::expect_used -W clippy::as_conversions -W clippy::cast_possible_truncation -W clippy::cast_possible_wrap -W clippy::cast_precision_loss -W clippy::cast_sign_loss -W clippy::cast_lossless -W clippy::panic -W clippy::unreachable -W clippy::indexing_slicing -W clippy::string_slice -W clippy::let_underscore_must_use -W clippy::unwrap_in_result
```

## Next

Keep the published pressure limits unchanged. The [pressure record](20261220092435_rust-parser-measurements.md) records eight baseline breaches, seven on the first combined run and eight on the final repeat. The parser experiment used local fixtures. It does not measure network latency. Check large reports separately if the extra buffered output becomes material.

## Source

- [CLI exit codes](../cli-exit-codes.md)
- [Formatting policy](../../rfcs/0040-cli-surface.md#63-formatting-policy)
- [Federation](../../rfcs/0104-federation-transports.md)
- [CLI regressions](../../crates/pray-cli/tests/cli_exit_codes.rs)
- [Stream regressions](../../crates/pray-cli/tests/stdio_frames.rs)
- [Parser properties](../../crates/pray-core/tests/parser_fuzz.rs)
- [Transport configuration](../../crates/pray-transport/tests/config.rs)
