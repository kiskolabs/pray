# Analyze installed instructions and prayer exports

Use `pray analyze --format text` to check how much text a workspace supplies. Use `pray analyze --json` to locate repetition or compare variants. Rust, Ruby and TypeScript implement the same [experimental contract](../rfcs/0128-text-analysis.md).

**Keep the output local.** Default JSON includes words, sentence starters, phrases and filenames. Text from a bind can appear in those rankings. For counts and locations without ranked text, put `{"redact":true}` in `analysis.json` and run `pray analyze --config analysis.json`. Paths, names, environment and locations remain visible. Inspect them before sharing. Text output gives one count summary per report.

### Confidentiality and permission changes

For a successful report with no words, names, filenames, settings or locations, run `pray analyze --format counts`. It returns only byte, word, segment, document and skipped-file counts per case in declaration order. It cannot be combined with a frequency export. Counts can still distinguish inputs. Error messages may identify paths. Keep stderr and the full reports private, and avoid sending the original text to any model or service without permission.

Before shortening a rule, compare who can read, write, publish or retain which data, when and under what exceptions. Check the original signs, flags, numbers, case and scope even if normalized text matches. A rule absent from search results still applies. Never use retrieval to grant access, remove a prohibition or decide what may leave the workspace. Keep mandatory instructions outside the search pool and check permissions at the operation itself.

## Check the applied workspace

Run from the installed project, or put `--path PROJECT` before `analyze`.

```sh
pray analyze --format text
pray analyze --json | jq '.reports[0].total'
pray analyze --json | jq '.reports[0] | .documents as $docs |
  .total.duplicates[] | [.count, $docs[.first[0]].path, .first[1],
                        $docs[.last[0]].path, .last[1]]'
```

The lock chooses compose destinations and provisioned files. Each path counts once. The command reads the current files, including edits and local text outside managed blocks. Standalone compose markers contribute bytes only. The report excludes unrelated project files, original package copies and files a tool might load dynamically. A skipped path contains invalid UTF-8. A missing file fails the run.

Use `pray verify --strict` when you need an integrity check. The report describes the environment already installed. To compare environments, install each one in a separate checkout and analyze each checkout. Passing `--env` to the analysis alone does not re-render anything.

## Measure fragment boundaries and reader budgets

See [the fragment marker guide](fragment-markers.md) for editing rules,
whole-file exports and experiments with metadata inside reader copies.

The Rust CLI can measure physical placement separately from lexical analysis.
The usual `tokens` field counts words. It cannot predict a model's token budget.

```sh
pray analyze --markers
pray analyze --layout --budget 32768b | jq '
  .documents[] | .path as $file | .fragments[] |
  select(.fit != "complete") | [$file, .package, .export, .fit, .reader_fit]'
```

The budget applies to each file separately. If a reader combines multiple
files, subtract the bytes it has already consumed and allow for separators.
A fragment fits when its complete body fits, even if its closing comment
does not. Local text before the body counts toward the cutoff.

`reader_bytes` predicts the bytes left after removing the marker lines and
the first ignore directive in the preamble. The projection preserves local
text, headings and blank lines. Removing comments can change Markdown
interpretation. No files are rewritten. Keep the report private because
it includes paths, package and export names, identifiers and checksums.

### Compare project text

Run `pray analyze --layout` to locate each installed block. The one-based
`current_lines` and `locked_lines` ranges include both marker lines.
`moved` means either line number changed. `edited` compares the normalized
body checksum with the locked ideal. A longer edit can set both flags.

| Suggested action | What to do |
| --- | --- |
| `keep` | Body and positions match the lock. Keep the block. |
| `review_position` | Check the surrounding project text. The body still matches. |
| `reconcile_body` | Save your edits outside the project. Compare them with the source in `edit_at` before restoring the block. |

For a local input, edit the path in `edit_at`. For a package, change the
named export in its source project or change the selection or bindings
in `Prayfile`. Analysis uses the installed lock and reads no fresh sources.
Run `pray verify --strict` and review `pray plan` before writing.

Without a base, `history` is `unavailable` and `project_regions` is null.
To compare, choose a trusted earlier directory with a matching
`Prayfile.lock` and each marked file at its project-relative path.
For example, if the only composition is `AGENTS.md`, the directory
needs `Prayfile.lock` and `AGENTS.md`.

```sh
pray analyze --layout --base ../accepted
```

