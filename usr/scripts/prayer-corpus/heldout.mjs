import { readFileSync } from "node:fs";
import { overlap, literalDiff } from "./passages.mjs";
import { splitters } from "./segmentation.mjs";

const data = JSON.parse(readFileSync(process.argv[2], "utf8"));
const plan = JSON.parse(readFileSync("testdata/shared/analysis/multilingual/protocol.json", "utf8"));
const policy = plan.passage;
const map = (sets, score) =>
  Object.fromEntries(Object.entries(sets).map(([lang, items]) => [lang, score(items, lang)]));

function pair([left, right, label], id) {
  const rows = [left, right].map((text) => ({
    text,
    words: text.toLowerCase().match(/[\p{Alphabetic}\p{N}]+/gu) ?? [],
  }));
  const eligible = rows.every((r) => r.words.length >= policy.min_words);
  const hit = eligible && overlap(rows, policy.width).pairs[0];
  return { id, label, eligible, hit };
}
function scores(samples) {
  const all = samples.map(pair);
  const ranked = all
    .filter((p) => p.hit)
    .sort(
      (a, b) => b.hit.jaccard - a.hit.jaccard || b.hit.containment - a.hit.containment || a.id - b.id,
    );
  const tally = (rows) => {
    const counts = {};
    for (const p of rows) counts[p.label] = (counts[p.label] ?? 0) + 1;
    return counts;
  };
  return {
    total: tally(all),
    eligible: tally(all.filter((p) => p.eligible)),
    found: tally(ranked),
    jaccard: tally(ranked.filter((p) => p.hit.jaccard >= policy.jaccard)),
    top: tally(ranked.slice(0, policy.top)),
    ...(samples.length === 500
      ? {
          distinctTopOffsets: new Set(ranked.slice(0, policy.top).map((r) => r.id % plan.paws_x.length))
            .size,
        }
      : {}),
  };
}

function boundaries(samples, lang, split) {
  const metrics = {};
  for (const [text, words, tags] of samples) {
    let offset = 0;
    const gold = new Set();
    for (const word of words) {
      const i = text.indexOf(word, offset);
      if (i < 0) {
        offset = -1;
        break;
      }
      offset = i + word.length;
      if (/[\p{Alphabetic}\p{N}]/u.test(word)) gold.add([i, offset].join(","));
    }
    if (offset < 0) continue;
    const spans = split(text, lang).words;
    const correct = spans.filter((s) => gold.has(s.join(","))).length;
    for (const tag of ["all", ...tags]) {
      metrics[tag] ??= { records: 0, correct: 0, predicted: 0, gold: 0 };
      const row = metrics[tag];
      row.records++;
      row.correct += correct;
      row.predicted += spans.length;
      row.gold += gold.size;
    }
  }
  return metrics;
}

function flags(samples, lang, split) {
  let correct = 0,
    total = 0;
  for (const [text, flags] of samples) {
    const words = split(text, lang).words.map(([a, b]) => text.slice(a, b));
    for (const flag of flags) {
      if (!text.includes(flag)) continue;
      total++;
      if (words.includes(flag)) correct++;
    }
  }
  return { correct, total };
}

const controls = data.rules.map(([lang, kind, a, b], i) => {
  const { eligible, hit } = pair([a, b, kind], i);
  const change = literalDiff(a, b);
  return { lang, kind, eligible, retrieved: Boolean(hit), changed: change.before !== change.after };
});
const segmentation = {};
for (const name of ["defaults", "locale", "protected"]) {
  const split = splitters[name];
  segmentation[name] = {
    ud: map(data.ud, (items, lang) => boundaries(items, lang, split)),
    git: map(data.git, (items, lang) => flags(items, lang, split)),
  };
}
const { node, icu, unicode, cldr } = process.versions;
console.log(
  JSON.stringify({
    node,
    icu,
    unicode,
    cldr,
    segmentation,
    controls,
    pooled: scores(Object.values(data.paws).flat()),
    paws: map(data.paws, scores),
    xnli: map(data.xnli, scores),
  }),
);
