# Pray 2 client portability review

The review covered the Rust, Ruby and Node CLIs in the working tree based
on `4c9bf5e`. It followed local manifests through installation, lock reuse,
verification and rendering. Hosted registries and model behavior were
outside the review.

## Participants

Andrei Makarov

## Decisions

Compare every writer with every reader using the same project bytes.
Check the manifest hash separately from rendered output. Treat a frozen
install that rewrites either the lock or destination as a failure.

## Effects

### Findings in priority order

1. High impact, reproduced. With a local package and a local instruction,
   all nine writer and reader combinations worked. Adding
   `publish "prayers", path: "prayers"` reduced this to three. Every writer
   rendered the same bytes. An empty package list and inconsistent field
   order produced different manifest hashes. After the fix both cases
   passed nine of nine. The originally reported hash prefixes differed
   from the local reproduction.
2. High impact, reproduced. The next comparison exposed another field
   order difference in Ruby. Cross-client frozen installs failed for
   filtered folders. After the fix every reader accepted every writer's
   lock for both `only` and `except`.
3. Medium impact, reproduced. All three starters used deprecated syntax.
   The command tests now cover default and named targets, installation
   without deprecation warnings, refusal to replace an existing Prayfile
   and rejection of `../outside` before writing.
4. Medium impact, contract ambiguity. Appending local text after the final
   marker passed `verify --strict`, `drift`, `render --check` and frozen
   offline installation in every client. A normal install preserved the
   text and lock. The RFC clarification requires no change in behavior.
5. Medium impact, reproduced. Lexical counts could not locate a partial
   fragment. Both Rust layout tests failed before implementation. A second
   pass caught an ignore directive missed after a local line moved it.
   The final tests covered UTF-8 byte boundaries, CRLF, a missing final
   newline, changed bodies, moved markers and invalid inputs.

The supplied migration summary covered 19 projects and 520 package records.
It reported one successful frozen installation before migration and
19 Rust, 18 Ruby and 18 Node successes after it. Seven projects changed
passage order. The original checkouts were unavailable for replay. The
local nine-way comparisons establish interoperability only for the tested
fixtures. They do not establish preservation of every historical lock.

### Regression checks

Run from the workspace root after building all three clients.

```sh
cargo build -p pray-cli --quiet
npm run build --prefix npmjs/pray-cli
ruby usr/scripts/lock-matrix.rb input-leaves starter publisher mixed compose-fragment analysis analysis-edge
cargo test -p pray-cli --test marker_layout
cargo test -p pray-core --test rfc_ids
python3.13 -B -m unittest discover -s usr/scripts/prayer-corpus -p marker_study_test.py
```

The matrix passed all 21 client and scenario combinations. The focused
Rust runs passed two layout tests and five RFC checks. Three research
probe tests passed.

```sh
cargo test
(cd rubygems/pray-cli && bundle exec rspec)
npm test --prefix npmjs/pray-core
npm test --prefix npmjs/pray-cli
cargo fmt --check
cargo clippy
(cd rubygems/pray-cli && bundle exec rubocop --cache false lib/pray/manifest_json.rb lib/pray/cli/commands/init.rb)
(cd npmjs/pray-cli && node_modules/.bin/biome check src/cli/commands/init.ts)
(cd npmjs/pray-core && node_modules/.bin/biome check src/manifest/types.ts)
make loc-check
git diff --check
```

The initial sandbox denied local HTTP listeners. With local listeners
available, 813 Rust tests, 595 Ruby examples, 325 Node core tests and
110 Node CLI tests passed. Formatting and lint checks passed.
`make loc-check` reported 241 warnings and no failures.

### Compatibility measurements

Two local runs on macOS arm64 used the legacy fixture, five warmups,
50 iterations and three samples per combination. Both passed the
existing ceilings. This probe measures package operations separately
from the fragment experiment. No registry traffic or shipment was measured.

```sh
ruby scripts/pressure-bench.rb --self-test
PRAY_BENCH_PACKAGES=1 PRAY_BENCH_ITERATIONS=10 PRAY_BENCH_WARMUP=2 ruby rubygems/pray-cli/benchmarks/compat_bench.rb
PRAY_PRESSURE_SAMPLES=3 make pressure-bench PRESSURE_ARGS='--gate --json'
```

The calibration distinguished parse, resolve, render and lock p95 values
of 9.5, 100584.04, 20 and 4714.04 microseconds. The direct Ruby probe
reported 45.04, 239.46, 9.12 and 21.25 microseconds respectively, with
3.72 ms elapsed and 3.54 ms CPU.

### Compatibility samples

Run 1 lasted from 2026-12-26T15:50:57Z to 2026-12-26T15:51:08Z.
Run 2 lasted from 2026-12-26T16:02:09Z to 2026-12-26T16:02:20Z.
For 1, 10 and 100 packages respectively, input sizes were 278, 2573
and 25523 bytes. Output sizes were 48, 489 and 4899 bytes. Each row
is a single sample. RSS covers the entire process. The last four
fields are stage p95 values in microseconds.

