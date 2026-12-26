# Fragment marking and reader layouts

## Participants

Andrei Makarov

## Decisions

Keep installed pairs for editable compositions. Evaluate alternative
layouts as derived views with no authority to adopt or rewrite a target.
A file hint can explain how to refresh the text. A range index can locate
passages. Neither authenticates the source.

## Effects

### What the workflow tests established

- All three CLIs wrapped a listed local input in two markers on a fresh
  `AGENTS.md` with `header: false`. A separate installation with the
  default banner retained it after switching to `header: false`. Existing
  text before a shared pair can survive reconciliation.
- Moving a pair by inserting a local line gave strict verification exit
  6. Installation preserved the line. An edited body or duplicate pair
  gave strict verification exit 6 and installation exit 5.
- Both `markers: false` and `markers: :hash` failed with exit 2. Composing
  into `.txt` or `.json` failed with exit 5. Keep those restrictions explicit
  in examples. RFC 0031 and RFC 0108 now distinguish project text, local
  source files and the managed copies of those files.
- With Commonmarker 2.10.1, removing the comments between adjacent
  paragraphs or bullet lists merged two blocks into one. A blank line
  preserved separate paragraphs but still merged the lists. An empty
  HTML comment preserved both separations in these examples. An example
  inside a fenced code block exposed the literal marker. Heading and
  blank-line paragraph controls retained their structure.

### What changes the result

The 24-fragment control still fit only 16 complete bodies at 32768
bytes in all 22 configurations. At 8192 tokens, count the whole file
and the complete bodies separately. In particular, `footer` gave all
24 bodies to the o200k reader but lost part of the index. The cl100k
reader cut the last body short.

The initial visible guide took the control to 8173 and 8197 tokens.
After shortening the instructions, the same three trials measured
8165 and 8188. This retains an editing action, the manifest, the
refresh command and the lock locator. The smaller margin is four tokens.
A single selected pair and a short file hint fit with two tokens left.
Do not assume either copy fits after a change to the body or client.

For the supplied 366 fragments, the median pair cost was 18 tokens.
Using each body's token positions and the marginal cost of removing
its pair, all 243 bodies of at least 200 tokens stayed below a 10%
share. All 146 bodies of at least 400 tokens stayed below 5%. Both
encodings gave those counts. The observed range of 14 to 23 tokens per
pair does not bound future inputs. The 200 and 400 figures are review
cues. A short independently selected rule can justify its own pair.

### Representation trade-offs

- `installed` preserves the snapshot. `pairs` removes just the directive.
  `select` keeps the exact pair around each chosen body. A copied ID
  needs its original destination and lock to recover attribution.
- `end` uses one ID and a shared close. Dropping the ID from the close
  prevents an independent ID comparison. `start` cannot distinguish
  trailing local text. `counted` adds a byte length that becomes stale
  after editing or newline conversion.
- `hash` and `slash` try line comments. The former created a heading and
  the latter visible text in Markdown. Both require a compatible host
  grammar. `separator` preserves an HTML boundary without identifying it.
- `index` records ID, start and length in a leading comment. `delta` uses
  the byte gap from the previous end. `footer` moves the delta directory
  to the end. Ranges refer to the unmarked UTF-8 payload. Tests recovered
  every indexed body, including an empty one, and refused duplicate IDs,
  truncation, moved text and same-length edits against a prior digest.
  Reading a digest from the same untrusted copy proves no provenance.
- `layout` keeps gaps and lengths only. Recovering identities needs the
  original order from a matching external snapshot. `source`, `count`
  and `notice` carry a lock filename, a lock filename with a body count,
  or a generator notice. None records the individual ranges.
- `reader` removes the directive and pairs. The separate short-banner
  trial replaces the exact visible stock introduction as well. Keep
  these savings separate from the cost of the markers themselves.

### Measurements

The working tree based on `4c9bf5e` ran locally on macOS arm64 with Python
3.13 and tiktoken 0.14.0. The final run lasted from 16:24:49 to 16:24:50
UTC on 2026-12-26. One warmup preceded three measured samples per case.
Load order alternated. Tokenization used the entire copy. No network
transfer was needed. RSS covers the process lifetime including both
encoders. Timing includes projection and validation. No stage speed or
model quality conclusion follows from these samples.

