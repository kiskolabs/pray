# Frequency export verification

## Participants

Andrei Makarov

## Decisions

Retain the existing summary and input budgets. Use [RFC 0128](../../rfcs/0128-text-analysis.md#frequency-export) for opt-in tabular output across the three clients. Count every occurrence in the selected documents, group by normalized text and preserve original spans. Resolve document and spelling indices within each row so a filtered JSONL record remains usable. Frequency output rejects redaction and invalid UTF-8. Never log the full reports in CI.

## Effects

Worktree at `1677202` plus local prayer input and analysis changes. The first `ruby usr/scripts/lock-matrix.rb frequency` failed with usage errors in all clients. The same test passed first for Rust, then Ruby and finally TypeScript. An additional control detected Ruby stripping a NUL at either edge of a segment. Restricting trimming to ASCII whitespace preserved both the exact original and its start column.

The previous command limited each ranking to 100 and omitted singleton phrases and sentence text. The export validates all cases before the first byte, holds the selected text and spans, and builds one ranking at a time. Sorting requires the distinct keys of the current ranking. Long paths and frequent terms can still produce large records. Streaming does not bound an individual record to a spreadsheet cell. No new dependency, cache, source write or network request.

### Evidence

Run from the root with freshly built clients. The four commands below produced matching rows at 165,190 distinct combinations of unit, width and key across 105 installed files. A separate CSV reader decoded nested JSON cells and compared every field to both JSONL streams. Per-row document counts and variant counts summed to the occurrence count and matched the location count. The JSON array matched the Rust JSONL objects in order. All normalized keys and counts matched the earlier standalone workspace extraction. The CSV was 41,762,710 bytes, JSONL 58,477,847 bytes and JSON 58,477,849 bytes.

```sh
D=$(mktemp -d)
config=testdata/shared/analysis/frequency.json
target/release/pray analyze --config "$config" --format jsonl > "$D/workspace.jsonl"
ruby rubygems/pray-cli/bin/pray analyze --config "$config" --format csv > "$D/workspace.csv"
node npmjs/pray-cli/bin/pray.js analyze --config "$config" --format jsonl > "$D/node.jsonl"
target/release/pray analyze --config "$config" --json > "$D/workspace.json"
```

With a temporary copy of `fixtures/render/compose-fragment/packages/base`, set the note to 250,000 repetitions of `ää` followed by a space each. Select `{"frequency":{"units":["words"]}}`. All three clients returned one JSONL row with all locations and a final scalar column of 749,998. One more token produced exit 5 with zero output bytes in each client.

The full suites used `GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false` for temporary test commits. The sandbox denied loopback sockets for all three suites. Reruns with loopback access passed. No changes to Git configuration.

| Command | Result |
| --- | --- |
| `cargo build -p pray-cli` and `cargo build --release -p pray-cli` | Both built |
| `cargo test --locked` | 746 passed, 12 ignored |
| `cargo test --locked -p pray-core --test rfc_ids` | 5 passed after the specification update |
| `cd rubygems/pray-cli && bundle exec rspec` | 519 passed |
| `npm test --prefix npmjs/pray-core && npm test --prefix npmjs/pray-cli` | 301 and 101 passed |
| `ruby usr/scripts/lock-matrix.rb frequency analysis analysis-edge` | All nine combinations passed |
| `ruby usr/scripts/prayer-corpus/parity.rb` | 238 multilingual documents, 1,012 rows by default, 1,046 with numbers, identical across clients |
| `cargo fmt --check && cargo clippy` | Passed |
| `npm run lint --prefix npmjs/pray-core && npm run lint --prefix npmjs/pray-cli` | Passed with 35 and 1 informational messages |
| `cd rubygems/pray-cli && bundle exec rubocop --cache false --format simple lib/pray/analysis/*.rb lib/pray/cli/commands/analyze.rb spec/pray/analysis_spec.rb` | Eight files clean |
| `make loc-check` and `git diff --check` | 175 length warnings, zero failures, no whitespace errors |

### Frequency pressure measurements

Darwin arm64. `ruby usr/scripts/analysis-pressure.rb --self-test` passed. The previous runner ignored `--frequency`. The updated runner verifies all three frequency totals, locations and cross-client parsed rows. The macOS resource probe required permission to read the clock rate. One warmup and three fresh-process observations per cell, alternating order. Wall and CPU medians are milliseconds. Peak RSS is the median of process lifetime peaks in bytes. Zero CPU indicates timer granularity.

```sh
PRAY_PRESSURE_LOADS=1,10,100,400 PRAY_PRESSURE_SAMPLES=3 ruby usr/scripts/analysis-pressure.rb --frequency
```

| Documents | JSON bytes | Rust wall / CPU / RSS | Ruby wall / CPU / RSS | Node wall / CPU / RSS |
| --- | ---: | --- | --- | --- |
| 1 | 33,787 | 7.65 / 0 / 8060928 | 180.21 / 160 / 42172416 | 141.07 / 130 / 72531968 |
| 10 | 235,651 | 9.32 / 0 / 8781824 | 193.82 / 170 / 42745856 | 147.23 / 140 / 76447744 |
| 100 | 2,305,591 | 29.44 / 20 / 13287424 | 271.18 / 260 / 61882368 | 191.16 / 220 / 105988096 |
| 400 | 9,367,211 | 92.14 / 80 / 27574272 | 548.29 / 530 / 105922560 | 286.18 / 390 / 154976256 |

The [compatibility gate](../issues/20261220193228_compatibility-stage-profile.md) remains red with 13 failures on its last confirmation. This separate frequency workload does not rerun or replace it. `git diff --exit-code HEAD -- scripts/pressure-ceilings.json` passed.

## Next

The [loaded context review](20261220211656_loaded-forms-and-resolution-cost.md#which-original-forms-were-loaded-together) traces normalized groups back to their original forms. Review the surrounding lines for numbers, flags and operators before editing. Keep exports local and consider JSONL for large inventories.

## Source

- [Configuration and examples](../text-analysis.md#export-frequency-tables)
- [Cross-client checks](../../usr/scripts/frequency-matrix.rb), [multilingual parity](../../usr/scripts/prayer-corpus/parity.rb) and [pressure driver](../../usr/scripts/analysis-pressure.rb)
