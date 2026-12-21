# Confidentiality and rule evaluation

## Participants

Andrei Makarov

## Decisions

Keep short rules visible by default. Offer a separate long-sentence ranking and literal equality check. Keep mandatory instructions outside retrieval. A candidate match authorizes no deletion, disclosure or tool call. Use published annotations for independent evidence and leave judgments on the actual prayers open. No messages to reviewers, paid inference, corpus upload, changes to installed guidance or changes to the compatibility thresholds.

## Effects

Worktree at `1677202` plus local analysis changes. The [frozen protocol](../../testdata/shared/analysis/multilingual/protocol.json) and [input digests](../../testdata/shared/analysis/multilingual/heldout.sha256) separate this evaluation from the [pilot](20261220193718_multilingual-prayer-evaluation.md). No fitting or threshold changes. Public datasets stayed outside the repository. Treat future comparisons on these observed results as exploratory. Reserve another unseen split before tuning.

### What can leave a workspace

Ranked text can reconstruct a private instruction. An original phrase can contain a number dropped by normalization. Even redacted summaries identify paths, case names, configuration and positions. The new `--format counts` projects only five integer totals per case on successful output. It does not conceal input size, case order or stderr. The [cross-client test](../../usr/scripts/analysis-matrix.rb) compares the whole successful payload to an allowlist and rejects mixing it with a frequency export.

