# Multilingual prayer segmentation and duplicate retrieval

## Participants

Andrei Makarov

## Decisions

Keep RFC 0128 behavior unchanged. The strongest segmentation candidate on this pilot was locale-aware ICU with technical spans protected. The explicit language setting produced the same scores as a fixed English locale on this material. No tested similarity method reliably separated equivalent instructions from altered requirements. Keep the methods in maintainer experiments.

## Effects

### Corpus and labels

The [corpus](../../testdata/shared/analysis/multilingual) contains original synthetic prayer instructions in English, Finnish, Spanish, Arabic, Chinese, Japanese and Thai. Labels were authored before running the comparisons. They reflect one editorial interpretation, with no independent speaker review. The examples deliberately stress command flags, file paths, boundaries, numbers and changes in meaning. The sample is small and the parallel cases share templates across languages. No estimates of real-world prevalence, model cost or task improvement follow from these scores.

- [Boundaries](../../testdata/shared/analysis/multilingual/boundaries.json) has six passages per language. Concatenate the strings of a passage verbatim, removing square brackets. Each bracketed unit is one reference word. Each string starts a sentence after leading whitespace. There are 42 passages, 194 word spans and 25 internal sentence starts. Keep decimal numbers, file paths, flags and identifiers intact. Annotate particles separately in Japanese. These are task-specific boundaries.
- [Parallel cases](../../testdata/shared/analysis/multilingual/pairs.json) has four rows per language. Each row gives the source, an equivalent instruction, a changed requirement and a copy with an extra obligation. The next row's source in cyclic order is the unrelated control. This yields 112 within-language pairs, 28 per class.
- [Challenge cases](../../testdata/shared/analysis/multilingual/challenge.json) has six independently worded pairs per language. Each row gives a label followed by both instructions. It contains 14 equivalents, 14 changed requirements, seven extensions and seven unrelated pairs. `conflict` includes differences that require human review, such as a changed identifier, even when both sentences can be true. This is a separate stress set, not a blinded test set.

### Segmentation

Score exact word spans and internal sentence starts using UTF-16 indices within the original text. Exclude the trivial first start. Pool true positives, false positives and missed boundaries across passages. F1 is twice the matches divided by the combined reference and prediction counts. Exact passages match every word and sentence boundary. The study reconstructs RFC 0128 offsets, checking the term histogram and both counts against the built TypeScript analyzer for every passage. The CLI omits word offsets, so their reconstruction is specific to the study.

| Method | Word precision | Word recall | Word F1 | Sentence F1 | Exact passages |
| --- | ---: | ---: | ---: | ---: | ---: |
| Pray defaults | .543 | .490 | .515 | .762 | 7/42 |
| Pray with numbers | .516 | .495 | .505 | .750 | 8/42 |
| Intl.Segmenter with English | .819 | .861 | .839 | 1.000 | 20/42 |
| Intl.Segmenter with labeled language | .819 | .861 | .839 | 1.000 | 20/42 |
| Labeled language with protected spans | .913 | .923 | .918 | 1.000 | 32/42 |

| Word F1 | English | Finnish | Spanish | Arabic | Chinese | Japanese | Thai |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Pray defaults | .742 | .769 | .813 | .821 | .050 | .000 | .082 |
| Labeled language | .881 | .863 | .921 | .909 | .717 | .788 | .784 |
| Protected spans | .966 | .898 | 1.000 | 1.000 | .808 | .862 | .880 |

ICU 76.1 found every labeled sentence start on this small set. The bare English and per-language calls gave identical per-passage error counts. The span experiment isolates CLI flags, dotted names, identifiers and numbers before splitting the remaining prose, masking spans with equal-length letters for sentence detection. It still merged `--locked-valitsinta` in Finnish, split Chinese `软件包` and grouped Japanese `しない` differently from the reference. These cases need editorial review. The pilot measures one ICU version. Changing defaults would also change counts, rankings and duplicate groups in three clients.

### Near-duplicate comparisons

The current analyzer reports repeated normalized sentences. The baseline counts a pair as retrieved when the two documents share any such sentence. This is a retrieval signal. It makes no claim that both instructions mean the same thing.

