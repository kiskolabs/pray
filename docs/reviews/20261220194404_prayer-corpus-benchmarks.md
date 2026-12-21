# Prayer exports and installed context under load

## Participants

Andrei Makarov

## Decisions

Keep the six default reports and the three clients unchanged. Measure the potential additions offline. Start review with length-weighted repetitions, their exact locations and a diff of the original lines. Use four-word overlap to find edited or extended rules. Check actual joint loading before treating any repetition as a context cost.

**The [compatibility gate](../issues/20261220193228_compatibility-stage-profile.md) remains red.** Both earlier five-sample runs failed, with 12 failures in common and 13 on confirmation. These measurements do not rerun or replace that gate. No budget changes or proposals.

## Effects

Worktree at `1677202` with local analysis changes. The two populations overlap. On the left are unique exported paths from 48 tracked package prayspecs in [amkisko/prayers at 55effa6](https://github.com/amkisko/prayers/tree/55effa6/packages). On the right are unique installed destinations from this workspace lock, including local content. No skipped files. No catalog archives, repository-wide code scan or assumption that a model receives all files at once. The existing analyzer ran over each pooled population in path order using TypeScript. Pooling changes keyword document frequencies compared to individual package reports.

| Default analysis | Exports | Installed |
| --- | ---: | ---: |
| Documents / bytes | 144 / 473,527 | 105 / 451,017 |
| Word tokens / vocabulary | 67,719 / 4,915 | 64,330 / 4,871 |
| Most frequent word / bigram counts | 2,463 / 255 | 2,316 / 239 |
| Documents with keywords | 144 | 105 |
| Moving type-token ratio / normalized entropy | .739 / .817 | .739 / .818 |
| Segments / at least 30 words | 7,931 / 136 | 7,553 / 130 |
| Mean / SD / p95 / max words | 8.54 / 7.49 / 21 / 90 | 8.52 / 7.48 / 21 / 90 |
| Numbers and case preserved, words / segments | 68,653 / 8,452 | 65,192 / 7,999 |
| English ICU, words / segments | 67,215 / 7,647 | 63,795 / 7,245 |
| ICU with protected technical spans | 66,635 / 7,644 | 63,266 / 7,242 |

Default segmentation excludes compose markers and numeric-only words. ICU reads nonempty content lines and includes word-like numbers. Different totals alone say nothing about accuracy. See the [seven-language labeled evaluation](20261220193718_multilingual-prayer-evaluation.md) for boundary scores and changed-instruction controls.

### P0. Review original occurrences

Both snapshots were ASCII. UTF-8 bytes, Unicode scalar values and graphemes had identical totals. Neither NFC nor NFKC changed a document. There were no format characters, default ignorables or nonbreaking spaces in the scan. Comparison symbols including markup occurred 1,310 / 1,391 times. Just counting operators overstates instruction content. The synthetic controls exercise combining marks, bidirectional and zero-width characters, fullwidth digits and reversed comparisons.

| Normalized repeat groups | Exports | Installed |
| --- | ---: | ---: |
| All groups / occurrences | 389 / 1,714 | 366 / 1,592 |
| Multiple original spellings / changed cues | 116 / 28 | 107 / 27 |
| At least eight words / cross-file | 65 / 61 | 62 / 57 |
| Long groups with different spellings | 5 | 4 |
| Long words beyond first occurrence per group | 1,345 | 1,180 |
| Long groups in frequency top 20 / excess words | 0 / 0 | 0 / 0 |
| Long groups in weighted top 20 / excess words | 11 / 692 | 11 / 580 |
| Filter short groups first, top 20 excess words | 864 | 744 |

Weight is word count times occurrences beyond the first. Ties use UTF-8 order. The probe verifies word counts, segments and the default top 20 against the actual report. It retains every location and compares trimmed source spans before merging spellings for ranking. Segment terminators fall outside those spans.

The largest weighted group is an 18-word scope restriction in eight independently usable guidance files. Removing seven copies could strip a standalone instruction of its scope. The three byte-identical files in each population are templates for different note kinds. Only one long group repeats within `AGENTS.md` itself. Lines 177 and 188 describe host execution in two language sections. Omitting line 188 in memory saved 42 input tokens on each tokenizer. Two other long groups cross from that file to optional audit references. No files were edited to obtain these counts.


### P0. Reproducing the eight plus twelve pairs

Collapse literal nonblank lines before scoring. Exclude standalone compose markers. Keep lines with at least 12 lowercased runs of Unicode alphabetic or numeric characters. This leaves 2,164 / 2,017 rows, including code. Build sets of consecutive n-grams within each row. Count intersections once per pair via inverted postings. [Jaccard](https://nlp.stanford.edu/IR-book/pdf/irbookprint.pdf#page=463) divides by union size. Symmetric containment divides by the smaller set size. Both local thresholds are inclusive.

| Representation | Jaccard ≥ .60 | Containment ≥ .90 | Extra by containment | Union |
| --- | ---: | ---: | ---: | ---: |
| Three words | 11 / 10 | 21 / 20 | 12 / 12 | 23 / 22 |
| Four words | **9 / 8** | 17 / 16 | **12 / 12** | 21 / 20 |
| Five words | 8 / 7 | 16 / 15 | 11 / 11 | 19 / 18 |
| Four protected ICU words | 11 / 10 | 17 / 16 | 11 / 11 | 22 / 21 |
| Three NFC characters, compressed whitespace | 48 / 44 | 43 / 42 | 19 / 19 | 67 / 63 |

In the workspace, four pairs pass both tests. Containment contributes 12 more beyond Jaccard. All 20 also occur in the export population. The extra source pair ends the same rule with different punctuation. Only 1,811 / 1,683 pairs share even one four-word sequence. Character trigrams touch 2,322,474 / 2,016,529 pairs. They recover the whole four-word union but add 46 / 43 pairs to inspect. Candidate volume is not precision.

### P1. Instructions and prose

The English cue scan ran over 5,471 / 5,190 nonempty line occurrences. Counts overlap. Matching lines include 801 / 769 negatives, 1,171 / 1,093 conditional or timing words, 882 / 810 numeric literals, 158 / 158 possible exceptions and 594 / 577 operator or flag sequences. A different sequence of cues flagged 12 pairs in each four-word union. No adjudicated conflict rate is available.

Review of all 20 installed pairs exposed both directions of error. A heading can supply a prohibition omitted from a list item. Adding an explicit negative to that item can trip the comparison without reversing the rule. Conversely, line 61 of the CI review skill and line 68 of the session review skill score .94 Jaccard. Their restrictions apply to pipelines and to skills or rules respectively. That scope change escapes the cue comparison. Inspect neighboring paragraphs, protected identifiers and literal diffs.

There are 53 / 51 runs of at least three consecutive segments in one document with the same opening word. The 30-word threshold plus at least two condition or timing cues flags 30 / 29 segments for a possible split. These can be intentional lists or code. Terminology checks found 7 lowercase and 9 title-case singular mentions of Prayfile in exports versus 0 and 8 installed. Confirm filenames and commands before standardizing case.

### P1. Context size and ordering

Tokenize each original file separately with special-token insertion disabled. The workspace shares 101 file bodies with the exports, counting each matching installed path once. These shared bytes are a reason to compare the two populations separately.

| Tokenizer | Exports | Installed | Shared | Eight sections | AGENTS.md |
| --- | ---: | ---: | ---: | ---: | ---: |
| Qwen2.5 | 99,148 | 94,799 | 84,674 | 2,621 | 9,149 |
| GPT-OSS | 98,655 | 94,186 | 84,230 | 2,612 | 8,985 |

Ignoring identical files within a population saves only 40 / 38 tokens respectively for Qwen / GPT-OSS. Joining all files in path order with two newlines instead leaves export totals unchanged and adds one token to each installed total. Five warm measurements of separate file counts took median 93.0 / 87.8 ms for Qwen and 77.8 / 78.4 ms for GPT-OSS.

Across the twelve raw questions, placing the same eight source sections first gives common token prefixes of 2,621 and 2,612. Putting the question first gives zero common tokens. This measures potential reuse only. No prefix cache was active and no provider discounts were assumed. The order experiment below reverses exactly the chosen five lines within the reference, keeping the question last.


### P2. Paraphrases and topics

A local English sentence encoder (Apple NaturalLanguage revision 1, 512 dimensions) scored all pairs of eligible rows by cosine. At .90 it returned 116 / 112 pairs including 108 / 105 outside the four-word union. The strongest new workspace pair (.983) compares two Ruby validators with different item checks. Another (.982) rephrases when authorization must be confirmed. Code, schemas and prose coexist even after a length cutoff.

On the English subset of the existing labeled pilot, the same cutoff accepted 3/6 equivalents, 3/6 conflicts, 3/5 extensions and 0/1 unrelated pairs. With the same minimum length for both search methods, only eight of twelve task evidence strings remain retrievable. In the top five, BM25 found 7/8 and cosine found 1/8 in both corpora. This comparison excludes shorter rows that the task experiment below retains.

Exploratory spherical k-means on normalized per-document means of distinct eligible lines left 8 / 7 files without vectors. Six clusters, seeded by the first document and then farthest points, had sizes 123, 9, 1, 1, 1, 1 and 80, 2, 5, 1, 2, 8. The largest clusters center on the same audit reference. Smaller ones capture validation code and schemas. These partitions give little evidence for six distinct topics. There are no independent topic labels.

One warm pass and three measured passes in alternating order returned identical decisions and clusters. Median wall times including the encoder subprocess, vector transfer, pair scoring, question search and clustering were 21.01 / 19.35 seconds (p95 21.64 / 19.69). Encoding alone took 20.97 / 19.30 seconds, with subprocess CPU 36.58 / 34.00 seconds. The parent and maximum child process high-water marks were 127.6 and 134.2 MiB. The child figure includes snapshot collection. The dense score matrix is limited to 5,000 rows.

### P2. Paired task experiment

Twelve [English policy questions](../../usr/scripts/prayer-corpus/tasks.json) span eight sections. The script confirms trimmed source and installed sections match, and checks each evidence string. Each question appears in all four cyclic answer positions under each condition. Within a rotation the query and choices stay fixed. A local 4-bit Qwen2.5-0.5B-Instruct model chooses the highest-scoring single token among A–D. One warmup per condition, rotating condition order, no tools, no prompt cache. There are 12 questions, **not 48 independent tasks**.

| Reference | Evidence / 12 | Correct / 48 | Wins / losses vs entry | Input tokens total | Wall p50 / p95 ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Empty | 0 | 25 | 4 / 11 | 4,268 | 18.4 / 20.6 |
| Known matching section | 12 | 39 | 9 / 2 | 19,600 | 47.9 / 76.1 |
| Eight exports joined | 12 | 32 | 2 / 2 | 130,076 | 283.7 / 292.7 |
| Installed AGENTS.md (entry) | 12 | 32 | — | 443,420 | 1,241.3 / 1,290.3 |
| Export search | 9 | 39 | 9 / 2 | 10,484 | 31.6 / 36.7 |
| Export search reversed | 9 | 41 | 10 / 1 | 10,484 | 30.7 / 36.3 |
| Installed search | 9 | 40 | 10 / 2 | 10,520 | 30.7 / 35.3 |
| Installed search reversed | 9 | 40 | 10 / 2 | 10,520 | 30.4 / 36.4 |

Search uses only the question, BM25 with k1 1.2 and b .75, over distinct trimmed nonblank lines excluding marker lines. It passes the five best rows, or those same rows in reverse order. Both searches miss evidence on questions 2, 5 and 7. Correct guesses remain possible. The installed search gains ten answers and loses two compared to the full entry. Reversing its rows changes individual outcomes despite the equal total. [Position effects](https://aclanthology.org/2024.tacl-1.9/) warrant paired testing. This small result cannot establish an optimal ordering or justify dropping mandatory context.

Times include chat formatting, tokenization and synchronized first-step scoring. They exclude loading, retrieval and subsequent generation. Index construction took median 21.4 / 20.0 ms and a batch of twelve searches 37.4 / 36.3 ms. The model process peaked at 865.7 MiB RSS, excluding separate GPU accounting. Local inference incurred no hosted API charges. The table gives model-specific input cost units plus one constrained output decision per trial. Power, monetary compute cost, free-form coding success and long-output latency were not measured.

### Per-method measurements

On the same Darwin arm64 host, Node 22.14.0 with ICU 76.1, one warmup and five samples per cell, alternating method and corpus order. Each cell gives median elapsed / nearest-rank p95 elapsed / median process CPU in milliseconds. Peak process RSS for the combined run was 276.7 MiB. These are local observations. At five samples p95 is the maximum.

The timer starts with decoded documents in memory. Default and single-module runs include segmentation and report construction. `numbers` also preserves case. The overlap methods reuse the rows built by `extract`. The instruction comparison reuses four-word pairs. File discovery, loading and JSON serialization are outside these times. No sum of isolated module times estimates the default path.

| Method | Exports | Installed |
| --- | ---: | ---: |
| default | 126.0 / 127.6 / 135.3 | 118.7 / 122.5 / 128.9 |
| numbers | 128.1 / 131.1 / 141.3 | 122.9 / 129.6 / 142.3 |
| words | 44.9 / 46.7 / 45.7 | 40.5 / 43.5 / 42.4 |
| sentences | 16.7 / 16.7 / 17.6 | 15.2 / 16.2 / 16.4 |
| duplicates | 15.9 / 16.2 / 16.8 | 14.7 / 16.0 / 16.1 |
| diversity | 28.2 / 29.8 / 28.7 | 27.1 / 28.6 / 27.6 |
| phrases | 46.9 / 52.1 / 49.8 | 43.9 / 45.5 / 47.8 |
| keywords | 30.4 / 40.7 / 31.5 | 29.3 / 31.3 / 29.7 |
| icu | 52.6 / 54.0 / 52.6 | 49.9 / 52.3 / 50.1 |
| protected | 69.5 / 72.1 / 69.8 | 65.7 / 66.6 / 65.5 |
| characters | 102.7 / 105.5 / 108.8 | 96.3 / 98.8 / 99.7 |
| repeats | 16.9 / 17.7 / 22.3 | 15.4 / 16.9 / 18.8 |
| prose | 14.0 / 14.8 / 19.3 | 12.4 / 17.0 / 17.3 |
| extract | 4.9 / 5.2 / 5.0 | 4.6 / 7.5 / 5.2 |
| instructions | 7.0 / 8.6 / 9.4 | 6.4 / 11.4 / 8.5 |
| three | 14.4 / 27.3 / 19.7 | 14.1 / 16.3 / 19.1 |
| four | 14.9 / 15.9 / 20.7 | 17.0 / 21.7 / 23.5 |
| five | 17.3 / 21.8 / 20.4 | 15.1 / 18.8 / 18.0 |
| protectedFour | 105.5 / 110.3 / 111.3 | 98.1 / 102.9 / 102.4 |
| chars | 982.2 / 1047.3 / 987.8 | 891.4 / 922.3 / 896.6 |

### Reproduction and checks

Use trusted, unchanged checkouts. Set `SOURCE` to the prayers repository. Build the TypeScript workspace with `npm run build --prefix npmjs/pray-cli` if needed. Run from this root. Keep the results local because paths, occurrence locations and scores remain visible. The scans omit source bodies.

```sh
STUDY=usr/scripts/prayer-corpus
D=$(mktemp -d)
node --test "$STUDY/benchmark.test.mjs"
node "$STUDY/benchmark.mjs" "$SOURCE" > "$D/bench.json"
node "$STUDY/evaluate.mjs" > "$D/languages.json"
ruby "$STUDY/parity.rb"
ruby usr/scripts/lock-matrix.rb analysis analysis-edge
npmjs/node_modules/.bin/biome lint "$STUDY"
make loc-check
git diff --check
git diff --exit-code HEAD -- scripts/pressure-ceilings.json
```

All four benchmark tests passed. The initial benchmark dropped instruction counts during serialization. A failing check on both output populations exposed the issue. The corrected rerun reported 5,471 and 5,190 instruction lines and retained every other measured count and location. The seven-language evaluator completed and the three clients matched on 238 documents at 1,063 default and 1,094 numeric tokens. All six analysis matrix combinations passed. Biome passed on nine files. The line check had 174 warnings and zero failures. Both Git checks passed.

For the optional semantic run use macOS with the English sentence encoder, Swift and Python 3.12.13 with NumPy 2.4.6. For the optional task run use a Metal-capable host, tokenizers 0.22.2, MLX 0.31.2, mlx-lm 0.31.3 and Transformers 5.9.0. Set `PY` to that interpreter. Supply a local [Qwen checkpoint and tokenizer](https://huggingface.co/mlx-community/Qwen2.5-0.5B-Instruct-4bit/tree/a5339a4131f135d0fdc6a5c8b5bbed2753bbe0f3) in `$D/qwen` and the [GPT-OSS tokenizer](https://huggingface.co/openai/gpt-oss-20b/tree/6cee5e81ee83917806bbde320786a8fb61efebee) as `$D/oss-tokenizer.json`. No project runtime dependency was added.

```sh
export HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1 PYTHONDONTWRITEBYTECODE=1
swiftc -O -module-cache-path "$D/cache" "$STUDY/embeddings.swift" -o "$D/vectors"
"$PY" "$STUDY/model_study.py" "$SOURCE" "$D/qwen" "$D/oss-tokenizer.json" > "$D/model.json"
"$PY" "$STUDY/meaning.py" "$SOURCE" "$D/vectors" > "$D/meaning.json"
```

The two local studies completed four rotations and four passes respectively. To reproduce the single-line counterfactual, encode the original `AGENTS.md` and then the concatenation of all lines except line 188 with original line endings, using `Tokenizer.from_file` and `add_special_tokens=False`. Check first that the two cited lines are still identical.

The benchmark JSON uses zero-based document indices into `paths` and one-based line and Unicode scalar column numbers in `repeats.groups[].at`. Passage indices `i` and `j` resolve through `locations` to all document and line pairs. The semantic report uses the same passage order. Use only results from the same checkout. For example, inspect the first covered pair below the Jaccard cutoff.

```sh
jq '.workspace | .locations as $loc | [.four.pairs[] | select(.jaccard < 0.6)
  | {jaccard, containment, left: $loc[.i], right: $loc[.j]}][0]' "$D/bench.json"
```

## Next

Collect independent judgments on naturally authored multilingual rules, including omitted prohibitions and changed scope. Separate code, templates and prose before rerunning topic clustering. Compare full and retrieved context on repository tasks with executable acceptance checks, preserving mandatory rules in every arm. Keep corpus-wide repetition separate from tokens actually loaded per request.

## Source

- [Inventory](../../usr/scripts/prayer-corpus/inventory.mjs), [benchmark](../../usr/scripts/prayer-corpus/benchmark.mjs), [locations and prose](../../usr/scripts/prayer-corpus/signals.mjs) and [passage comparisons](../../usr/scripts/prayer-corpus/passages.mjs)
- [Retrieval](../../usr/scripts/prayer-corpus/study.py), [model experiment](../../usr/scripts/prayer-corpus/model_study.py), [local vectors](../../usr/scripts/prayer-corpus/embeddings.swift) and [semantic evaluation](../../usr/scripts/prayer-corpus/meaning.py)
- [Text analysis guide](../text-analysis.md) and [initial research](20261220190611_text-analysis-for-generative-software.md)
