# RFC 0128: Text analysis

- Type: Standards Track
- Status: Experimental
- Created: 2026-12-20
- Author: Andrei Makarov
- Relates: RFC 0033, RFC 0106, RFC 0127

## Summary

Measure installed context or compare exports of a local prayer under named input cases. Provide a deterministic local JSON report and a compact terminal summary.

## Motivation

A repeated instruction can come from several sources, from a local edit or from a particular expansion of a typed value. Users need to see the combined text distribution and locate repetitions. Publishers need to exercise input variants before releasing a package.

## Guide-level explanation

```sh
pray analyze --json
pray analyze --frequency --format jsonl
pray analyze --format text
pray analyze --format counts
pray analyze --prayspec prayers/review/review.prayspec --config cases.json
```

A configuration can select modules and input cases.

```json
{
  "modules": ["words", "sentences", "diversity", "duplicates"],
  "window": 50,
  "cases": [
    {"name": "default", "binds": {}},
    {"name": "short", "binds": {"level": "low"}, "exports": ["note"]}
  ]
}
```

## Reference-level explanation

The workspace source is the current bytes of each unique locked compose output and provisioned leaf. Include local text outside markers and edits since install. Check destination membership against the current Prayfile. Ignore unrelated files. Do not fetch, resolve or rewrite project inputs, installed files or lockfiles. The normal recovery check may acquire and release a temporary owner file. The installed environment is the one in the lock. Run install to change it. Analysis does not verify freshness.

### Physical layout (experimental Rust CLI extension)

`--layout` and its alias `--markers` select workspace JSON schema `pray.layout/1`. A positive decimal `--budget Nb` also selects this mode. Reject other units, configuration files, publisher inputs, frequency mode and non-JSON formats. Apply the limit independently to each file. A budget overrun is a measurement and does not change the exit status.

Use the same workspace selection and input bounds as the summary. Skip non-UTF-8 files only if they have no locked pairs. Reject any locked span whose target could not be inspected. Limit composed inputs to 250,000 lines each. Report each path, exact SHA-256 file hash, installed bytes, marker line bytes, directive bytes, projected reader bytes and whether each view fits. Provisioned leaves have no marker overhead. Use zero-based half-open byte ranges, including original line endings. Remove only paired marker lines and the first standalone ignore directive before the first pair from the reader projection. Report the directive range or null.

Return fragments in physical order with locked ID, package, export, full installed span, installed and projected body ranges, checksum change (`edited`) and line change (`moved`). Reject malformed pairs and mismatches with locked IDs before emitting JSON. Compare body ranges with the prefix ending at N. End at or before N is `complete`, start at or beyond N is `outside`, otherwise `partial`. Without a budget return null for fit fields.

Report inclusive, one-based `current_lines` and `locked_lines` including the markers. Keep `moved` and `edited` independent. Recommend `action` in descending priority of `reconcile_body` for edits, `review_position` for position drift and `keep` otherwise. Identify `edit_at` by local path or `package::export`. These recommendations concern the installed lock only. Omit body and project text.

`--base DIR` also selects layout. Validate the current pairs first. Require an equivalent `Prayfile.lock` in the given directory, then read the same relative paths for compositions with pairs under a separate workspace input budget. Require intact pairs with the same IDs in the same physical order. Reject invalid comparisons without a partial report. Compare raw bytes before, between and after paired spans, including directives and line endings. Set `history` to `compared` and list only changed `project_regions` with `after` and `before` IDs (null at file edges) and half-open byte ranges `base` and `current`. Without a base or without pairs, report `unavailable` and null regions. Never persist a baseline or use comparison results in write decisions.

### Lexical analysis

A project-relative `--prayspec` selects a standalone source. Scan declared files and enforce RFC 0127, including publisher folder filters, even without a manifest. Each export and relative file pair is one document. Without cases measure literal source including placeholder syntax. Each configured case instead substitutes project binds and defaults in selected exports. Apply normal type and missing-input errors. Exports default to all. Case names are unique RFC 0010 symbol keys of up to 64 bytes. A case accepts `name` and optional `binds` and `exports`. Reject duplicate exports and keys absent from a declared input contract. Project mode rejects cases. Report skipped non-UTF-8 files. Never mix cases.