For each compared file, `history` is `compared`. Each changed region
names the marker IDs it comes `after` and `before`. A null neighbor
marks the start or end of the file. The `base` and `current` byte ranges
start at zero and exclude the end offset. An empty list means all
surrounding bytes match, including blank lines, headers and line endings.
A change inside a block alone leaves this list empty.

The comparison requires the same complete pairs in the same order.
A missing pair stops the report. Keep a separate backup for recovery.
Pray cannot establish that the chosen copy was accepted or authorize
a write from this comparison. It saves no history.

### Compare token encodings locally

From a checkout, use the optional research probe with Python and `tiktoken`
(tested with 0.14.0). Cache the public `o200k_base` and `cl100k_base`
vocabularies before working offline. The tokenizer may download missing
vocabularies. File contents stay local.

```sh
umask 077
pray analyze --layout > layout.json
python3 usr/scripts/prayer-corpus/marker_study.py layout.json AGENTS.md --budget-tokens 8192
python3 usr/scripts/prayer-corpus/marker_study.py layout.json AGENTS.md --samples 3
```

The first probe compares the installed file and the reader projection,
using the bytes decoded from the first 8,192 tokens in each encoding.
Match fragment IDs to the layout report. The second probe re-encodes each
whole document and checks byte-for-byte reconstruction in memory. JSON
lines include the parent variant, bytes, token counts, elapsed and CPU
microseconds, and process lifetime peak RSS in bytes. No file is exported.

The probe rejects a changed snapshot or drifted fragment. Only `installed`
represents the supported on-disk contract. Decimal trials require generated
eight-digit hexadecimal IDs. Ordinal IDs depend on position. Shortened
comments cannot be used to verify an installed workspace. A reader copy
needs its own provenance map for restoration.

## Compare publisher cases

A standalone prayspec needs no Prayfile, lock or installation. Both modes use the ordinary workspace recovery check. If `.pray/write-state` exists, the check needs permission to acquire and release a temporary owner file. Run these examples from this checkout.

```sh
pray analyze --prayspec fixtures/render/inputs/packages/base/base.prayspec
pray analyze --prayspec fixtures/render/inputs/packages/base/base.prayspec \
  --config testdata/shared/analysis/cases.json --format text
```

The first command measures the literal source, including placeholder words. The second runs [two cases](../testdata/shared/analysis/cases.json) against the [input contract](../fixtures/render/inputs/packages/base/base.prayspec). The minimal case uses the default level and measures 6 words. The release case changes the title, level and lists and measures 10. Change one value at a time to isolate its contribution.

Each case needs a unique `name` using a pray symbol key of up to 64 bytes. Optional `binds` supply project values, with publisher defaults for omitted keys. Optional `exports` selects named exports. Each export and file pair counts once, including a file shared by two exports. Publisher folder filters apply. The schema and declared source files are checked even when an export is omitted. A failed case stops the run before any report is printed. Cases exercise substitution. Use installed mode to measure consumer-specific overrides, grouping, layout and composition.

## Export frequency tables

Use `pray analyze --frequency` to see every distinct word, sentence and two-word phrase, including those seen once. Each list starts with the most frequent entry. CSV and JSONL select the same export automatically. Keep files local. Original forms can include whole instructions, punctuation, numbers and values supplied by a case. Even the normalized column reveals content. A frequency export rejects `redact: true`.

```sh
pray analyze --frequency > frequencies.json
pray analyze --format csv > frequencies.csv
pray analyze --format jsonl > frequencies.jsonl
jq -r 'select(.unit == "words") | [.normalized, .count] | @tsv' frequencies.jsonl
jq -c 'select(.unit == "sentences" and .document_count > 1)' frequencies.jsonl
```

For the 50 most frequent repeated phrases of **each** size, save this as `frequency.json` in the project.

```json
{
  "frequency": {
    "units": ["phrases"],
    "ngrams": [2, 3, 4, 5],
    "limit": 50,
    "min_count": 2,
    "max_count": null,
    "originals": true,
    "locations": true
  }
}
```

```sh
pray analyze --config frequency.json --format csv > repeated.csv
pray analyze --prayspec fixtures/render/inputs/packages/base/base.prayspec \
  --config testdata/shared/analysis/cases.json --format jsonl
```

The `frequency` object selects export mode by itself. Use `"units": ["words", "sentences", "phrases"]` for all three lists. Omit `limit` or set it to `null` to return every matching entry within the input budgets. Bounds are inclusive. Use `min_count: 1` and `max_count: 1` to see only singletons. The [complete example](../testdata/shared/analysis/frequency.json) exports all four phrase lengths. Summary settings `top` and `modules` do not select export rows.

