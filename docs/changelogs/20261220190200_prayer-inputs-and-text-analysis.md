# Prayer inputs and text analysis

## Participants

- Andrei Makarov (@amkisko)

## Decisions

The [1.31.0 preparation](20261220212326_prepare-1-31-0-release.md)
moved the two experimental contracts from Unreleased into the four
dated changelogs. Use the same input rules for rendering and analysis in
Rust, Ruby and TypeScript. Keep the installed workspace and publisher
cases separate so local edits and template variants can be reviewed
independently.

## Effects

Publishers can declare input types, defaults and the inputs used by each
export. Consumers can inspect the winning scope with `pray plan`.
Validation rejects joined values over 8 MiB before allocating the result.
The limit also applies to defaults and ordinary rendering.

`pray analyze` reads current locked destinations. A standalone prayspec
can instead supply literal exports or named cases. Default JSON can
include words from supplied values. Redaction still exposes filenames,
case names and duplicate locations. The Node.js CLI now lets piped
output drain before exiting.

The [frequency export](../text-analysis.md#export-frequency-tables) includes
singletons, original forms, relative frequencies and per-file counts in
JSON, JSONL or CSV. It validates every case before emitting rows. Full
exports can reveal expanded values and reject redaction.

The counts format omits text and identifiers from successful output.
Frequency rows now report word count, excess words and literal equality.
Filter short sentences before ranking with `frequency.min_words`.

To reproduce the case comparison from a checkout, run

```sh
pray analyze --prayspec fixtures/render/inputs/packages/base/base.prayspec \
  --config testdata/shared/analysis/cases.json --format text
```

The minimal case yielded 6 tokens and the release case yielded 10 in all
three clients. The [analysis measurements](../issues/20261220183641_text-analysis.md)
record the ten optimization trials and the 13 existing compatibility
limits exceeded before and after the change.

## Source

- [Prayer input contract](../../rfcs/0127-prayer-input-contract.md)
- [Input validation, editing and vendor regressions](../issues/20261220172423_prayer-input-contract.md)
- [Text analysis contract](../../rfcs/0128-text-analysis.md)
- [Confidentiality and independent evidence checks](../reviews/20261220204920_confidentiality-and-rule-evaluation.md)
- [Loaded forms, repeated resolution and Rust startup controls](../reviews/20261220211656_loaded-forms-and-resolution-cost.md)
- [Analysis guide](../text-analysis.md)
- [Frequency export measurements and recovery checks](../reviews/20261220203520_frequency-exports.md)
- [Export and workspace benchmark results](../reviews/20261220194404_prayer-corpus-benchmarks.md)
