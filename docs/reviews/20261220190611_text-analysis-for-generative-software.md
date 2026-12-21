# Which text measurements help developers improve generative software?

## Participants

- Andrei Makarov

## Decisions

Use text measurements to choose passages for review. Decide which edits to keep by checking the rendered instructions and running representative tasks. Prioritize rules that change an action, a condition or an exception. Keep an independent measure of what the model received.

The highest-value improvement for Pray is to show longer repeated instructions with their original locations. Frequency alone buried every multi-clause example in the workspace sample. The ranking experiments below are research. The current command still ranks duplicate groups by count.

## Effects

### Evidence from coding agents

The studies ask different questions. Their estimates cannot be combined into a universal context budget.

| Evidence | What it supports | What remains uncertain |
| --- | --- | --- |
| [Evaluating AGENTS.md](https://arxiv.org/html/2602.11988v1) compared generated, developer-written and absent instructions. The authors report a small average gain for developer files, a small loss for generated files and over 20% higher inference cost with context files. | Audit instructions that induce additional exploration, tests or tool calls. Keep unique repository requirements. | A short instruction can induce expensive work. The study does not identify a safe word count. |
| [On the Impact of AGENTS.md Files](https://arxiv.org/html/2601.20404v1) studied 124 pull requests across ten repositories. The authors report 28.64% lower median runtime and 16.58% fewer output tokens with the files. Correctness received a manual sanity check. | Measure whether a specific build command saves the agent repeated discovery. Track output tokens as well as input. | A faster run can still produce a faulty patch. |
| [Two-agent ablation](https://arxiv.org/abs/2607.27250) examined 288 runs on 17 tasks from three repositories. It found no detectable correctness change across the tested context strategies. | Classify failures before adding instructions. A missing implementation skill may require a better example, tool or model. | Small effects and generalization to other tasks remain open. |
| [Do Agent Rules Shape or Distort?](https://arxiv.org/abs/2604.11088) found that rules could behave differently alone and together in a single-agent study. | Test both the individual prayer and the assembled workspace. Preserve prohibitions while comparing variants. | The effect of one rule type on another model is unknown. |

These are preprints. None establishes that deleting a particular repeated sentence improves a coding agent.

### What changes the decision at each scale?

| Scale | Useful evidence | Decision it informs |
| --- | --- | --- |
| Character | Compare original UTF-8 bytes, code points, grapheme clusters, invisible characters, whitespace, operators and delimiters. | Determine whether two apparently equal fragments differ in spelling, executable syntax or formatting. Review an NFC view alongside the original. Preserve literal identifiers and code. |
| Word | Count a term per 1,000 words and count the documents containing it. Examine surrounding lines, frequent phrases and document-specific TF-IDF terms. | A high count in one file suggests local repetition. High reach suggests shared vocabulary. Check whether two names denote the same concept before standardizing them. |
| Sentence | Inspect repeated token sequences, length outliers and repeated openings. Compare actor, action, object, trigger, exception, negation, units and precedence. | Split independent actions. Keep a condition with each action it governs. Turn the exception into a test. |
| Passage | Compare literal lines, then consecutive word sequences in paragraphs. Inspect the changed portion of similar rules. | Find copied instructions with changed defaults, exceptions or permissions. Preserve a variant when the change is intentional. |
| Whole text | Compare each rendered case, the installed inventory and the ordered context actually loaded for a task. | Decide what must always load, what can load on demand, and what belongs in reference material. Recheck tasks that start without the parent instructions. |
| Generated output | Measure repeated paragraphs within a completion and recurring phrases across comparable runs. Check required facts, identifiers, acceptance tests and human preferences independently. | Distinguish a generation loop from mandatory repeated terminology. Trace a stock sentence back to an example or template before editing the generator. |

[Unicode segmentation](https://www.unicode.org/reports/tr29/) distinguishes visible characters from code points. [Unicode normalization](https://www.unicode.org/reports/tr15/) defines canonical equivalence. A model's [token encoding](https://developers.openai.com/cookbook/examples/how_to_count_tokens_with_tiktoken) can split the same characters differently. Pray reports bytes and lexical words. Character diagnostics in this review used a separate local probe.

### Local comparison

The worktree at `1677202` included the experimental analysis changes. The Rust release CLI measured 105 installed files, 451,017 bytes, 64,330 words and 7,553 sentence segments. `AGENTS.md` alone contributed 6,206 words. The 22 `SKILL.md` files contributed 12,409. Other files contributed 45,715. A run loading only the entry file would see a very different distribution. No agent request traces were collected.

I used a local Ruby 4.0.7 probe to group the installed text again before the CLI's top limit. It matched the CLI's word count, segment count and all 20 returned groups by count and first and last location. The measured 95th percentile was 21 words. There were 130 segments at or above the default length of 30. A line break or period can split a Markdown list or a command, so inspect the original lines.

- **Literal files.** Three 83-byte note templates were identical. Their separate paths let users select the right note type. Deleting two would remove useful entry points.
- **Literal lines.** There were 26 distinct repeated lines containing at least eight whitespace-separated fields. Of those, 23 appeared in more than one file. One repeated 124-byte line set a scope boundary across eight independently usable instructions. Check whether each can run alone before moving the boundary into a shared parent.
- **Normalized segments.** There were 366 distinct repeated sequences. Of the 62 containing at least eight words, 57 occurred across files and four had more than one original spelling or punctuation pattern. These are review candidates.
- **Character checks.** Byte, code point and grapheme counts coincided in this snapshot. No NFC changes were found. A separate multilingual control exposed differences that this inventory could not show.

### Ranking experiment

Define repeated words in a group as `(occurrences - 1) × words per segment`. This counts occurrences beyond the first in the inventory. It says nothing about whether those occurrences share a request or can be safely removed. The eight-word cutoff is an exploratory lens for longer passages. It can hide short rules such as `Never publish.`

| Ranking applied before selecting 20 groups | Groups of at least eight words in the first 20 | Repeated words in those longer groups |
| --- | ---: | ---: |
| Occurrence count, the CLI default | 0 | 0 |
| Repeated words | 11 | 580 |
| At least eight words, then repeated words | 20 | 744 |

The default returned 17 single-word and three two-word groups. The largest group by repeated words had 18 words in eight documents. Across all 62 longer groups there were 1,180 repeated words. The filtered first 20 covered 744 of them, about 63%. This measures visibility under a review budget of 20 rows. It gives no estimate of savings, precision or task success. A developer cannot recover this ranking by sorting the existing top 20 JSON rows.

### Edited copies and embedded passages

Following [Stanford's near-duplicate method](https://nlp.stanford.edu/IR-book/html/htmledition/near-duplicates-and-shingling-1.html), take sets A and B of consecutive four-word sequences. Jaccard similarity is `|A ∩ B| / |A ∪ B|`. For containment use `|A ∩ B| / min(|A|, |B|)`. Ignore empty sets. A shared sequence can retrieve candidates cheaply through an inverted index. Repeated boilerplate can still generate many pairs.

Of 2,017 distinct lines with at least 12 words, 1,683 of 2,033,136 possible pairs shared a four-word sequence. Eight pairs reached Jaccard 0.60. Another 12 pairs reached containment 0.90 while falling below that Jaccard threshold. Both thresholds were chosen for inspection on this sample.

- The CI and session review instructions shared 59 of 63 distinct sequences in one passage. The ending changed the protected object from pipelines to skills or rules. Preserve that distinction when extracting common guidance.
- A 27-sequence passage was fully represented in an 85-sequence passage. Jaccard was only 0.318. Containment catches this case. Set containment alone cannot prove that the smaller passage occurs contiguously or in the same order.

### What the current comparison loses

I ran each pair as the two lines of a standalone file export in Rust, Ruby and TypeScript. All three returned the same duplicate decisions with default settings and with `{"numbers":true,"case_sensitive":true}`. Each row is an independent run.

| Pair or single change | Default match | With both options | Review decision |
| --- | --- | --- | --- |
| `Retry after 5 seconds.` versus `Retry after 60 seconds.` | Yes | No | Keep the unit and verify the deadline. |
| `Match ID.` versus `Match id.` | Yes | No | Check identifier case. |
| `Keep files if count < limit.` versus `Keep files if count > limit.` | Yes | Yes | Opposite behavior. Compare operators and test below, at and above the limit. |
| `Run cargo test --locked.` versus `Run cargo test locked.` | Yes | Yes | Preserve the flag. The second command selects tests by name. |
| `Do not publish.` versus `Do publish.` | No | No | A conflict can escape duplicate detection. |
| `Café.` with U+00E9 versus `Cafe` followed by U+0301 and a period | No | No | Five graphemes in both. The strings use six and seven UTF-8 bytes respectively. |
| Two copies of `Run tests before merging.` | Yes | Yes | Verify scope and joint loading before consolidation. |

### Replication

1. Run `target/release/pray analyze --json` locally. Read only the reported documents in order from a trusted, unchanged checkout. Do not send the report to an external service. For this snapshot, omit standalone marker lines from `AGENTS.md` when counting words. Include them in raw bytes.
2. Group identical files by bytes and lines by content without line endings. Count literal line fields by whitespace. For the normalized experiment follow [RFC 0128](../../rfcs/0128-text-analysis.md), retaining every original segment and document index. Sort ties by UTF-8 bytes. Confirm the top 20 against the CLI before trying other rankings.
3. For the passage experiment, first collapse identical nonempty lines. Lowercase each line and extract runs matching `[\p{Alphabetic}\p{N}]+`. Keep numbers. Build sets of four-word sequences per qualifying line. Count shared set members once per pair. Compare the original lines of high-scoring pairs.
4. For the seven controls use a temporary copy of `testdata/shared/analysis`. Replace `docs/prose` with each pair on separate lines, empty `docs/terms` and run `pray --path COPY analyze --prayspec sample.prayspec` with and without the two-option configuration. Inspect `reports[0].total.duplicates`. Leave the tracked fixture intact.

## Next

1. First expose segment word count, literal equality, complete occurrence locations and optional length filtering before ranking. Keep the existing frequency view for short rules. Evaluate the new ordering against human-labeled examples.
2. Then test passage containment and a literal diff that preserves case, operators, numbers and flags. Measure useful findings in the first 20 results and missed known variants. Keep contradictory examples in the regression corpus.
3. Evaluate the edited context with the [paired task procedure](../text-analysis.md#test-a-context-edit). The local experiment measured text and retrieval only. It involved no paid model calls, content uploads or changes to installed instructions.

## Source

- [Current analysis guide](../text-analysis.md) and [implementation measurements](../issues/20261220183641_text-analysis.md)
- [Pray input contract](../../rfcs/0127-prayer-input-contract.md) and [analysis contract](../../rfcs/0128-text-analysis.md)
