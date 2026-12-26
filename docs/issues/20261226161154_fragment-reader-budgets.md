# Fragment reader budgets

## Participants

Andrei Makarov

## Decisions

Keep the installed marker grammar and the lock's ownership bindings.
Measure the text a reader receives separately from the space needed for
reconstruction. The 8192-token example and the synthetic target below
apply to this experiment only. No new warning threshold or CI ceiling
was adopted.

## Effects

### Supplied study

Recomputing the supplied aggregates for 19 projects and 366 fragments
gave 603608 installed bytes and 586164 reader bytes. The corresponding
`o200k_base` counts were 126834 and 120301. Removing marker pairs saved
6419 tokens. Removing the ignore directives saved another 114. That is
5.15% of the installed text when the reader consumes it literally.

With 32768 bytes available per file, 12 installed files and 13 reader
copies fit. Complete bodies rose from 341 to 347. This simulation gives
each file the entire allowance. A client reading several files can spend
part of its allowance before opening the next one.

The reported marginal cost of a pair ranged from 14 to 23 tokens.
The short heading `## Shared instructions` with a final LF took four
tokens. Its pair added 18 of the 22 installed tokens, or 81.82%.
The same marker ID appeared in 18 projects. Only 12 bodies also matched
the example's byte length. Length and ID alone cannot establish equality.

The prototype passed 17 tests. Both export modes restored the Pray
control and the demo byte for byte in four checks. The 40 reported
restorations could not be replayed without the other snapshots.

### Local control and stress cases

The working tree based on `4c9bf5e` matched the study's Pray control.
On the 24-fragment file, the 32768-byte prefix contained 16 complete
bodies in both views. The reader copy still exceeded the limit by
7445 bytes. The prototype's 40213-byte reader and 10014-byte restoration
map together required 50227 bytes.

At 8192 tokens both encodings initially fit 20 bodies, cut one short and
excluded three. The reader fit all 24 with `o200k_base` and cut the last
one short with `cl100k_base`. Removing comment whitespace alone saved
96 bytes and zero tokens in both encodings.

The primary measure in all 15 trials was the whole file's `o200k_base`
token count. The control target was 8192. The separate stress target
was 1464, the body-only cost of 366 synthetic headings. Only the reader
met both. It retained every passage and removed the preamble directive
and paired markers. Stop here. Shorter comments missed the control
target, and position-based identifiers would change when passages move.
The experiment established no improvement in model behavior.

### Reproduction

Use the Rust build and a Python 3.13 environment with `tiktoken` 0.14.0
and cached vocabularies. Keep the layout report private.

```sh
umask 077
target/debug/pray analyze --budget 32768b > layout.json
python3.13 -B usr/scripts/prayer-corpus/marker_study.py layout.json AGENTS.md --budget-tokens 8192
python3.13 -B usr/scripts/prayer-corpus/marker_study.py layout.json AGENTS.md --samples 3
```

For the synthetic loads of 1, 10 and 366, start with the ignore directive
and LF. For each zero-based index i, format `(i * 2654435761) % 2**32`
as eight lowercase hexadecimal digits. Wrap the same 23-byte heading in
two standard marker lines with that ID and LF endings. Append the next
pair immediately. The one-heading calibration gave 101 installed bytes
and four reader tokens. These fixtures differ from the 19-project sample.

### Trial samples

The local macOS arm64 run started at 2026-12-26T15:59:44.775438Z and ended at
2026-12-26T15:59:45.061054Z. One warmup preceded three samples per load.
The probe alternated load order between repeats and restored the input
bytes after each projection. Network transfers were outside the local
probe. RSS covers the process lifetime, including the tokenizer.

Trial 0 is the baseline. Each trial names its parent variant. The byte
and token counts agreed across all three samples. Commas separate
individual resource readings in run order. The 24-fragment control
comes first, followed by the synthetic stress case and smaller loads.