For the other candidates, use NFC and locale lowercase. Compare sets of consecutive four-word sequences from the protected tokenizer or three Unicode code points after collapsing whitespace. Use intersection divided by union for Jaccard at 0.60 and intersection divided by the smaller set size for containment at 0.90. Empty sets produce no match. The combined method accepts either Jaccard match only if the ordered lists of numbers, flags, comparisons and slash paths also match. Thresholds came from the [workspace study](20261220190611_text-analysis-for-generative-software.md). The character threshold reuses the same Jaccard cutoff for comparison.

Each hit column gives retrieved counts for equivalent / changed / extended / unrelated pairs. Equivalence F1 credits only equivalent pairs. Overlap F1 also credits extensions because a reviewer looking for copied material may want the added text. Both scores penalize changed requirements. Equal byte strings are excluded from both sets and checked as a separate positive control.

| Method | Parallel hits | Equivalence F1 | Overlap F1 | Challenge hits | Equivalence F1 | Overlap F1 |
| --- | --- | ---: | ---: | --- | ---: | ---: |
| Byte equality | 0/0/0/0 | .000 | .000 | 0/0/0/0 | .000 | .000 |
| Shared Pray sentence | 7/18/24/0 | .182 | .591 | 3/3/6/0 | .231 | .545 |
| Four-word Jaccard | 8/10/15/0 | .262 | .517 | 6/1/0/0 | .571 | .429 |
| Four-word containment | 8/8/28/0 | .222 | .720 | 7/1/1/0 | .609 | .533 |
| Character trigrams | 22/25/27/0 | .431 | .754 | 7/10/0/0 | .452 | .368 |
| Combined with literal checks | 22/6/28/0 | .524 | .893 | 6/8/0/0 | .429 | .343 |

The combined comparator originally treated an exclamation mark as a comparison operator. A failing executable control reproduced the mistake. Matching `!=` separately restored five punctuation-only positives on the parallel set. The challenge counts were unchanged. This was an exploratory correction after seeing results.

The six changed parallel instructions that passed the combined check all reversed publication policy. In the challenge set the check accepted `before` versus `after`, a case-sensitive identifier change and Finnish `myös` versus `vain`. Four-word containment retrieved seven of fourteen equivalents and one changed rule. The six missed extensions each had fewer than four words in the source passage. A shared segment should lead to a diff showing the whole rule and its exception. It should never authorize deletion.

### Reproduce

Run from the checkout with Node 22.14.0, ICU 76.1, Ruby 4.0.7 and the Rust release CLI. The evaluator checks locale availability, labels, span scoring and comparator controls. It emits per-case, per-language and pooled JSON. The parity probe writes an isolated temporary folder export and compares complete parsed reports without printing source text.

```sh
npm run build --prefix npmjs/pray-cli
cargo build --release -p pray-cli
report=$(mktemp)
node usr/scripts/prayer-corpus/evaluate.mjs > "$report"
jq '.segmentation.protected.all, .challenge.all.contained' "$report"
ruby usr/scripts/prayer-corpus/parity.rb
```

The 238 documents totaled 10,421 bytes. All three default reports matched at 1,063 tokens and 312 sentence segments. With `numbers: true` all three matched at 1,094 tokens and 313 segments. Numeric-only segments explain why the sentence count can also change. The experimental ICU candidates run only in the evaluator. Repeated evaluation on this host returned byte-identical JSON.

`ruby usr/scripts/lock-matrix.rb analysis analysis-edge` passed all six client and scenario combinations. `npmjs/node_modules/.bin/biome lint usr/scripts/prayer-corpus` passed. The tables separate the short operational summary from reproducible JSON and per-language evidence. A narrow Markdown viewer may need horizontal scrolling for the language table. These are static reports with no interactive states.

## Next

Collect naturally authored examples and independent language reviews, especially for particles, abbreviations, code mixed with prose, short commands and changed permissions. Freeze a separate evaluation set before tuning any thresholds. Compare runtime and data-version portability before considering a selectable segmentation mode. Keep retrieval and any action on its results separate.

## Source

- [Segmentation](../../usr/scripts/prayer-corpus/segmentation.mjs), [similarity](../../usr/scripts/prayer-corpus/similarity.mjs), [scoring](../../usr/scripts/prayer-corpus/evaluate.mjs) and [three-client check](../../usr/scripts/prayer-corpus/parity.rb)
- [Current report contract](../../rfcs/0128-text-analysis.md) and [analysis guide](../text-analysis.md)