### Rank repeated sentences

The default `frequency.order` is `frequency`. Set `order` to `excess_words` to rank sentence groups by `word_count × (count − 1)`. Use `min_words` to filter sentences before ranking and limiting. These settings leave word and phrase rankings intact. To focus on longer repetitions while preserving the original frequency view for short rules, run a separate export with this configuration.

```json
{"frequency":{"units":["sentences"],"min_count":2,"min_words":8,"order":"excess_words","limit":20}}
```

Every row reports `word_count`, `excess_words` and `literal_equal`. Literal equality compares all captured source spans even when `originals` is false. A single occurrence is trivially equal. A high score estimates repeated words in the selected documents. Measure loaded context separately before attributing any token cost to a match.

### Read a row

Each row identifies a report and a normalized expression. `count` is the number of occurrences. `relative` divides by `total`, the occurrences of that unit and width in that report **before filtering**. Two matches in five windows give 0.4 even if only one row is exported. Phrase windows may overlap. No window crosses a sentence. `ngram` is 0 for sentences, 1 for words and 2–5 for phrases.

- `document_count` counts distinct paths. `documents` gives counts by path and export. Two exports may refer to the same file.
- `originals` lists each original spelling and count in order of first appearance. A phrase spans its first through last included word. It preserves the text between them, including numbers omitted from the normalized key. A sentence includes its first terminating punctuation mark when present.
- Each `locations` tuple holds a zero-based index into that row's documents, a one-based line and column, then a zero-based index into that row's originals. Columns count Unicode scalar values. For named cases positions refer to the expanded text. Set `originals` or `locations` to false for smaller files.

JSON returns an array. JSONL returns one object per line. CSV stores the three list fields as JSON within quoted cells. CSV prefixes a case name beginning with a minus sign with an apostrophe to protect spreadsheet readers. For large inventories prefer JSONL. A frequent word can have more locations than a spreadsheet cell can display.

To see each original occurrence of a rule, run this against the default JSONL export.

```sh
jq -c 'select(.normalized == "do not") | . as $row |
  .locations[] | {path: $row.documents[.[0]].path, line: .[1],
    column: .[2], original: $row.originals[.[3]][0]}' frequencies.jsonl
```

## Configure the summary

Supply a project-relative UTF-8 JSON object with `--config FILE`. Each key is optional. Unknown keys fail. The defaults are shown below.

```json
{
  "modules": ["words", "sentences", "diversity", "phrases", "duplicates", "keywords"],
  "top": 20,
  "window": 100,
  "ngram": 2,
  "long_sentence": 30,
  "numbers": false,
  "case_sensitive": false,
  "stop_words": [],
  "redact": false
}
```

Choose any nonempty subset of modules without duplicates. Every document and total includes UTF-8 `bytes`, `tokens` and `sentence_count`. A token here means a word under the rules below. Model tokenizers and context limits use different units.

| Module | What to look for |
| --- | --- |
| `words` | Unique word count and frequent terms. Compare counts per 1,000 words by multiplying a count by 1,000 and dividing by the token count for that same scope. |
| `sentences` | Mean, maximum and nearest-rank 95th percentile in words. `long` counts sentences at or above `long_sentence` (1–10,000). Frequent starters can expose repeated instruction patterns. |
| `diversity` | `ttr` divides unique words by tokens. `hapax` counts words occurring once. Normalized Shannon entropy measures evenness. `mattr` averages type-token ratios over consecutive windows of `window` words (1–10,000). Short documents contribute one window each. |
| `phrases` | Repeated contiguous sequences of `ngram` words (2–5) within sentences. Try 3 for repeated clauses. |
| `duplicates` | Equal word sequences across or within documents, including their first and last locations. Each pair holds a zero-based document index and a one-based line number. Multiple matches can share a line. |
| `keywords` | Terms concentrated in a document relative to the other documents in its case. A term present everywhere scores zero and is omitted. A single-document report has no distinctive terms. |

Rankings return up to `top` items each (1–100). Ties use UTF-8 byte order. The `stop_words` list matches exact normalized terms in word and keyword rankings only. Use lowercase entries with the default settings. It leaves totals and phrase boundaries intact. Redaction empties term lists and omits the stop list from reported settings. Summary reports omit the original binds and sentence bodies. Frequency exports can include complete sentences.