```text
trial fragments variant parent bytes o200k cl100k wall_us cpu_us peak_rss_bytes
0 24 installed - 41349 8607 8630 2702,2682,2694 2702,2674,2695 137183232,137183232,137183232
1 24 left installed 41301 8607 8630 2691,2873,2714 2693,2874,2707 137183232,137183232,137183232
2 24 right installed 41301 8607 8630 2790,2816,2716 2791,2816,2717 137199616,137199616,137199616
3 24 tight left 41253 8607 8630 2565,2626,2634 2566,2627,2622 137199616,137216000,137216000
4 24 joined tight 41205 8575 8596 2716,2715,2639 2717,2716,2639 137216000,137216000,137216000
5 24 short tight 41109 8607 8630 2644,2752,2990 2645,2754,2952 137216000,137216000,137281536
6 24 prefix short 41061 8555 8578 2772,2710,2566 2773,2710,2566 137281536,137281536,137281536
7 24 id prefix 41013 8525 8548 2554,2611,2635 2554,2611,2633 137281536,137297920,137297920
8 24 decimal32 installed 41435 8565 8588 2796,2823,2666 2792,2824,2666 137297920,137297920,137297920
9 24 decimal decimal32 41339 8565 8588 2828,2665,2824 2829,2665,2818 137297920,137428992,137428992
10 24 ordinal decimal 40947 8431 8454 2815,3017,2746 2815,3013,2744 137428992,137428992,137428992
11 24 short_ordinal ordinal 40803 8431 8454 2778,2813,2645 2779,2815,2646 137428992,137428992,137428992
12 24 joined_ordinal short_ordinal 40755 8383 8406 2723,2783,2803 2724,2783,2795 137428992,137428992,137445376
13 24 bare_ordinal joined_ordinal 40707 8335 8358 2823,2909,2731 2816,2905,2731 137445376,137461760,137461760
14 24 pairs_removed installed 40245 8191 8214 2668,2711,2631 2661,2702,2632 137461760,137461760,137461760
15 24 reader pairs_removed 40213 8185 8208 2709,2663,2534 2695,2665,2534 137461760,137461760,137461760
0 366 installed - 25286 7787 7777 2978,2921,2946 2979,2922,2919 137150464,137150464,137150464
1 366 left installed 24554 7787 7777 2977,2922,2947 2978,2922,2947 137183232,137183232,137183232
2 366 right installed 24554 7787 7777 2845,2865,2870 2845,2865,2870 137199616,137199616,137199616
3 366 tight left 23822 7787 7777 2878,2803,2940 2878,2804,2941 137216000,137216000,137216000
4 366 joined tight 23090 7241 7227 2736,2762,2745 2736,2739,2745 137216000,137216000,137216000
5 366 short tight 21626 7787 7777 2860,2842,2868 2860,2843,2867 137216000,137216000,137281536
6 366 prefix short 20894 7035 7027 2633,2598,2663 2634,2599,2664 137281536,137281536,137281536
7 366 id prefix 20162 6501 6493 2549,2540,2536 2550,2536,2536 137297920,137297920,137297920
8 366 decimal32 installed 26560 7157 7157 3090,2816,2952 3072,2817,2953 137297920,137297920,137297920
9 366 decimal decimal32 25096 7157 7157 2924,2921,3041 2924,2903,3008 137297920,137297920,137428992
10 366 ordinal decimal 19946 5131 5131 2334,2379,2276 2335,2360,2277 137428992,137428992,137428992
11 366 short_ordinal ordinal 17750 5131 5131 2339,2232,2262 2315,2234,2263 137428992,137428992,137428992
12 366 joined_ordinal short_ordinal 17018 4399 4399 1961,2055,1904 1962,2030,1895 137428992,137428992,137445376
13 366 bare_ordinal joined_ordinal 16286 3667 3667 1837,1849,1828 1838,1831,1828 137461760,137461760,137461760
14 366 pairs_removed installed 8450 1471 1471 909,942,907 910,938,907 137461760,137461760,137461760
15 366 reader pairs_removed 8418 1464 1464 918,900,922 908,902,922 137461760,137461760,137461760
0 1 installed - 101 25 25 14,13,13 14,14,13 136888320,136888320,136888320
1 1 left installed 99 25 25 19,14,13 20,13,14 137183232,137183232,137183232
2 1 right installed 99 25 25 20,14,12 22,15,14 137183232,137199616,137199616
3 1 tight left 97 25 25 16,16,13 16,16,14 137199616,137216000,137216000
4 1 joined tight 95 23 23 18,14,13 17,14,13 137216000,137216000,137216000
5 1 short tight 91 25 25 18,32,17 17,29,18 137216000,137216000,137216000
6 1 prefix short 89 23 23 16,12,11 16,12,13 137281536,137281536,137281536
7 1 id prefix 87 21 21 14,12,11 14,13,11 137281536,137297920,137297920
8 1 decimal32 installed 101 25 25 19,13,13 19,15,13 137297920,137297920,137297920
9 1 decimal decimal32 97 25 25 18,13,12 19,13,13 137297920,137428992,137428992
10 1 ordinal decimal 83 21 21 19,14,12 20,15,13 137428992,137428992,137428992
11 1 short_ordinal ordinal 77 21 21 16,13,12 16,13,12 137428992,137428992,137428992
12 1 joined_ordinal short_ordinal 75 19 19 15,11,11 16,12,12 137428992,137428992,137428992
13 1 bare_ordinal joined_ordinal 73 17 17 19,13,11 21,13,12 137445376,137461760,137461760
14 1 pairs_removed installed 55 11 11 13,9,8 13,9,8 137461760,137461760,137461760
15 1 reader pairs_removed 23 4 4 12,6,5 12,6,6 137461760,137461760,137461760
0 10 installed - 722 211 213 91,88,96 92,90,97 136904704,136904704,136904704
1 10 left installed 702 211 213 93,93,87 94,93,87 137183232,137183232,137183232
2 10 right installed 702 211 213 93,90,84 94,90,85 137183232,137199616,137199616
3 10 tight left 682 211 213 90,96,83 91,97,82 137199616,137216000,137216000
4 10 joined tight 662 195 197 84,88,82 85,89,83 137216000,137216000,137216000
5 10 short tight 622 211 213 87,86,90 89,86,90 137216000,137216000,137216000
6 10 prefix short 602 191 193 80,80,76 84,80,77 137281536,137281536,137281536
7 10 id prefix 582 175 177 80,77,74 80,78,74 137281536,137297920,137297920
8 10 decimal32 installed 756 203 203 98,89,85 98,89,85 137297920,137297920,137297920
9 10 decimal decimal32 716 203 203 93,84,76 94,85,77 137297920,137428992,137428992
10 10 ordinal decimal 544 147 147 74,80,70 75,81,71 137428992,137428992,137428992
11 10 short_ordinal ordinal 484 147 147 72,73,69 73,74,70 137428992,137428992,137428992
12 10 joined_ordinal short_ordinal 464 127 127 63,63,59 64,63,59 137428992,137428992,137428992
13 10 bare_ordinal joined_ordinal 444 107 107 62,69,58 61,69,58 137445376,137461760,137461760
14 10 pairs_removed installed 262 47 47 34,36,32 34,36,32 137461760,137461760,137461760
15 10 reader pairs_removed 230 40 40 31,33,29 32,34,30 137461760,137461760,137461760
```

