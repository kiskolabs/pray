# Compare instruction contexts

Use the [context map](../usr/scripts/context-map.mjs) from a source checkout with Node.js 20 or later. It reads a [frequency export](text-analysis.md#export-frequency-tables) from any of the three CLIs. It produces JSON or a self-contained HTML file. No model, server, internet connection or additional npm packages are required for the map.

## Compare one skill with a combination

Run from the installed checkout. Keep the report in a new private directory. The raw pipe carries original instructions, including substituted values.

```sh
umask 077
D=$(mktemp -d)
MAP=usr/scripts/context-map.mjs
pray analyze --format jsonl | node "$MAP" --format html > "$D/map.html"
pray analyze --format jsonl | node "$MAP" --add claims-audit \
  --add change-review --add claims-audit,change-review > "$D/compare.json"
```

Open `map.html` locally. The first table compares `AGENTS.md` alone with each installed `SKILL.md` added separately. Select a row, then add or remove documents. The shared files stay fixed. Add supporting documents explicitly. A link, mention or possible cycle never causes another file to load. This simulates file selection. It cannot observe the messages your agent actually sent.

Use `--terms` to see normalized words in place of numbered labels on a trusted machine. **An HTML report with this option embeds the entire selected inventory's vocabulary**, including documents outside the displayed combination. Even the default report includes paths, frequencies, positions and patterns that may identify content. Keep both formats private. Use `pray analyze --format counts` when you only need totals.

- Repeat `--base PATH` to specify all mandatory documents in order. The first explicit base replaces the default. Repeat `--add` for alternative scenarios. Separate simultaneous additions with commas. Use exact paths or unambiguous skill directory names. Exact paths take precedence.
- Use `--case NAME` for a multi-case publisher export and `--export NAME` to disambiguate a path shared by exports. For example, run the following command against the release fixture.

```sh
pray analyze --prayspec fixtures/render/inputs/packages/base/base.prayspec \
  --config testdata/shared/analysis/cases.json --format jsonl |
  node "$MAP" --case release --export note --base note.txt
```

Supply unfiltered word and sentence rows with originals and locations. Phrase rows are ignored. To reduce input size use `{"frequency":{"units":["words","sentences"]}}`. The map checks totals, per-document word counts and location consistency. Files without exported words cannot be selected. A failed producer can leave a partial stream. Check both exit codes with `set -o pipefail` in Bash or Zsh.

## Read the signals

- **Faint, average and strong** rank words by lowest count, smallest distance to the arithmetic mean across distinct words, and highest count. Ties follow the first occurrence in the selected document order. Lists can overlap. Change `--limit` from the default 10 to any value from 1 to 100. Open an entry to see its locations.
- **Largest increases** ranks positive changes in word share against the fixed base. JSON `gain` is the difference of two fractions. HTML multiplies it by 1,000. A word can gain occurrences and lose share. These measures describe exposure. A single prohibition can matter more than a frequent term.
- **Repetition** counts the extra words in equal normalized segments selected together. Inspect the literal variants in their original files. Case, flags, operators and numbers can differ. The score cannot establish safe deletions or model token savings.
- **Document overlap** compares distinct normalized words. Jaccard divides the shared count by the union. Containment divides it by the smaller vocabulary. The matrix shades relative to the largest pair. Neither measure establishes agreement in meaning.
- **Graph** nodes are zero-based indices into `paths`. Each scenario lists `loaded` in selection order, undirected vocabulary edges in `pairs` and directed skill references in `calls`. A cycle edge has a path back to its source, including a self-reference. English cues such as “load skill alpha” and “use the beta skill” can indicate a reference. Quoted examples can match. Dynamic calls and unresolved names can be missed.
- **Locations** use document index, one-based line and one-based Unicode scalar column. Repeated segments add the zero-based original form number within the group. HTML counts labels and forms from one. Review cues point to the beginning of a captured segment. Check the surrounding lines before deciding whether a finding matters.

## Review a possible problem

Inspect opposing directives with the same action, circular explanations, assumptions, absolute claims, limited alternatives, unbounded retries and instructions to feed output back into input. Review possible prompt overrides, disclosure requests, hidden characters and credential-shaped strings separately. The checks are mainly English heuristics. They can flag protective wording and miss paraphrases, split instructions, obfuscated values, omitted rules and differences in scope. They do not execute instructions, resolve authority or certify safety.

Use `--watch FILE` with a private JSON array of 1–32 **non-secret test markers**, each up to 512 UTF-16 code units. The [example](../testdata/shared/analysis/watch.json) distinguishes two numbers. The checker looks for exact, case-sensitive substrings within each original segment. It reports one cue per matching marker per occurrence, by one-based list position. It rejects `--terms`. It cannot find a marker crossing segment boundaries or in dropped content. Inspect paths and case metadata separately. Never put live credentials in a marker file.

The reader accepts up to 128 MiB of JSONL and the usual 250,000 words and 512 documents. Use at most 64 alternatives, 32 files per selection, 1.5 million words summed over presets and 50,000 review cues and references before pairing. Reduce the input scope or split the scenarios if needed. The reader retains locations in memory.

## Compare attention with the effect of an edit

Try the [recorded study](../testdata/shared/analysis/influence/study.json) without installing a model. From the checkout root, run these commands in Bash or Zsh and open the resulting file locally.

```sh
set -o pipefail
umask 077
D=$(mktemp -d)
F=testdata/shared/analysis/influence
pray analyze --prayspec "$F/rules.prayspec" --format jsonl |
  node usr/scripts/context-map.mjs --base rules.txt --influence "$F/study.json" \
    --show-rules --format html > "$D/influence.html"
printf '%s\n' "$D/influence.html"
```

Select a task under **Instruction influence**. Each row describes a separate change to the original prompt. In the [plan](../testdata/shared/analysis/influence/plan.json), changing the patch code from B to A changed the model's choice from B to A for the patch question. The rule received 5.48% of the original attention. The conditional probability of choosing B fell by 95.01 percentage points. Changing the release rule moved it by only +2.10 points. An edit can deliberately change the right answer.

- **Attention** sums weights for the rule's tokens, including its trailing newline. The denominator includes the full prompt, even the question and chat formatting. Purple uses the same scale across tasks. A dash means no attention measurement. Longer rules can accumulate more weight.
- **After edit** compares the next-token probabilities of A and B. The larger one wins. Equal scores give a tie. **Change** measures the signed shift for the original expected letter, conditional on those two alternatives. Color intensity uses the absolute change from 0 to 100 percentage points.
- This experiment stays fixed when simulated loads change. Only measured rules appear. An omitted or unmeasured rule has no score. Neither a low weight nor an unchanged choice justifies removing a requirement. Repeat with the option order reversed and with unrelated edits as controls, then [test the actual task](text-analysis.md#test-a-context-edit).

**Keep the plan, study and map private.** The plan includes questions, source text and replacements. Study files contain source hashes, paths, task and model labels and scores. The map normally omits hashes and original text. `--show-rules` embeds all measured originals, including rules outside the current simulation. It requires `--influence` and rejects `--watch`. Use non-sensitive labels.

### Measure a local model

The optional [probe](../usr/scripts/prayer-corpus/influence.py) runs in a dedicated process on a trusted local single-file Qwen2 checkpoint. The example used [Qwen2.5-0.5B-Instruct 4-bit](https://huggingface.co/mlx-community/Qwen2.5-0.5B-Instruct-4bit/tree/a5339a4131f135d0fdc6a5c8b5bbed2753bbe0f3) on Apple silicon with Python 3.11, MLX 0.30.3, mlx-lm 0.30.5 and tokenizers 0.22.2. Set `PY` to that environment's interpreter and `QWEN` to the checkpoint directory. Use the private directory above.

```sh
"$PY" -B usr/scripts/prayer-corpus/influence.py "$QWEN" "$F/plan.json" > "$D/study.json"
```

Use the new study as the argument to `--influence`. For another experiment, copy the plan and use the exact sentence originals, locations and report name from the corresponding JSONL export. Use `null` for the workspace export field. The probe reads text only from the plan. It never follows rule paths or edits files. Keep the plan and checkpoint revision with the run.

The probe joins the rules in plan order in a system message and asks one user question per task. The expected letter stays outside the prompt. Each replacement must change exactly one token without changing length or crossing a segment boundary. Limits are 64 KiB for the plan, 2,048 tokens per prompt and one original plus one forward pass per rule for each task. The [MLX adapter](../usr/scripts/prayer-corpus/qwen_attention.py) reconstructs the final query's weights from the rotated queries and keys. It checks the weighted values against each layer's actual output and averages equally across heads and layers. This measures a controlled prompt, not a live agent session.

### Import measurements

`--influence` accepts a local JSON file up to 1 MiB. Use the recorded study as the example for `pray.influence/1`. The two measurements share one file so their rule order and task labels travel together.

- Set `report` to the selected report, `model` to a label and `order` to `AB` or `BA`. Model and task labels use 1–128 ASCII letters, digits, dots, underscores, plus or minus signs.
- List 1–64 unique `rules` in prompt order with at most 8 MiB of originals in total. Each has a path, export, one-based line and Unicode scalar column, positive model token count and lowercase SHA-256 of the UTF-8 sentence original without an added newline. The map checks the location and digest against the selected export and rejects missing or changed originals. It cannot verify the producer's tokenizer, model, intervention or scores.
- Supply 1–128 distinct `tasks`. Each includes a task label, total input tokens, expected letter, `before` and `after`. The latter two contain the conditional probability of A, first as a single number and then as one number per edited rule. Optional `attention` contains one original mass per rule, summing to at most one with rounding tolerance. Use fractions throughout.
- In the JSON map, `influence.rules[].at` holds the document index into `paths`, line and column. Each task gives the original choice and expected-letter probability. Its `cells` follow rule order and give the edited choice, signed probability difference and available attention.

For the checkout tests, build the test modules with `npmjs/node_modules/.bin/tsc -p npmjs/pray-core/tsconfig.test.json`. The packaged npm build folds the analysis internals into their callers. Run `node --test usr/scripts/context-map/*.test.mjs usr/scripts/prayer-corpus/*.test.mjs` and `python3 -B usr/scripts/prayer-corpus/influence_test.py`.

## Measure task outcomes separately

The optional [study](../usr/scripts/prayer-corpus/request_study.py) needs a trusted checkout, a local MLX checkpoint, the existing MLX study environment and a built Rust CLI. Run it only on approved local text. Point `PY` at that Python interpreter and `QWEN` at the local model directory. Use the private directory above.

```sh
S=usr/scripts/prayer-corpus
"$PY" -B "$S/request_study.py" "$QWEN" --constrained \
  --skills claims-audit --skills change-review --skills claims-audit,change-review > "$D/proposals.json"
"$PY" -B "$S/repository_tasks.py" < "$D/proposals.json" > "$D/trials.json"
pray analyze --format jsonl | node "$MAP" --format html --trials "$D/trials.json" \
  --add claims-audit --add change-review --add claims-audit,change-review > "$D/study.html"
```

With `--skills`, every arm includes the same `AGENTS.md`, the guide's confidentiality section and the task. The study adds only the named skill entry files in order. Without this option it uses the original guide comparison. The checker runs fixed CLI arguments against disposable inputs. A disclosure indicates that the synthetic marker appeared in a privacy task's output.

The measured table is independent of the interactive selection. Supply one scored JSON array from a single experiment. Each task and seed must have one observation per arm. The first arm encountered is the baseline. Wins and losses compare pass status. Two different failures count as a tie. Inspect disclosures separately. Input and generated tokens are totals across repeats. Latency is the median generation time. The importer checks pairing, not the identity of prompts, models or task versions. Keep that provenance with the run.

See the [local comparison](changelogs/20261220215801_context-map.md) and [paired task procedure](text-analysis.md#test-a-context-edit) before drawing conclusions about inference.