`--config` takes a project-relative JSON object. Reject unknown keys, invalid types, empty selections and duplicate module names. Defaults are all six modules, top 20 rows per ranking (1..100), window 100 (1..10000), long_sentence 30 (1..10000 inclusive threshold), ngram 2 (2..5), numbers false, case_sensitive false, redact false, stop_words empty. Stop words filter word and keyword rankings only. Redaction returns empty term-bearing rankings and omits the stop list from settings. Configuration never supplies executable code.

Use newline and . ! ? 。 ！ ？ boundaries, discarding empty sentences. Skip standalone pray marker lines in compose files. Count runs of Unicode Alphabetic and Number characters with attached combining marks from U+0300 through U+036F. Lowercase by scalar unless case sensitive. Omit purely numeric words unless enabled. This is a portable approximation. Keep punctuation, Markdown and code in the original byte count. Lines in findings are one based.

JSON is the default. `--json` and `--format json` request it explicitly. `--format text` summarizes counts. JSON schema identifier `pray.analysis/1` identifies scope, effective settings without binds, ordered reports, skipped paths, documents and totals. Count bytes, tokens and sentences even if no optional ranking is selected. Sort documents by export then path, rankings by descending value then UTF-8 bytes. Round ratios to six decimals. A missing denominator gives zero.

- words gives vocabulary size and most frequent words with counts.
- sentences gives mean and maximum words, nearest-rank p95, long count and opening words.
- diversity gives type-token ratio, singleton type count, normalized Shannon entropy and moving-average type-token ratio. Use each complete sliding window or one shorter window per nonempty short document. Weight windows equally. Sum the exact fractions of distinct tokens per window and divide by the number of windows. Report zero for no windows. Round the final mean once to six decimal places, with ties rounded up.
- phrases ranks repeated fixed-size word sequences within sentences.
- duplicates groups repeated normalized sentences and locates their first and last occurrences by document index (zero based) and line. Rank by count then sentence. Omit original sentence text.
- keywords ranks document terms with positive TF-IDF, using relative count times ln((1 + documents) / (1 + documents containing the term)). A single document has no distinctive terms. There is no aggregate keyword ranking.

No phrase, sentence or diversity window crosses a document boundary. Totals pool counts and find repetitions across documents. Empty input yields an empty report. Fail on missing destinations, unreadable input or exceeded budgets without emitting a partial report. Usage errors exit 2, input contract failures retain RFC 0127 classes and a missing workspace lock exits 6.

With `--format counts`, instead of the standard object return a JSON array in report order. Each object has only the five integer fields `bytes`, `tokens`, `sentence_count`, `documents` (number analyzed) and `skipped` (number skipped). Omit all text, names, locations, settings and environment metadata in successful output. This restriction does not cover diagnostic messages. Reject combination with a frequency export.

The root object has `schema`, `settings`, `scope` (`workspace` or `prayspec`) and `reports`. Workspace adds `environment` (nullable) and a single `applied` report. Prayspec adds `package` and returns `source` or one report per case in declaration order. A report contains `name`, `documents`, `skipped` (paths) and `total`. Documents include `path` and, for publisher analysis, `export`. Both documents and totals include `bytes`, `tokens` and `sentence_count`. Omit unselected modules.

- `words` contains `unique` and `top`. `sentences` contains `mean`, `max`, `p95`, `long` and `starters`.
- `diversity` contains `ttr`, `hapax`, `entropy` and `mattr`. Divide entropy by the log of the larger of two or vocabulary size.
- `top`, `starters`, `phrases` and `keywords` are arrays of term and value pairs. Rank keywords by rounded weight. Each `duplicates` entry gives `count` and two index and line pairs, `first` and `last`.

Limit each manifest, lock and prayspec to 8 MiB. Require them under the selected root. Limit the JSON configuration to 65,536 bytes and 32 cases. Limit a spec to 512 files and 512 exports. Allow up to 8 MiB of source files. Across all reports allow 512 documents including skipped leaves, 8 MiB counting expanded text and skipped bytes, and 250,000 tokens. Reject over-budget input with exit 5, including a configuration with more than 32 cases. An empty case list or duplicate case name is a usage error (exit 2).

