# Choosing fragment markers

Keep paired markers in a file that Pray updates alongside project text.
If a client needs a different layout, give it a separate read-only copy.
First decide what someone must be able to do with the file.

## What works in installed files

| Need | Use | Constraint |
| --- | --- | --- |
| Update several passages and keep local paragraphs | `compose` with marker pairs | Markdown and HTML destinations only |
| Keep the pairs without the default introduction | `header: false` on a new compose destination | Existing introductory text can survive an update |
| Deliver one complete document, JSON, or another format without comments | An exclusive `file:` destination | Requires a file export. Pray owns the whole output |
| Keep a set of separate files | `tree` with a folder export | The consuming tool must know which files to load |

For example, to embed a local source in a new Markdown file, put the
following in `Prayfile` and create `.agents/project.md` before installing.

```ruby
prayfile "1"
compose "AGENTS.md", header: false do
  pray "./.agents/project.md"
end
```

The destination will look like this. The generated ID will vary.

```md
<!-- pray:p7f3k9m2 -->
## Review
Check the failing case before changing code.
<!-- pray:p7f3k9m2 -->
```

Edit `.agents/project.md`, run `pray plan`, review the diff, then run
`pray install` and `pray verify --strict`. For package content, change the
package source or selection. Direct edits inside a pair can block installation.

Keep these boundaries in mind.

- Each ID opens and closes one span on separate lines in one destination.
  The canonical ID has 8 to 16 lowercase ASCII letters or digits. Never nest
  pairs or copy a pair twice into one target. A bare ID cannot identify a
  package across projects.
- Project text outside pairs can stay local. Inserting a paragraph above
  a pair can move its locked lines. [Compare project text](text-analysis.md#compare-project-text)
  while the pairs are intact. If every locked pair disappears from a
  nonempty file, planning and writing stop. [Save a copy and reconcile
  local edits](../README.md#recover-a-previously-managed-file) before recovery.
- The banner defaults on for `AGENTS.md`. Changing `header` on an existing
  file can leave the old introduction in place. Check the actual file.
  A `markers:` override is unsupported. Changing delimiters by hand can
  prevent Pray from finding a managed block.
- Standalone marker lines are reserved even inside Markdown examples.
  Use an inline code span when documenting an example in a managed body.

### If the boundaries disappear

If `pray verify --strict` reports missing pairs, save a private copy of
the current file before running a command that writes it. When every
pair has disappeared, installation can replace the whole file even
after a successful plan. Compare your copy with a known version of
the marked file and its matching lock. Preserve new local paragraphs
separately while restoring the boundaries. Review the diff and run
verification again before installing. Never infer ownership from a
repeated heading alone.

For a file tracked in Git, `git diff HEAD -- AGENTS.md Prayfile.lock`
shows changes since the selected commit, including local paragraphs
outside the pairs. Keep that diff private. Strict verification checks
managed content and positions. It can succeed after a local wording
change. See the [recovery trials](issues/20261226163803_missing-fragment-boundaries.md)
and [snapshot comparison](reviews/20261226163659_fragment-shadow-snapshots.md).

### Trace a passage

From a checkout, use the local report with the current line, the locked
line or a marker ID from that destination. Replace the sample selectors.

```sh
ruby usr/reports/locked-span.rb . AGENTS.md current:8
ruby usr/reports/locked-span.rb . AGENTS.md locked:8
ruby usr/reports/locked-span.rb . AGENTS.md pray:p7f3k9m2
```

These lookups report lock claims. Verify the workspace separately. A copied
passage needs its original destination and matching lock for attribution.

## Decide whether to split a passage

Split when a rule needs independent selection, versioning, attribution or
replacement. Keep a heading with its body when they always change together.
Do not pad short rules to reach a target size.

For a quick estimate divide the cost of the pair by the total cost of the
body and pair. In the [366-fragment study](issues/20261226161154_fragment-reader-budgets.md),
a typical pair cost 18 tokens. With a 200-token body that is about 8.3%.
With 400 tokens it is about 4.3%. At the observed high of 23 tokens, the
corresponding shares rise to 10.3% and 5.4%. These are planning estimates.
Retokenize the complete file with the reader's encoding before deciding.

Use `pray analyze --budget 32768b` in the Rust CLI to find cut or omitted
bodies. The limit applies per file. Reserve space for other inputs if the
client combines files. If the reader projection still exceeds the limit,
move optional instructions to narrower scopes or select fewer exports.
Keep mandatory instructions available on every path where they apply.

## Experiment with a reader copy

The following profiles belong to a checkout-only [research tool](../usr/scripts/prayer-corpus/profile_study.py).
They do not change the installer. Use a fresh private directory for reports.
The preview option prints the **complete document**, including local text.
Never redirect it to a managed path, a checked-in file or a shared log.

```sh
work=$(mktemp -d)
target/debug/pray analyze --layout > "$work/layout.json"
probe=usr/scripts/prayer-corpus/profile_study.py
python3 "$probe" "$work/layout.json" AGENTS.md --budget-bytes 32768 --samples 1
python3 "$probe" "$work/layout.json" AGENTS.md --short-banner --profile guide --preview > "$work/reader.md"
```

Run `cargo build -p pray-cli` first. Use a current, trusted layout report.
The input file must match a single composed snapshot with no edited or
moved spans. To compare token counts, add `--budget-tokens 8192` to a
measurement command. This requires [two cached vocabularies](text-analysis.md#compare-token-encodings-locally).
The default is three samples. A preview takes one profile and no budgets.

| If the reader needs... | Try | What is lost or required |
| --- | --- | --- |
| An editing instruction people can see | `--short-banner --profile guide` | Replaces the stock introduction. No per-passage mapping |
| One file-level hint | `--profile source`, `notice` or `count` | No body ranges. A filename or count cannot authenticate the file |
| Selected passages that travel with their IDs | `--profile select --keep ID` | Repeat `--keep` for additional IDs. Other passages lose their markers |
| A compact directory of all IDs and ranges | `--profile delta` | Exact bytes and an independent snapshot digest are needed for trustworthy lookups |
| All text first, metadata last | `--profile footer` | Truncation can remove the directory while leaving all bodies complete |
| A lower bound on input size | `--profile reader` | No inline metadata. The visible introduction remains |

By default, the probe preserves the visible introduction. Use
`--short-banner` only with the exact stock `AGENTS.md` preamble and
`source`, `notice`, `count`, `guide` or `select`. With `select` it adds a
`Prayfile.lock` hint. A customized preamble causes this option to fail.

Inspect both source and rendered Markdown. [GitHub hides HTML comments](https://docs.github.com/en/get-started/writing-on-github/getting-started-with-writing-and-formatting-on-github/basic-writing-and-formatting-syntax#hiding-content-with-comments)
in rendered Markdown. A client reading raw bytes can still consume them.
[CommonMark HTML block boundaries](https://spec.commonmark.org/0.31.2/#html-blocks)
can separate two paragraphs or lists. Removing comments can merge them.
Within a code fence the same characters can become visible example text.

See the [profile comparison and workflow checks](reviews/20261226162449_fragment-marking-and-reader-layouts.md)
for the measured costs, format limitations and recovery checks.
