# What a fragment snapshot can recover

## Participants

Andrei Makarov

## Decisions

Keep the marked destination editable. Build a view of its current
regions from the file and lock on demand. Offer a previous version as
a comparison base when available. The experiment adds no second lock,
home-directory store, installation mode or automatic merge.

The first maintenance improvement is a warning before a write loses
project text. It requires no history. The [open issue](../issues/20261226163803_missing-fragment-boundaries.md)
defines the case and the proposed interaction.

## Effects

### Can a shadow replace the markers?

No for arbitrary edits. Start with one accepted file and a fragment
whose first line is `Check.`. Insert another `Check.` immediately
before its opening marker. Repeat from the same base, this time
immediately after the opening marker. The first edit belongs to the
project. The second changes the managed body. Erase the markers and
the two resulting files are byte-identical.

Even a perfect copy of the previous file and an exact diff of the new
plain text leave these histories indistinguishable. A lossless lexer
has the same limit. An editor that records which region received the
edit could retain information that an ordinary file save discards.

### What changes can a person see?

The Python probe against the Rust CLI used two sources with identical bodies and distinct
IDs. It compared the last accepted bytes, the working file and a new
render produced separately from the accepted file. It compared exact
spans including delimiters, and gaps before, between and after them.
The term gap includes generated headers and whitespace.

- Replacing `First.` with `First?` outside the pairs passed strict
  verification and drift. The lock and fragment rows stayed identical.
  A word-only comparison missed it. The saved fingerprints located
  gap 0. A file digest alone could flag a change without locating it.
- Adding a line above the first pair moved the locked lines. Strict
  verification returned 6. Combining the old gaps with the current
  marked spans recovered the exact previous file in memory. An edited
  span or a wrong gap failed the independent whole-file digest check.
- Editing the first body on disk and changing both sources produced
  `diverged` for the first span and `source` for the second. Equal edits
  on both sides produced `same change`. This is a byte comparison.
  Pray normalizes line endings and trailing empty lines for managed
  checksums. The probe does not decide which writes are permissible.
- Missing history, another checkout or previous lock, changed target,
  package, export or order gave no comparison. Repeated IDs and stale
  file bytes failed validation. The caller supplies trusted scope and
  CLI reports. This does not authenticate a sidecar from another party.

### What would be stored?

The control was this checkout's `AGENTS.md` on a working tree based
on `4c9bf5e`. Its 24 pairs left 224 bytes outside spans. Observed
payload sizes in bytes follow. The second numeric column uses Python zlib
defaults. This excludes common identity, schema, integrity and
filesystem costs. Each row serves a different purpose.

```text
raw    zlib   payload
41349  16101  complete accepted file
84402  19539  JSON runs of words, whitespace and punctuation
 1568    927  49 binary SHA-256 digests of spans and gaps
  330    182  JSON array of 25 exact gaps
```

The gap array was small on this control. It contains actual text
and needs exact matching marked spans for full recovery. A regenerated
body, even one that passes a normalized checksum, might differ. The
gap array exceeded the raw hash array after appending 1000 local
Unicode lines with CRLF to the two-fragment fixture. The lexical
encoding round-tripped, but cost more here than the raw snapshot.
These observations do not rank all possible encodings or projects.

A snapshot beside an unchanged file saves zero input tokens for a
reader consuming that file. Only a change to the bytes actually loaded
can produce the [previously measured savings](20261226162449_fragment-marking-and-reader-layouts.md).
A separate reader can use a map bound to its exact digest. Invalidate
the map on any edit. Keep the marked original for future updates.

### Where should state live?

- For current ownership, rebuild ranges from the selected destination
  and `Prayfile.lock`. A fresh checkout needs no extra state. Local
  text outside markers has no locked content hash.
- For historical comparison, start with an explicitly chosen revision
  containing both file and lock. Label the revision. A commit can
  predate uncommitted notes or differ from the last successful install.
- For optional change detection, [RFC 0071](../../rfcs/0071-project-local-pray-directory.md)
  already permits project-local `.pray/state.json` hints. Losing hints
  resets the comparison to unknown. Never report clean on a miss.
  Rebuild current layout with one local scan. Earlier notes cannot
  be recomputed from packages.
- For recovery without old sources, retain exact bytes in an explicitly
  chosen history or backup. A snapshot only covers edits present when
  captured. Even the latest successful install cannot recover later
  unsaved changes. Preserve the current file before any repair.
- A per-user store introduces cross-checkout lookup, retention and
  private-text risks. The experiment found no need for one. The
  interrupted-write journal is cleared after success and is unsuitable
  for history. A second committed lock would also need conflict and
  synchronization rules for project prose.

### Prior art and limits

[Shadow DOM](https://developer.mozilla.org/en-US/docs/Web/API/Web_components/Using_shadow_DOM)
encapsulates a component's inner structure in a running browser. A
plain file consumer has no such runtime. The useful parallel is the
separation between a visible view and an internal structure.
[ECMA-426 source maps](https://tc39.es/ecma426/)
separate mappings from optional source contents. That distinction
also separates locating a passage from recovering its old bytes.

[Git merge-file](https://git-scm.com/docs/git-merge-file) compares
current, base and other files. [Kubernetes client-side apply](https://kubernetes.io/docs/tasks/manage-kubernetes-objects/declarative-config/)
uses the previous configuration to identify removals. [Server-side apply](https://kubernetes.io/docs/reference/using-api/server-side-apply/)
tracks ownership of fields. Pray already has stable handles for
marked passages. Free prose lacks the field identity needed to infer
ownership after every edit.

### Reproduction

Use a built Rust CLI and the repository's Ruby and npm clients.
The last pipeline reads the local report without writing a copy.

```sh
cargo build -p pray-cli
python3.13 -B -m unittest discover -s usr/scripts/prayer-corpus -p '*_test.py'
cargo test -p pray-cli --test marker_layout --test install_validation --test install_drift
cargo test -p pray-core --lib render::
ruby usr/scripts/lock-matrix.rb fragment-recovery
PRAY_NO_VERSION_CHECK=1 PRAY_OFFLINE=1 target/debug/pray analyze --layout |
  python3.13 -B usr/scripts/prayer-corpus/shadow_study.py /dev/stdin AGENTS.md
```

The first focused run had four missing-module errors and one passing
CLI boundary check. The next extension exposed a missing lexical
measurement. All seven study tests subsequently passed within 24
Python tests. The Rust runs passed 23 CLI and 11 render tests. The
18 cold checkout observations include the replacement risk recorded
in the issue. No persistent store, concurrent writer, real editor or
model ingestion was tested.

## Next

Test the proposed warning with ordinary project edits and interrupted
updates. Before implementing history, establish whether users need
old bytes unavailable from version control. Require explicit retention,
deletion, access and capacity rules before storing any project prose.
Measure storage and recovery on additional projects before choosing
an encoding.

## Source

- [Study](../../usr/scripts/prayer-corpus/shadow_study.py) and [fixture tests](../../usr/scripts/prayer-corpus/shadow_study_test.py)
- [Ownership](../../rfcs/0030-render-markers-ownership.md) and [destination provenance](../../rfcs/0126-destination-provenance.md)
- [Working with installed markers](../fragment-markers.md)
