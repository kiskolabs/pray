import { localWords } from "./segmentation.mjs";

export function* lines(docs) {
  for (const [index, doc] of docs.entries()) {
    for (const [i, text] of doc.text.split(/\r?\n/).entries()) {
      if (
        !text.trim() ||
        (doc.compose && /^<!-- pray:(?:[A-Za-z0-9]+|0 ignore-comments) -->$/.test(text.trim()))
      )
        continue;
      yield { text, at: [index, i + 1] };
    }
  }
}

export function passages(docs) {
  const unique = new Map();
  for (const { text, at } of lines(docs)) {
    if (!unique.has(text))
      unique.set(text, {
        text,
        at: [],
        words: text.toLowerCase().match(/[\p{Alphabetic}\p{N}]+/gu) ?? [],
      });
    unique.get(text).at.push(at);
  }
  return [...unique.values()].filter((row) => row.words.length >= 12);
}

const cues = {
  negation: /\b(?:not|no|never|cannot|avoid|don’t|don't|mustn't)\b/gi,
  condition: /\b(?:if|when|before|after|until|only)\b/gi,
  number: /\p{N}+(?:[.,]\p{N}+)*%?/gu,
  exception: /\b(?:except|unless|excluding|otherwise|but)\b/gi,
  operator: /--[a-z][a-z0-9-]*|!=|[<>=]=?|[≤≥≠]/gu,
};

export function differences(a, b) {
  return Object.keys(cues).filter(
    (k) => JSON.stringify(a.match(cues[k])) !== JSON.stringify(b.match(cues[k])),
  );
}

export function instructions(docs, pairs, rows) {
  const counts = Object.fromEntries(Object.keys(cues).map((k) => [k, 0]));
  let total = 0;
  for (const { text } of lines(docs)) {
    total++;
    for (const [key, re] of Object.entries(cues)) if (text.match(re)) counts[key]++;
  }
  const candidates = pairs
    .map(({ i, j }) => ({ i, j, diff: differences(rows[i].text, rows[j].text) }))
    .filter((p) => p.diff.length);
  return { total, counts, candidates };
}

function units({ words, text }, mode) {
  if (mode === "protected") return localWords(text, "en");
  if (mode === "characters")
    return Array.from(text.normalize("NFC").toLowerCase().replace(/\s+/gu, " ").trim());
  return words;
}

// Count only pairs sharing a shingle. A dense posting list still takes quadratic work.
export function overlap(rows, width, mode = "words") {
  const sizes = [],
    index = new Map(),
    pairs = [];
  let shared = 0,
    jaccardHits = 0,
    containmentHits = 0;
  for (const [i, row] of rows.entries()) {
    const tokens = units(row, mode),
      grams = new Set(),
      counts = new Map();
    for (let k = width; k <= tokens.length; k++)
      grams.add(tokens.slice(k - width, k).join(mode === "characters" ? "" : " "));
    sizes.push(grams.size);
    for (const gram of grams) {
      if (!index.has(gram)) index.set(gram, []);
      const prior = index.get(gram);
      for (const j of prior) counts.set(j, (counts.get(j) ?? 0) + 1);
      prior.push(i);
    }
    shared += counts.size;
    for (const [j, common] of counts) {
      const jaccard = common / (sizes[i] + sizes[j] - common);
      const containment = common / Math.min(sizes[i], sizes[j]);
      if (jaccard >= 0.6) jaccardHits++;
      if (containment >= 0.9) containmentHits++;
      if (jaccard >= 0.6 || containment >= 0.9) pairs.push({ i, j, common, jaccard, containment });
    }
  }
  return { shared, jaccardHits, containmentHits, extra: pairs.length - jaccardHits, pairs };
}

// A single replacement between common scalar prefixes and suffixes, without normalization.
export function literalDiff(left, right) {
  const a = Array.from(left),
    b = Array.from(right);
  let start = 0,
    end = 0;
  const length = Math.min(a.length, b.length);
  while (start < length && a[start] === b[start]) start++;
  while (start + end < length && a[a.length - 1 - end] === b[b.length - 1 - end]) end++;
  return {
    start,
    before: a.slice(start, a.length - end).join(""),
    after: b.slice(start, b.length - end).join(""),
  };
}
