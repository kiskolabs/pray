# Frozen install rejects its own compose lock

## Participants

- Andrei Makarov (@amkisko)
- Vesa Vänskä (@vesan) (GitHub reporter)

## Decisions

Use the destination layout for both lock generation and locked verification. Frozen mode must reject changes to compose targets and provisioned files without repairing them. Explain how to preserve deliberate changes when a managed block prevents installation.

## Effects

The Rust regression first installs an embedded local fragment and a package fragment, inserts unmanaged text before the managed blocks, and installs again to record the final layout. Before the fix, render check passed and frozen install exited 6 with a lock update message. The same test now accepts both frozen and locked installs and checks that their destination and lock bytes match the installed state. Ruby and TypeScript already laid out targets when building the lock and passed the layout regression.

The second regression reproduced a successful frozen check with a missing provisioned file in Rust and Ruby. Frozen installs now reject a missing file in both implementations. The Rust regression also checks refusal to overwrite edited bytes.

The terminal diagnostic identifies the file and block, then describes how to preserve local edits and regain a writable destination. The verification text describes the observed difference. The CLI test confirms that a rejected write preserves the changed file. `pray confess` sends feedback to a distribution point and has no effect on the generated file or lock.

Observed checks:

- `PRAY_CACHE=$(mktemp -d /tmp/pray-final-git-cache-XXXXXX) cargo test -p pray-cli --test install_lock_layout --test install_validation --test package_upstream` passed 24 cases.
- `RBENV_VERSION=4.0.10 GEM_HOME=/tmp/pray-audit-gems BUNDLE_FROZEN=true rbenv exec ruby -S bundle exec rspec spec/pray/render_reconciliation_spec.rb` passed 10 cases.
- `PRAY_CACHE=$(mktemp -d /tmp/pray-workspace-test-cache-XXXXXX) cargo test` passed 632 tests with 11 ignored. `cargo fmt --all --check`, `cargo clippy --workspace --all-targets -- -D warnings`, and `cargo test -p pray-core --test rfc_ids` passed.
- `npm --prefix npmjs/pray-core test` and `npm --prefix npmjs/pray-cli test` passed 279 and 78 tests. The corresponding `run lint` commands passed.
- `RBENV_VERSION=4.0.10 GEM_HOME=/tmp/pray-audit-gems BUNDLE_FROZEN=true rbenv exec ruby -S bundle exec rspec` passed 410 examples. Under the same environment, `bundle exec rubocop` checked 225 files without offenses.
- `make loc-check` reported 140 length warnings and zero failures. `make size-check` passed all five limits after consolidating the registry signature checks. `git diff --check` passed.

## Source

- [GitHub issue #77](https://github.com/kiskolabs/pray/issues/77)
- [RFC 0020](../../rfcs/0020-resolve-and-lock.md)
- [RFC 0030](../../rfcs/0030-render-markers-ownership.md)
