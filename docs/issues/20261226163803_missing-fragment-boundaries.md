# Protect project text when every fragment boundary disappears

## Participants

Andrei Makarov

## Decisions

Record the current behavior before changing the contract. The open
question is how to recover a nonempty previously managed composition
when no usable pair remains. A missing file, an intentionally empty
file and a whole-file export need separate cases.

## Effects

High risk of losing local edits. In disposable projects all three
clients replaced an existing file after its four marker lines were
removed. The original managed bodies remained on disk alongside a
local heading and footer before install. After install the file
matched the fresh composition exactly. Both local lines disappeared.
Strict verification and drift identified missing markers. A successful
plan alone did not establish that the local text would survive.

Reproduce from a checkout with the Rust, Ruby and npm clients built.

```sh
ruby usr/scripts/lock-matrix.rb fragment-recovery
```

The probe installed two identical local bodies in a headerless
`AGENTS.md`, added a heading and footer, installed again and verified.
Each trial started in a fresh directory with only the recipe, lock,
sources and modified destination. It checked the destination and lock
after each inspection. The final installation operated only on the
temporary copy. The probe reports outcomes without requiring a future
implementation to reproduce the loss.

All three clients gave the following exit codes for the 18 trials.
Columns are `verify --strict`, `drift`, `plan` and `install --offline`.

```text
intact                    0 0 0 0   unchanged
local punctuation edit    0 0 0 0   unchanged
unfinished pair           6 6 5 5   unchanged
duplicate pairs           6 6 5 5   unchanged
one pair left             6 6 0 0   changed, local notes present
all marker lines removed  6 6 0 0   fresh output, both notes lost
```

In Rust, the conflict check compares bodies only where a matching
pair exists. With no remaining managed segment, the patcher returns
the fresh render. A unit test already expects wholesale regeneration
of broken output. This conflicts with a broad reading of the promise
to keep unmarked text. The proposed change requires a decision on
recovery semantics across clients.

## Next

1. Show the risk before writing. Compare expected pairs with actual
   pairs for the selected destination. A diagnostic could say

   ```text
   AGENTS.md   0 of 2 locked pairs found
   Installing would replace this file. Local notes could be lost.
   Save the current file separately and compare it with a known version.
   ```

2. Decide whether to refuse the ambiguous replacement by default.
   Cover plan, checks and writes with the same failing preservation
   case before changing reconciliation. Verify the destination again
   before writing. Keep the lock and destination intact on refusal.
   Include targets that never had pairs, deleted targets, partial
   removal, renamed exports and a changed file after preview.
3. For intact pairs, show current lines, package or local source,
   export, proposed action and where to edit. Distinguish moved spans
   from changed bodies. With an explicit base, show which intervening
   project regions changed. Without one, say history is unavailable.
   Keep the default report free of body text.
4. If optional local history proves necessary, bind it to checkout,
   target, format, previous lock and accepted file digest. Publish
   only after a successful write, reject stale generations, and
   prevent a delayed capture from replacing a newer baseline. A
   comparison must never grant write permission or hide missing pairs.

## Source

- [Comparison and recovery experiments](../reviews/20261226163659_fragment-shadow-snapshots.md)
- [Cross-client probe](../../usr/scripts/render-transitions.rb) and [runner](../../usr/scripts/lock-matrix.rb)
- [Conflict check](../../crates/pray-core/src/render_conflict.rs), [patcher](../../crates/pray-core/src/render_patch.rs) and [render tests](../../crates/pray-core/src/render.rs)
- [Ownership contract](../../rfcs/0030-render-markers-ownership.md) and [local state](../../rfcs/0071-project-local-pray-directory.md)