```text
run client packages wall_ms cpu_ms peak_rss_bytes parse resolve render lock
1 rust 1 4.89 4.89 4341760 3.92 83.33 0.96 4.75
1 rust 1 4.6 4.6 4259840 4.42 78.58 1.08 4.54
1 rust 1 5.07 5.07 4243456 4.17 92.92 1.08 4.83
1 ruby 1 18.46 18.45 34127872 26.38 319.12 7.67 21.5
1 ruby 1 18.81 18.75 33800192 27.58 387.33 6.42 23.71
1 ruby 1 20.59 20.57 34029568 37.25 413.29 73.12 117.88
1 npm 1 17.93 26.04 71041024 55.5 386.46 24.08 29.29
1 npm 1 17.76 25.42 71254016 63.04 380.58 29.46 28.33
1 npm 1 17.24 25.04 71008256 63.92 395.42 21.5 30.13
1 rust 10 35.55 35.54 4554752 13.58 630.25 6.29 24.38
1 rust 10 34.63 34.61 4751360 14.17 621.46 6.0 23.0
1 rust 10 36.56 36.54 4554752 15.83 865.92 6.25 23.17
1 ruby 10 114.36 114.24 34783232 844.54 2117.92 116.71 123.04
1 ruby 10 108.8 108.73 34799616 716.75 1938.38 89.92 173.75
1 ruby 10 108.38 108.33 34439168 741.04 1839.17 93.62 124.38
1 npm 10 75.54 115.35 85868544 127.75 1412.92 40.58 95.88
1 npm 10 73.81 113.31 86245376 150.67 1495.0 37.67 97.29
1 npm 10 77.41 118.48 85737472 128.29 1451.0 43.17 100.92
1 rust 100 349.82 349.42 7471104 122.62 6566.21 61.71 247.75
1 rust 100 339.34 339.24 7323648 119.58 7302.38 58.83 255.33
1 rust 100 370.21 369.88 7421952 127.17 6816.54 80.88 276.42
1 ruby 100 1040.82 1039.64 38993920 1538.67 18078.79 594.88 1118.88
1 ruby 100 1071.77 1068.67 39436288 1633.29 19639.33 548.0 975.5
1 ruby 100 1338.21 1270.4 39649280 1797.42 32581.0 999.5 2912.08
1 npm 100 547.69 785.76 109789184 512.46 9897.25 223.33 834.58
1 npm 100 551.06 787.67 109953024 603.67 10252.21 237.83 892.96
1 npm 100 708.56 957.54 112263168 569.79 15262.88 282.79 693.38
2 rust 1 8.45 8.42 4341760 5.5 238.58 3.17 4.92
2 rust 1 4.5 4.5 4325376 6.75 80.38 2.17 3.42
2 rust 1 4.55 4.54 4358144 4.5 82.46 1.92 4.46
2 ruby 1 17.12 17.09 33914880 25.75 381.21 5.96 23.04
2 ruby 1 17.44 17.43 34013184 32.33 292.83 6.21 23.75
2 ruby 1 18.15 18.12 33996800 33.04 345.79 10.21 21.12
2 npm 1 16.16 23.52 70811648 65.13 331.0 22.5 27.42
2 npm 1 16.35 23.51 70893568 56.67 323.75 24.33 25.83
2 npm 1 16.52 23.85 70991872 53.96 315.46 20.5 27.38
2 rust 10 36.06 36.05 4833280 16.58 655.21 6.29 24.33
2 rust 10 34.17 34.13 4767744 15.83 602.92 7.54 28.54
2 rust 10 35.9 35.89 4767744 14.75 706.29 6.17 23.04
2 ruby 10 110.02 109.81 34357248 720.21 1894.54 95.0 135.12
2 ruby 10 110.84 110.72 35209216 220.29 2149.83 85.5 245.67
2 ruby 10 106.28 106.2 34340864 682.08 1812.62 89.54 125.96
2 npm 10 80.96 122.95 86081536 143.25 1506.13 53.92 111.54
2 npm 10 75.04 113.14 85475328 131.71 1583.67 48.25 98.5
2 npm 10 74.71 113.32 85950464 125.0 1488.54 42.54 97.54
2 rust 100 338.14 337.93 7634944 121.29 6829.04 57.25 225.62
2 rust 100 338.01 337.82 7684096 120.12 6943.62 67.25 230.54
2 rust 100 341.56 341.03 7569408 122.25 7495.12 68.12 248.5
2 ruby 100 1050.78 1050.17 40304640 1565.21 18809.29 527.71 993.71
2 ruby 100 1017.75 1017.1 37371904 1530.54 17588.79 743.29 948.62
2 ruby 100 974.86 973.06 37732352 1418.88 17108.58 538.58 944.79
2 npm 100 541.07 778.93 109985792 543.17 9719.46 243.79 828.75
2 npm 100 553.43 791.33 110592000 514.96 9941.79 231.63 773.92
2 npm 100 517.14 749.51 111755264 545.17 9163.71 244.46 664.71
```

## Source

- [Engineering changes](../changelogs/20261226161109_manifest-portability-and-fragment-layout.md)
- [Fragment reader budgets](../issues/20261226161154_fragment-reader-budgets.md)
- [Client matrix](../../usr/scripts/lock-matrix.rb), [starter and publisher checks](../../usr/scripts/starter-matrix.rb) and [folder filters](../../usr/scripts/input-leaves.rb)
- [Layout regressions](../../crates/pray-cli/tests/marker_layout.rs)
- [Compatibility ceilings](../../scripts/pressure-ceilings.json)