Use the [original fixture recipe](../issues/20261226161154_fragment-reader-budgets.md#reproduction)
for the 1, 10 and 366 heading loads. The 24-fragment repository control is
a separate workload. The one-heading calibration gave 101 installed bytes
and four reader tokens. The control reproduced 8607 installed o200k tokens.
For `select`, retain the first physical ID. The short-banner option applies
only to the control.

The primary measure was whole-file o200k tokens. Use 8192 for the
control and 1472 for the stress case, allowing eight metadata tokens
above its 1464 body tokens. The latter is a design experiment. Source,
count, notice and reader met both limits. Stop after the filename and
count fit. More compression cannot supply trustworthy body attribution
from a filename. No production ceiling or grammar changed.

### Checks

```sh
ruby usr/scripts/lock-matrix.rb mixed
ruby usr/scripts/lock-matrix.rb inspect
cargo test -p pray-core --test compose_file
python3.13 -B -m unittest discover -s usr/scripts/prayer-corpus -p '*_test.py'
ruby scripts/pressure-bench.rb --self-test
PRAY_PRESSURE_SAMPLES=3 make pressure-bench PRESSURE_ARGS='--gate --json'
```

All three mixed-ownership checks, the offline lookup, ten Rust tests
and 17 Python tests passed. The separate compatibility gate passed
at 1, 10 and 100 packages across Rust, Ruby and Node.

To reproduce the control, use a private directory and the Python
environment above. The probe emits metrics by default.

```sh
work=$(mktemp -d)
target/debug/pray analyze --budget 32768b > "$work/layout.json"
probe=usr/scripts/prayer-corpus/profile_study.py
id=$(jq -r '.documents[] | select(.path=="AGENTS.md") | .fragments[0].id' "$work/layout.json")
python3 "$probe" "$work/layout.json" AGENTS.md --keep "$id" --budget-bytes 32768 --budget-tokens 8192
python3 "$probe" "$work/layout.json" AGENTS.md --keep "$id" --budget-bytes 32768 --budget-tokens 8192 --short-banner
```

### Raw readings

The first five numeric fields describe the fixture and its output.
The remaining fields contain three samples each. Byte and token counts
agreed across repetitions. A short flag of 1 replaces the stock banner.

```text
profile fragments short bytes o200k cl100k wall_us cpu_us peak_rss_bytes
installed 24 0 41349 8607 8630 3360,3083,2972 3332,3083,2973 133496832,133496832,133496832
pairs 24 0 41317 8601 8624 3422,3642,3326 3381,3625,3318 133529600,133529600,133545984
end 24 0 41125 8489 8512 3317,3229,4145 3317,3230,4139 133595136,133890048,133906432
separator 24 0 40645 8281 8304 3253,3368,2936 3253,3369,2937 133939200,133939200,133939200
hash 24 0 40789 8489 8512 2658,4977,3206 2659,4977,3206 133939200,133939200,133939200
slash 24 0 40837 8469 8512 3312,2977,2816 3312,2977,2816 133939200,133939200,133939200
start 24 0 40765 8393 8416 2925,2854,2794 2926,2855,2795 133955584,133955584,133971968
counted 24 0 40878 8458 8481 3109,3113,2795 3110,3113,2795 133971968,133971968,133971968
index 24 0 40702 8456 8479 2811,2975,2865 2811,2975,2865 134070272,134070272,134070272
delta 24 0 40614 8434 8457 2913,3002,2826 2913,3003,2827 134103040,134103040,134103040
footer 24 0 40616 8434 8457 2846,2747,2856 2846,2748,2856 134103040,134103040,134103040
layout 24 0 40399 8303 8326 2803,2859,2718 2783,2860,2720 134135808,134135808,134135808
source 24 0 40236 8189 8213 2743,3147,3017 2743,3138,3012 134152192,134152192,134152192
count 24 0 40239 8191 8215 2848,2944,2715 2848,2924,2716 134152192,134152192,134152192
notice 24 0 40240 8189 8212 2646,2708,2691 2647,2709,2691 134152192,134152192,134152192
reader 24 0 40213 8185 8208 2573,2643,2685 2561,2644,2685 134152192,134152192,134152192
select 24 0 40259 8203 8226 2670,2687,2571 2666,2683,2572 134152192,134152192,134152192
source 24 1 40067 8148 8172 2632,2623,2601 2633,2623,2602 134152192,134152192,134152192
notice 24 1 40071 8148 8171 2627,2654,2620 2627,2654,2621 134152192,134152192,134152192
count 24 1 40070 8150 8174 2606,2628,2588 2606,2629,2587 134152192,134152192,134152192
guide 24 1 40126 8165 8188 2649,2585,2503 2650,2581,2503 134152192,134152192,134152192
select 24 1 40113 8166 8190 2709,2635,2602 2709,2636,2603 134152192,134152192,134152192
installed 366 0 25286 7787 7777 3006,3213,3511 3007,3213,3507 133496832,133496832,133496832
pairs 366 0 25254 7780 7770 3457,3232,3381 3456,3233,3381 133529600,133529600,133545984
end 366 0 22326 6086 6081 3381,3199,3949 3360,3188,3950 133595136,133595136,133906432
separator 366 0 15006 2928 2928 1955,1953,1924 1956,1954,1919 133939200,133939200,133939200
hash 366 0 17202 6086 6081 4065,3143,3110 4059,3140,3111 133939200,133939200,133939200
slash 366 0 17934 6086 6081 3065,2954,2987 3066,2955,2983 133939200,133939200,133939200
start 366 0 16836 4622 4617 2362,2386,2385 2363,2386,2385 133955584,133955584,133971968
counted 366 0 17934 5354 5349 2783,2720,2739 2784,2720,2740 133971968,133971968,133971968
index 366 0 14612 5273 5270 2930,2942,2982 2930,2943,2979 134070272,134070272,134070272
delta 366 0 13564 4952 4949 2788,2753,2788 2788,2754,2788 134103040,134103040,134103040
footer 366 0 13566 4951 4948 2785,2760,2827 2785,2746,2828 134103040,134103040,134103040
layout 366 0 10271 2934 2934 1779,1771,1888 1779,1772,1888 134135808,134135808,134135808
source 366 0 8441 1469 1470 1360,1382,1434 1360,1372,1431 134152192,134152192,134152192
count 366 0 8445 1471 1472 1337,1319,1338 1337,1319,1339 134152192,134152192,134152192
notice 366 0 8445 1469 1469 1349,1216,1355 1334,1218,1355 134152192,134152192,134152192
reader 366 0 8418 1464 1464 1220,1214,1291 1221,1214,1291 134152192,134152192,134152192
select 366 0 8464 1478 1478 1219,1266,1312 1220,1264,1313 134152192,134152192,134152192
installed 10 0 722 211 213 100,105,91 100,105,92 133332992,133496832,133496832
pairs 10 0 690 204 206 101,128,113 101,130,114 133529600,133529600,133529600
end 10 0 610 162 163 117,99,84 118,100,85 133595136,133890048,133906432
separator 10 0 410 80 80 69,83,64 70,83,66 133939200,133939200,133939200
hash 10 0 470 162 163 86,146,101 87,146,102 133939200,133939200,133939200
slash 10 0 490 162 163 110,95,89 110,96,89 133939200,133939200,133939200
start 10 0 460 122 123 80,79,86 80,80,87 133955584,133955584,133971968
counted 10 0 490 142 143 86,91,84 86,91,86 133971968,133971968,133971968
index 10 0 406 137 138 98,102,94 99,102,94 134070272,134070272,134070272
delta 10 0 392 138 139 92,100,93 93,100,94 134103040,134103040,134103040
footer 10 0 394 137 138 97,104,95 98,105,95 134103040,134103040,134103040
layout 10 0 303 86 86 68,73,65 69,74,66 134135808,134135808,134135808
source 10 0 253 45 46 49,55,45 51,55,46 134152192,134152192,134152192
count 10 0 256 47 48 60,60,48 62,61,49 134152192,134152192,134152192
notice 10 0 257 45 45 49,54,48 49,54,49 134152192,134152192,134152192
reader 10 0 230 40 40 46,50,45 47,52,46 134152192,134152192,134152192
select 10 0 276 54 54 52,59,48 52,59,50 134152192,134152192,134152192
installed 1 0 101 25 25 22,20,18 22,22,18 133332992,133496832,133496832
pairs 1 0 69 18 18 22,26,20 23,27,21 133529600,133529600,133529600
end 1 0 61 15 15 28,21,17 28,22,17 133595136,133906432,133906432
separator 1 0 41 8 8 20,16,14 21,17,15 133922816,133939200,133939200
hash 1 0 47 15 15 20,26,23 20,26,24 133939200,133939200,133939200
slash 1 0 49 15 15 28,18,16 29,18,17 133939200,133939200,133939200
start 1 0 46 11 11 21,16,18 22,17,19 133955584,133955584,133955584
counted 1 0 49 13 13 18,17,15 20,18,16 133971968,133971968,133971968
index 1 0 59 18 18 27,23,21 28,24,22 134070272,134070272,134070272
delta 1 0 59 19 19 26,24,21 26,24,21 134103040,134103040,134103040
footer 1 0 61 18 18 28,25,21 28,25,22 134103040,134103040,134103040
layout 1 0 51 14 14 19,20,17 20,20,17 134135808,134135808,134135808
source 1 0 46 9 10 16,15,13 17,15,14 134152192,134152192,134152192
count 1 0 48 11 12 19,17,14 20,18,15 134152192,134152192,134152192
notice 1 0 50 9 9 18,16,14 18,17,14 134152192,134152192,134152192
reader 1 0 23 4 4 14,13,12 14,13,12 134152192,134152192,134152192
select 1 0 69 18 18 20,19,16 20,21,16 134152192,134152192,134152192
```

## Next

Track consumer verification, attribution after copying and native export
requirements in the [reader budget issue](../issues/20261226161154_fragment-reader-budgets.md#next).

## Source

- [Usage and selection guide](../fragment-markers.md)
- [Research profiles](../../usr/scripts/prayer-corpus/reader_profiles.py), [probe](../../usr/scripts/prayer-corpus/profile_study.py) and [boundary tests](../../usr/scripts/prayer-corpus/reader_profiles_test.py)
- [Composition checks](../../usr/scripts/starter-matrix.rb) and [destination provenance](../../rfcs/0126-destination-provenance.md)
- [CommonMark HTML blocks](https://spec.commonmark.org/0.31.2/#html-blocks) and [fenced code blocks](https://spec.commonmark.org/0.31.2/#fenced-code-blocks)