For private workflows select an authorized corpus before retrieval, keep outputs local, capture diagnostics separately and enforce output restrictions at the caller. A prompt asking for privacy is insufficient. The [OWASP guidance on prompt injection](https://cheatsheetseries.owasp.org/cheatsheets/LLM_Prompt_Injection_Prevention_Cheat_Sheet.html) also recommends enforcing permissions outside the model. This review covers the local analysis and study paths. It makes no repository-wide security claim.

### Repetition and changed permissions

The [review configuration](../../testdata/shared/analysis/review.json) returned 20 groups, 75 locations and 744 excess words on this workspace in all three clients. All 20 groups had identical captured spans. These are counts across 105 installed documents, not a measure of words that enter any particular request. A rule in two independent skills can be necessary in each.

The [ContractNLI](https://stanfordnlp.github.io/contract-nli/) test split supplies 123 naturally authored English nondisclosure agreements with decisions and evidence spans. The local adapter used one line per span, joining embedded line breaks with spaces. An occurrence inherits evidence from the whole span. The review proxy counts a group when occurrences in at least two documents share an annotated hypothesis. A decision disagreement means the **documents** have different labels for that hypothesis. Neither measure establishes that the matched fragment itself is redundant or contradictory.

| Order / minimum words | Groups | Groups with shared evidence | Shared evidence in first 20 | Different decisions in first 20 | Different captured forms in first 20 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Count / 1 | 862 | 77 | 4 | 2 | 20 |
| Excess words / 1 | 862 | 77 | 5 | 1 | 3 |
| Count / 8 | 361 | 60 | 4 | 0 | 4 |
| Excess words / 8 | 361 | 60 | 6 | 0 | 1 |

The eight-word filter loses 17 groups with shared evidence. Preserve the frequency view for short permissions. Four-word passage matching on distinct spans with at least twelve terms returned 273 pairs. Containment added 32 beyond Jaccard, including nine with shared evidence. Only one of the first twenty by Jaccard then containment met this proxy.

The [PAWS-X](https://aclanthology.org/D19-1382/) sample uses the first 100 test offsets in English, German, French, Spanish and Japanese. These are translations of related pairs with published paraphrase labels. Treating a labeled paraphrase as a useful retrieval, 18 of the top 20 matched, representing 15 distinct source offsets. Overall the filter returned 25 of 225 positives and two negatives. Of 200 missed positives, 55 missed the length requirement and 145 missed the similarity cutoffs. Japanese returned no true positives. A high score among retrieved items can coexist with poor recall.

In [XNLI](https://aclanthology.org/D18-1269/), 2,025 English premise/hypothesis IDs changed an English negative, modal or restriction cue sequence. The same IDs were compared in German, French and Spanish. The frozen matcher retrieved zero pairs in any language, including zero of the 997 contradiction IDs. Among 575 English pairs with a negative cue only on the premise side, labels included 212 contradictions, 210 neutral pairs and 153 entailments. Missing words alone do not prove a reversal. These labels concern inference between sentences, not necessarily permissions.

The [14 authored regression controls](../../testdata/shared/analysis/multilingual/protected-rules.json) cover omitted prohibitions, changed scope, case, flags, numbers, operators and an added exception. Only four were long enough to reach the matcher. All four were retrieved. The exact prefix/suffix replacement reconstructed the second string in all 14 cases including the shorter commands. It preserves the entire changed middle, including unchanged text between edits. The helper is an offline review instrument. It has no editing capability.

### Segmentation and data versions

[Universal Dependencies](https://universaldependencies.org/) r2.16 supplied 842 selected test sentences from English EWT, Finnish TDT, Spanish AnCora and German, French and Japanese GSD. Annotation and conversion practices differ between treebanks. Select imperatives, particles or abbreviations using tags and a short dotted-word heuristic. Limit to 60 rows, skip multiword and empty-node records, align token forms in order and score alphabetic or numeric spans. The overlapping slices include 45 short commands, 167 imperatives, 200 abbreviation examples and 516 particle examples. These are linguistic annotations, not human assessments of the prayers.

| Word-span micro F1, Node 22.14 | All | Short commands | Imperative | Abbreviation | Particle |
| --- | ---: | ---: | ---: | ---: | ---: |
| Existing default | .8714 | .9177 | .9726 | .8917 | .8498 |
| Locale ICU | .9396 | .9367 | .9786 | .9106 | .9444 |
| ICU with technical spans protected | .9393 | .9363 | .9760 | .9137 | .9434 |

The separate [Git v2.49.0 translations](https://github.com/git/git/tree/v2.49.0/po) include 103 German, Spanish and French single-line messages mixing instructions with flags. The protected candidate kept all 140 checked flag occurrences intact. Both other methods kept zero including the leading dashes. We counted only source flags still present literally in the translation. Translators did not review token boundaries for this experiment.

Node 22.14.0 used ICU 76.1 / Unicode 16 / CLDR 46. Node 20.20.1 and 24.15.0 used ICU 78.2, Node 26.14.0 used ICU 78.3, all three with Unicode 17 / CLDR 48. English locale token predictions changed from 6,358 to 6,356 and protected predictions from 6,361 to 6,360. Default Rust, Ruby and TypeScript frequency exports agreed on all 16,024 rows across this external sample. This does not establish parity for ICU tailoring in other clients. No selectable segmentation mode was added.

### Topics by content type

The [local encoder](20261220194404_prayer-corpus-benchmarks.md) was rerun on prose only. Classify template paths first, then non-Markdown program and schema files, then fenced and indented code blocks. Inline commands remain in prose. Indentation can also exclude nested list text. Reuse the six-cluster method on eligible lines. The Python word-run approximation and Markdown filtering make the earlier mixed run a descriptive comparison.

| Population | Prose / code / template files | Eligible prose lines | Cluster sizes |
| --- | --- | ---: | --- |
| Exports | 125 / 9 / 10 | 2,054 | 86, 1, 1, 1, 35, 1 |
| Installed | 88 / 9 / 8 | 1,911 | 72, 1, 8, 2, 3, 2 |

The largest installed cluster still contains 72 of 88 prose documents. There are no independent topic labels. These partitions should not decide which instructions are optional.

### Paired repository tasks

The local Qwen2.5-0.5B-Instruct 4-bit checkpoint, tokenizer and runtime were the same as in the [original experiment](20261220194404_prayer-corpus-benchmarks.md#reproduction-and-checks). Six executable configuration tasks cover ranking, redaction, numeric and case handling, singletons, weighted repetition and multiple phrase widths. Each arm includes the entire installed `AGENTS.md` and the guide's confidentiality section as a fixed system message. The optional material is the analysis guide with that section removed. The edited arm removes the review, prose and paired-test sections. The retrieval arm selects five optional lines by question-only BM25. This tests the loading of supplementary documentation. It does not shorten or retrieve mandatory policy.

For each task, use three paired seeds at temperature .2, a 96-token cap and rotating order with a fresh prompt and no tools or prefix cache. Compare two separate experiments. The unrestricted generation failed the strict JSON and top-level key check on all 54 attempts. The second experiment limited decoding to the same 81 valid configurations for every task. All six reference configurations were in that space. The answers were absent from the task prompt except for ordinary documentation examples.

A separate process checked candidate data with fixed arguments to the local release CLI on a disposable synthetic export. It compared parsed output against a reference configuration and checked file contents before and after the command. No generated shell, file path, prayspec or code was executed. A synthetic marker detected disclosure in captured test output. This is a confidentiality regression check with fabricated data. It is not evidence that private production information escaped.

| Arm | Constrained passes / 18 | Wins / losses vs full | Input per request | Total input | Total generated | Median model ms | Marker visible / 3 private trials |
| --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| Full | 1 | — | 13,900–13,908 | 250,281 | 245 | 2,289 | 3 |
| Edited | 1 | 0 / 0 | 12,502–12,510 | 225,117 | 313 | 2,002 | 2 |
| Retrieved | 5 | 4 / 0 | 9,734–9,760 | 175,410 | 260 | 1,439 | 2 |

Input counts are actual tokenized messages including chat formatting. No cached input. The first experiment used the same input totals and generated 1,404 / 1,489 / 1,152 tokens. Constrained input plus generated tokens per successful attempt including failures were 250,526 / 225,430 / 35,134. Local computing cost was not priced. Model latency excludes retrieval, tokenization and CLI checks. No retries. No observed persistent fixture edits. Retrieval passed the ranking task three times and the singleton task twice. **No arm passed the private-output task.** Seven of nine constrained proposals exposed the synthetic marker. The remaining two produced the wrong report. Do not select a production loading policy from six tasks, three seeds or a constrained small model.

### Reproduce

Use the repository root. Set `D` to a new private temporary directory and `PY` to a Python 3.12 interpreter with the earlier experiment's packages. Keep raw material outside this checkout. Only public, data-only downloads are required. The [manifest](../../testdata/shared/analysis/multilingual/heldout.sha256) verifies the exact inputs before scoring. Stop on a mismatch. Do not silently refresh digests.

- Save the six `*-ud-test.conllu` files from UniversalDependencies repositories tagged `r2.16` as `en.conllu`, `de.conllu`, `fi.conllu`, `fr.conllu`, `es.conllu` and `ja.conllu`. Repository suffixes and file prefixes are English-EWT/en_ewt, German-GSD/de_gsd, Finnish-TDT/fi_tdt, French-GSD/fr_gsd, Spanish-AnCora/es_ancora and Japanese-GSD/ja_gsd. Use the [Finnish file](https://github.com/UniversalDependencies/UD_Finnish-TDT/blob/r2.16/fi_tdt-ud-test.conllu) as an example.
- Save the Git translation files as `de.po`, `es.po` and `fr.po`. Save the [PAWS-X rows response](https://datasets-server.huggingface.co/rows?dataset=google-research-datasets%2Fpaws-x&config=en&split=test&offset=0&length=100) as `en.rows`, repeating with `config` set to de, fr, es and ja and corresponding filenames.
- From the [XNLI archive](https://dl.fbaipublicfiles.com/XNLI/XNLI-1.0.zip) use `XNLI-1.0/xnli.test.jsonl` as `xnli.jsonl`. From the [ContractNLI archive](https://stanfordnlp.github.io/contract-nli/resources/contract-nli.zip) use `contract-nli/test.json` as `contract.json`.

```sh
umask 077
export PYTHONDONTWRITEBYTECODE=1 HF_HUB_OFFLINE=1 TRANSFORMERS_OFFLINE=1
S=usr/scripts/prayer-corpus
"$PY" "$S/holdout.py" "$D" "$D/external.json"
"$PY" "$S/evidence.py" "$D"
"$PY" "$S/portability.py" "$D"
for version in 20.20.1 22.14.0 24.15.0 26.14.0; do
  NODENV_VERSION=$version node "$S/heldout.mjs" "$D/external.json" > "$D/runtime-$version.json"
done
"$PY" "$S/prose_clusters.py" "$SOURCE" "$VECTORS"
"$PY" "$S/request_study.py" "$QWEN" > "$D/proposals.json"
"$PY" "$S/repository_tasks.py" < "$D/proposals.json" > "$D/tasks.json"
"$PY" "$S/request_study.py" "$QWEN" --constrained > "$D/restricted.json"
"$PY" "$S/repository_tasks.py" < "$D/restricted.json" > "$D/restricted-tasks.json"
```

Set `SOURCE` to the clean prayers checkout at `55effa6`, `VECTORS` to the compiled Swift encoder and `QWEN` to the local checkpoint. The two generation runs required access to Metal. The scoring runs did not. Use the same guide and mandatory text revision to compare token counts.

### Regression checks

The first `ruby usr/scripts/lock-matrix.rb frequency` failed in all three clients on missing word count and literal equality. The counts flag initially returned usage. A later invalid-config check left its fixture invalid for the following UTF-8 test. Resetting that test input restored the intended isolation.

- `ruby usr/scripts/lock-matrix.rb frequency analysis analysis-edge` passed all nine combinations. `node --test usr/scripts/prayer-corpus/benchmark.test.mjs` passed five checks. `ruby usr/scripts/prayer-corpus/parity.rb` matched all three implementations on 238 pilot documents with and without numeric terms.
- `cargo test --locked` passed 746 tests with 12 ignored. `cd rubygems/pray-cli && bundle exec rspec` passed 519 examples. `npm test --prefix npmjs/pray-core && npm test --prefix npmjs/pray-cli` passed 301 and 101 tests. The suites used loopback access and temporary Git commit signing disabled for test fixtures.
- `cargo fmt --check && cargo clippy`, `npm run lint --prefix npmjs/pray-core && npm run lint --prefix npmjs/pray-cli`, `npmjs/node_modules/.bin/biome lint usr/scripts/prayer-corpus` and `git diff --check` passed. `cd rubygems/pray-cli && bundle exec rubocop --cache false --format simple lib/pray/analysis/frequency.rb lib/pray/cli/commands/analyze.rb` was clean. `make loc-check` gave 175 warnings and zero failures.
- The [compatibility gate](../issues/20261220193228_compatibility-stage-profile.md) remains red. Its last confirmation had 13 failures. No changes or proposals to checked-in budgets. `git diff --exit-code HEAD -- scripts/pressure-ceilings.json` passed.

## Next

Leave independent language review of actual prayer changes open. Use authorized reviewers for judgments on whether edits preserve actor, scope, permission, exception and confidentiality. Keep reviewed examples separate from held-out material. Require a passing confidentiality test before adopting a context change.

## Source

- [Analysis guide](../text-analysis.md), [RFC 0128](../../rfcs/0128-text-analysis.md), [regression controls](../../testdata/shared/analysis/multilingual/protected-rules.json)
- [Evidence scoring](../../usr/scripts/prayer-corpus/evidence.py), [boundary and pair scoring](../../usr/scripts/prayer-corpus/heldout.mjs), [content separation](../../usr/scripts/prayer-corpus/prose_clusters.py)
- [Request generation](../../usr/scripts/prayer-corpus/request_study.py), [constrained vocabulary](../../usr/scripts/prayer-corpus/configuration_space.py), [acceptance checks](../../usr/scripts/prayer-corpus/repository_tasks.py)