Text splits at line breaks and `. ! ? 。 ！ ？`. Words contain Unicode alphabetic characters and numbers, with attached U+0300–U+036F marks. Lowercasing is per character unless `case_sensitive` is enabled. Enable `numbers` for numeric-only terms. Markdown, code, identifiers, URLs and headings participate. Decimal points and abbreviations can split a sentence. No stemming, language detection or Unicode normalization is applied. Runtime Unicode versions can differ. Word counts in languages without spaces require special care.

A report covers up to 512 documents including skipped leaves across all cases, 250,000 tokens and 8 MiB of analyzed bytes. Source files share a separate 8 MiB budget. Each control file and the prayspec have an 8 MiB ceiling. A prayspec can declare up to 512 files and 512 exports. A configuration fits in 65,536 bytes and accepts 1–32 cases when supplied. Split large comparisons by export or case. Document-relative keyword scores depend on the comparison set.

## Review a repeated instruction

Start with the task that went wrong. A missed condition, an unnecessary test run and a repetitive release note call for different edits. The [workspace study](reviews/20261220190611_text-analysis-for-generative-software.md) shows why the most frequent match can be a poor starting point.

For instructions containing numbers and identifiers, use this configuration in `review.json`.

```json
{
  "modules": ["words", "sentences", "phrases", "duplicates", "keywords"],
  "numbers": true,
  "case_sensitive": true,
  "ngram": 4,
  "top": 100,
  "long_sentence": 30
}
```

This command prints only counts and locations. Keep the underlying JSON local.

```sh
pray analyze --config review.json | jq -r '
  .reports[] | .documents as $docs | .total.duplicates[] |
  [.count, $docs[.first[0]].path, .first[1],
           $docs[.last[0]].path, .last[1]] | @tsv'
```

1. **Check the original lines.** A group means the same sequence of words. `--locked` and `locked` can match, as can `<` and `>`. The summary shows only the first and last occurrence. The frequency export includes every location by default. Inspect the surrounding paragraph and look for the other occurrences before editing.
2. **Check who loads each copy.** Identical rules in two mutually exclusive skills may reach a model only once. If a parent and a child always load together, test keeping one copy. If the child can run independently, preserve the rule there or ensure the shared source reaches both paths. Sharing a source reduces maintenance work even when the rendered text stays the same size.
3. **Find the editable source.** For a compose destination in this checkout, `ruby usr/reports/locked-span.rb . AGENTS.md current:12` maps a current line to its owner. Substitute the actual line number. Change the source prayer or Prayfile and inspect `pray plan`. Apply in a test checkout and analyze the result.
4. **Inspect disagreements.** Look for changes in actor, allowed action, exception, numeric bound or output path. Two rules can conflict without ever appearing in `duplicates`. Run a case on each side of the condition and at the boundary.

### Improve the prose

