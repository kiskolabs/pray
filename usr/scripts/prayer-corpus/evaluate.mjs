import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { parseLabels, splitters } from "./segmentation.mjs";
import { classify } from "./similarity.mjs";

function read(name) {
  const url = new URL(`../../../testdata/shared/analysis/multilingual/${name}.json`, import.meta.url);
  return JSON.parse(readFileSync(url, "utf8"));
}

function tally(reference, predicted) {
  const gold = new Set(reference.map((item) => JSON.stringify(item)));
  const result = new Set(predicted.map((item) => JSON.stringify(item)));
  const tp = [...result].filter((item) => gold.has(item)).length;
  return { tp, fp: result.size - tp, fn: gold.size - tp };
}

function summarize(rows) {
  const sum = (key) => rows.reduce((total, row) => total + row[key], 0);
  const tp = sum("tp"),
    fp = sum("fp"),
    fn = sum("fn");
  const ratio = (a, b) => (b ? Number((a / b).toFixed(4)) : null);
  return {
    tp,
    fp,
    fn,
    precision: ratio(tp, tp + fp),
    recall: ratio(tp, tp + fn),
    f1: ratio(2 * tp, 2 * tp + fp + fn),
  };
}

function segmentation(corpus) {
  return Object.fromEntries(
    Object.entries(splitters).map(([name, split]) => {
      const rows = [];
      for (const [locale, cases] of Object.entries(corpus)) {
        for (const [index, lines] of cases.entries()) {
          const gold = parseLabels(lines);
          const result = split(gold.text, locale);
          rows.push({
            locale,
            index,
            words: tally(gold.words, result.words),
            breaks: tally(gold.breaks, result.breaks),
          });
        }
      }
      const report = (items) => ({
        words: summarize(items.map((r) => r.words)),
        breaks: summarize(items.map((r) => r.breaks)),
        exact: items.filter((r) => !r.words.fp && !r.words.fn && !r.breaks.fp && !r.breaks.fn).length,
      });
      return [name, { all: report(rows), byLanguage: byLanguage(rows, report), rows }];
    }),
  );
}

function byLanguage(rows, report) {
  return Object.fromEntries(
    [...new Set(rows.map((r) => r.locale))].map((locale) => [
      locale,
      report(rows.filter((r) => r.locale === locale)),
    ]),
  );
}

function comparisons(corpus, parallel) {
  const rows = [];
  const labels = ["equivalent", "conflict", "extension", "unrelated"];
  for (const [locale, cases] of Object.entries(corpus)) {
    for (const [index, item] of cases.entries()) {
      assert.equal(item.length, parallel ? 4 : 3);
      const pairs = parallel
        ? [...item.slice(1), cases[(index + 1) % cases.length][0]].map((b, i) => [labels[i], item[0], b])
        : [item];
      for (const [label, a, b] of pairs) {
        assert.ok(labels.includes(label) && a && b && a !== b);
        rows.push({ locale, index, label, matches: classify(a, b, locale) });
      }
    }
  }
  function report(items) {
    return Object.fromEntries(
      Object.keys(items[0].matches).map((name) => {
        const found = items.filter((r) => r.matches[name]);
        const counts = Object.fromEntries(
          labels.map((key) => [key, found.filter((r) => r.label === key).length]),
        );
        const score = (targets) => {
          const ids = (rows) => rows.map(({ locale, index, label }) => [locale, index, label]);
          return summarize([tally(ids(items.filter((r) => targets.includes(r.label))), ids(found))]);
        };
        return [
          name,
          { counts, equivalence: score(["equivalent"]), overlap: score(["equivalent", "extension"]) },
        ];
      }),
    );
  }
  return { all: report(rows), byLanguage: byLanguage(rows, report), rows };
}

const boundaries = read("boundaries"),
  pairs = read("pairs"),
  challenge = read("challenge");
const locales = Object.keys(boundaries);
assert.ok(locales.length > 1);
for (const locale of locales) {
  assert.ok(boundaries[locale].length > 0 && pairs[locale].length > 1);
  assert.deepEqual(
    new Set(challenge[locale].map((row) => row[0])),
    new Set(["equivalent", "conflict", "extension", "unrelated"]),
  );
}
for (const corpus of [pairs, challenge])
  assert.deepEqual(Object.keys(corpus).sort(), [...locales].sort());
assert.deepEqual(Intl.Segmenter.supportedLocalesOf(locales), locales);
const reference = [
  [0, 1],
  [2, 4],
];
const prediction = [
  [0, 1],
  [2, 5],
];
assert.deepEqual(tally(reference, prediction), { tp: 1, fp: 1, fn: 1 });
assert.equal(summarize([{ tp: 2, fp: 2, fn: 0 }]).f1, 0.6667);
assert.equal(
  classify("Apply the patch after review.", "Apply the patch after review.", "en").literal,
  true,
);
assert.equal(classify("Run tests if n < limit.", "Run tests if n > limit.", "en").guarded, false);
assert.equal(classify("Wait for a complete build.", "Wait for a complete build!", "en").guarded, true);
assert.equal(
  classify("Use count != limit for validation.", "Use count = limit for validation.", "en").guarded,
  false,
);
console.log(
  JSON.stringify({
    node: process.version,
    icu: process.versions.icu,
    locales,
    segmentation: segmentation(boundaries),
    parallel: comparisons(pairs, true),
    challenge: comparisons(challenge, false),
  }),
);