### Frequency export

Select the tabular export with `--frequency`, a `frequency` configuration object or `--format csv` or `--format jsonl`. Without any selector the summary contract above is unchanged. The export accepts `--json` or `--format json` (default), CSV and JSONL. Reject text and counts formats and redaction in export mode. Validate all source files and cases before emitting any rows or CSV header. Fail on a selected non-UTF-8 document with exit 5. Retain the same path restrictions, case isolation and aggregate budgets.

All `frequency` members are optional. Reject unknown members and invalid values with exit 2.

- `units` is an ordered, nonempty subset of the default list `["words","sentences","phrases"]`. For phrases, `ngrams` is an ordered nonempty list of distinct integers 2 through 5, defaulting to the single summary `ngram` value. No duplicate units.
- `min_count` defaults to 1. `max_count` and `limit` default to null (unbounded). Non-null values are integers 1 through 250,000. Only the latter two accept null. Reject reversed count bounds. Apply inclusive count filters and word stop lists before the limit. The limit applies independently per case, unit and width. Summary `modules` and `top` do not constrain export rows.
- Sentence rankings accept `min_words` (integer 1 through 250,000, default 1) and `order` (`frequency`, the default, or `excess_words`). Apply the length threshold before sorting and limiting. Order by descending count or descending excess words with UTF-8 key order for ties. Leave other units in frequency order.
- `originals` and `locations` default to true. False emits an empty array in the corresponding field.

Use the same word and sentence rules, including `numbers` and `case_sensitive`. Join the selected tokens with one space for the normalized key. Count overlapping windows of each width within each sentence. Include singletons. Order reports as above, then units and widths in configuration order, then the selected ranking with UTF-8 key order for ties.

JSON is an array of rows. JSONL has one object per line. CSV has the following header in this order.

```text
report,unit,ngram,normalized,count,total,relative,document_count,documents,originals,locations,word_count,literal_equal,excess_words
```

Write UTF-8 with LF record endings. Quote CSV text and JSON-encoded list cells, doubling embedded double quotes. Prefix a CSV report name starting with `-` with an apostrophe. An empty selection produces an empty JSON array, zero JSONL records or only the CSV header.

- `report` is the report name, `unit` the configured unit, `ngram` 0 for sentences, 1 for words or the selected width. `normalized` holds the key. `count` is absolute frequency. `total` is the sum of all counts for this report, unit and width before any ranking filters. `relative` is count divided by total, rounded to six decimal places, ties up.
- `word_count` is the normalized key length in words. `excess_words` equals `word_count` times `count - 1`. `literal_equal` is true exactly when all captured spans are identical, including a singleton. Compute equality even if original text is omitted from the output.
- `document_count` counts distinct paths. Row-local `documents` contains matching documents in report order, each with `path`, `export` (null in workspace mode) and `count`.
- `originals` gives distinct `[text,count]` pairs in first occurrence order. Capture words verbatim and phrases from the first word start through the last word end. Capture sentence text through the first terminator, trimming outer ASCII whitespace. Preserve internal punctuation, spacing and excluded numbers.
- `locations` gives every occurrence in document and source order as `[document,line,column,original]`. Indices into the row's documents and originals start at zero. Use null for original if originals are disabled. Line and column start at one. Count LF lines and Unicode scalar columns to the start of the captured span. Locations refer to current installed text, literal source or rendered case text as applicable.

## Security considerations

Restrict paths to local regular files under the selected root, reject symbolic links and traversal. Bound input, expansion and retained terms. Frequency rows can contain original source and substituted values. All structured output can disclose text and paths. Keep reports local and use redaction before sharing. No prompts, package execution, telemetry or network access.

## Drawbacks

A lexical match cannot distinguish emphasis, contradiction or translation. Abbreviations, decimal points, identifiers and languages without spaces require care. There is no universal quality score.

## Rationale and alternatives

Explicit selection avoids counting source and installed copies together. Exact duplicate groups and sparse document frequencies avoid a quadratic document similarity matrix.

## Prior art

The amaaov article analyzer uses moving windows, sentence diagnostics and language-specific document frequencies. Covington and McFall describe moving-average type-token ratio. Unicode UAX 29 describes richer segmentation options.