For developer instructions, [use terms consistently](https://developers.google.com/tech-writing/one/words) and [give each sentence one main idea](https://developers.google.com/tech-writing/one/short-sentences). Keep flags, schema keys and product names stable. Review a high `sentences.long` count for stacked conditions. A sentence may be long because it contains an example or a command. Read it before splitting.

Suppose two prayers share the text “Record the findings in the review note.” One forbids changing CI pipelines and the other forbids editing skills. A safe refactoring keeps the shared reporting step and both scope-specific restrictions. Test each skill by itself. A compact generic instruction such as “Do the review carefully” loses both restrictions.

For generated prose, compare outputs of the same genre and language under the same brief. Mark required headings, quotations and terms before judging repeated openings or phrases. Check whether each paragraph adds a new fact or action. For example, replace “The release improves reliability. This makes releases more reliable.” with a concrete behavior such as “The installer now stops if the destination changes during an update” only when the change is verified. Review factual support and clarity separately from lexical variety. [Research on generation diversity](https://aclanthology.org/2021.eacl-main.25/) found that automatic measures can miss differences in meaning.

Pray measures installed files and declared exports. To inspect generated samples, place them in a temporary local folder export and declare the files in its prayspec. Run the literal source analysis. Keep a separate report per generation condition so duplicate totals remain interpretable.

## Test a context edit

Use the following paired comparison to decide whether to keep a shorter instruction.

1. **Choose representative tasks and failure cases.** Include a normal case, an exception, a conflicting instruction and a task where the rule should have no effect. Record expected outputs and prohibited effects. For a required `--locked` flag, check the actual command arguments. A green test run alone cannot prove the flag was passed.
2. **Change one factor.** Compare the original with one consolidation, rewrite, reordering or change in loading scope. Keep model version, tool permissions, task, starting revision and generation settings fixed. Use independent clean sessions. Alternate order and repeat each pair. The [FollowBench](https://aclanthology.org/2024.acl-long.257/) design illustrates testing constraints incrementally.
3. **Check what reached the model.** Distinguish files on disk from the ordered messages, tool definitions, selected skills and tool results used on each turn. Record counts and source identifiers locally where permitted. Use the model's tokenizer or provider usage for cost. Sum input, cached input as a subset, output and tool calls across the task. Separate cold and warm runs. [OpenAI prompt caching](https://developers.openai.com/api/docs/guides/prompt-caching/) depends on matching rendered prefixes, so moving a changing value earlier can reduce reuse.
4. **Measure outcomes.** For software, record passing acceptance tests, regressions, forbidden writes, retries, elapsed time and total cost per successful task, including the cost of failed attempts. For prose, use blinded comparisons of factual accuracy, clarity, required details and redundant passages. Track paired wins, losses and ties. Show the number of tasks and variability. Investigate every newly failed requirement before adopting the edit.
5. **Keep the smallest change that preserves the required behavior and meets the measured goal.** If the agent starts searching for a removed command, count the extra tool traffic. If a shorter instruction increases failures, restore the useful detail.

[Long-context experiments](https://aclanthology.org/2024.tacl-1.9/) found position effects in retrieval and question answering. [Prompt formatting experiments](https://arxiv.org/abs/2310.11324) found sensitivity in few-shot tasks. [Prompt repetition experiments](https://arxiv.org/abs/2512.14982) found benefits from repeating the whole input with reasoning disabled. These findings justify testing order, formatting and deliberate repetition independently. They do not predict the result of removing a sentence from a specific coding workflow.

## Method selection

The local `amaaov.github.io` article pipeline in `tmp/word_frequency/analyze.rb` extracts published HTML prose, excludes navigation and code, normalizes with NFKC and uses locale-aware segmentation. It groups by language, measures term reach, repeated phrases, lexical concentration and script mix, and compares translation lengths. Its sentence checks use substantive blocks of at least 20 words. The accompanying `WORD_FREQUENCY_QA.md` treats outliers as review prompts.

Pray keeps short directives and code because both affect the applied context. It pools moving windows within file boundaries following the [moving-average type-token ratio method](https://www.tandfonline.com/doi/full/10.1080/09296171003643098). Its [TF-IDF weighting](https://nlp.stanford.edu/IR-book/essir2011/pdf/vspace.pdf#page=80) multiplies the document-relative frequency by `ln((1 + document count) / (1 + document frequency))`. This makes the comparison set explicit. Interpret these measures alongside the actual text. They cannot establish semantic agreement, instruction priority or quality.

The [seven-language pilot](reviews/20261220193718_multilingual-prayer-evaluation.md) evaluated word and sentence boundaries and compared six duplicate retrieval methods. Its examples include changed deadlines, flags, operators and permissions. These experiments run separately from `pray analyze`.

The [export and workspace benchmarks](reviews/20261220194404_prayer-corpus-benchmarks.md) compare the current reports with length-weighted repetitions, passage overlap, instruction cues, model token counts and local retrieval experiments. The examples show how to trace a candidate to its original lines and check whether both copies actually enter the same context.

Options for further work include the following.

- For multilingual prose, [Unicode text segmentation](https://www.unicode.org/reports/tr29/) with pinned language tailoring would address some word and abbreviation boundaries. It needs matching data across runtimes and tests for code-heavy text.
- The article pipeline uses cosine similarity, average-linkage clustering with silhouette selection, term co-occurrence and reading recommendations. Its clustering filters out documents under 200 tokens. Many useful prayers are shorter. A comparable corpus and language labels would help interpret such groups.
- [Shingles and Jaccard similarity](https://nlp.stanford.edu/IR-book/html/htmledition/near-duplicates-and-shingling-1.html) could find edited copies. An inverted index or MinHash candidate pass could limit pair comparisons. Exact duplicate locations are easier to inspect today.
- [Entity-based coherence](https://aclanthology.org/J08-1001/) requires linguistic annotations. Its usefulness for imperative lists and mixed-language code needs a labeled evaluation before adding a parser.