## Next

- Keep reader copies separate from write targets. The [snapshot study](../reviews/20261226163659_fragment-shadow-snapshots.md)
  found two different edit locations with identical markerless bytes.
  Track [missing boundaries](20261226163803_missing-fragment-boundaries.md)
  separately from reader budgets.
- The [reader layout review](../reviews/20261226162449_fragment-marking-and-reader-layouts.md) reproduced
  list and paragraph changes in Markdown. Check what each actual client
  loads, including separators and any files that precede this one.
- Keep any future layout choice specific to the destination and reader.
  Separate file hints, selected pairs and exact-byte indexes. Require
  an explicit format contract and cross-client refusal tests before
  adding a new installed dialect. Keep arbitrary delimiter templates
  outside the current grammar.
- Before offering a native export, define how to verify ownership against
  the lock, reject stale input, preserve Markdown structure and restore
  the original bytes. Keep edited and moved passages visible for review.
- For the control's remaining byte overrun, review which instructions
  belong at the root and which can move to narrower scopes. Measure
  complete bodies again after any change.

## Source

- [Review and compatibility measurements](../reviews/20261226161145_pray-2-client-portability.md)
- [Engineering changes](../changelogs/20261226161109_manifest-portability-and-fragment-layout.md)
- [Layout and token probe instructions](../text-analysis.md#measure-fragment-boundaries-and-reader-budgets)
- [Probe and variant definitions](../../usr/scripts/prayer-corpus/marker_study.py) and [round-trip tests](../../usr/scripts/prayer-corpus/marker_study_test.py)
- [Marker contract](../../rfcs/0030-render-markers-ownership.md) and [workspace analysis](../../rfcs/0128-text-analysis.md)
