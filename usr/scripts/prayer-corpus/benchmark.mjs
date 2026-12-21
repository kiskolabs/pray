import assert from "node:assert/strict";
import { inventory, standard } from "./inventory.mjs";
import { lines, instructions, overlap, passages } from "./passages.mjs";
import { characters, repeats, prose } from "./signals.mjs";
import { splitters } from "./segmentation.mjs";

function localized(docs, split) {
  let words = 0,
    sentences = 0;
  for (const doc of docs) {
    const text = Array.from(lines([doc]), (row) => row.text).join("\n");
    if (!text) continue;
    const row = split(text, "en");
    words += row.words.length;
    sentences += row.breaks.length + 1;
  }
  return { words, sentences };
}

function prepare(docs) {
  const rows = passages(docs),
    four = overlap(rows, 4);
  const methods = {
    default: () => standard(docs),
    numbers: () => standard(docs, { numbers: true, case_sensitive: true }),
    ...Object.fromEntries(
      ["words", "sentences", "duplicates", "diversity", "phrases", "keywords"].map((name) => [
        name,
        () => standard(docs, { modules: [name] }),
      ]),
    ),
    icu: () => localized(docs, splitters.english),
    protected: () => localized(docs, splitters.protected),
    characters: () => characters(docs),
    repeats: () => repeats(docs),
    prose: () => prose(docs),
    extract: () => passages(docs),
    instructions: () => instructions(docs, four.pairs, rows),
    three: () => overlap(rows, 3),
    four: () => overlap(rows, 4),
    five: () => overlap(rows, 5),
    protectedFour: () => overlap(rows, 4, "protected"),
    chars: () => overlap(rows, 3, "characters"),
  };
  return { docs, rows, methods, times: {}, values: {} };
}

function sample(data, round) {
  const keys = Object.keys(data.methods);
  for (const key of round % 2 ? keys.reverse() : keys) {
    const clock = process.cpuUsage(),
      start = performance.now();
    const result = data.methods[key]();
    const wall = performance.now() - start,
      cpu = process.cpuUsage(clock);
    if (!round) continue;
    data.times[key] ??= [];
    data.times[key].push([wall, (cpu.user + cpu.system) / 1000]);
    if (!("documents" in result) || key === "default" || key === "numbers") data.values[key] = result;
  }
}

function report({ docs, rows, values, times }) {
  const { default: baseline, extract, numbers, ...signals } = values;
  const { tokens, count, first20 } = signals.repeats;
  assert.equal(tokens, baseline.total.tokens);
  assert.equal(count, baseline.total.sentence_count);
  assert.deepEqual(first20, baseline.total.duplicates);
  assert.equal(extract.length, rows.length);
  assert.ok(signals.instructions.total > 0);
  const { bytes, words, phrases, sentences, diversity } = baseline.total;
  const files = new Map();
  for (const [index, doc] of docs.entries()) {
    if (!files.has(doc.text)) files.set(doc.text, []);
    files.get(doc.text).push(index);
  }
  return {
    paths: docs.map((d) => d.path),
    identical: [...files.values()].filter((g) => g.length > 1),
    locations: rows.map((r) => r.at),
    times,
    baseline: {
      bytes,
      tokens,
      count,
      unique: words.unique,
      highestFrequency: words.top[0]?.[1],
      highestBigram: phrases[0]?.[1],
      keywordDocs: baseline.documents.filter((d) => d.keywords.length).length,
      diversity,
      mean: sentences.mean,
      p95: sentences.p95,
      max: sentences.max,
      long: sentences.long,
    },
    numbers: {
      tokens: numbers.total.tokens,
      count: numbers.total.sentence_count,
      unique: numbers.total.words.unique,
    },
    ...signals,
  };
}

const data = inventory(process.argv[2], ".");
const prayers = prepare(data.prayers),
  workspace = prepare(data.workspace);
for (let round = 0; round <= 5; round++) {
  for (const corpus of round % 2 ? [workspace, prayers] : [prayers, workspace]) sample(corpus, round);
}
console.log(
  JSON.stringify({
    node: process.version,
    icu: process.versions.icu,
    packages: data.packages,
    prayers: report(prayers),
    workspace: report(workspace),
    maxRSSKiB: process.resourceUsage().maxRSS,
  }),
);
