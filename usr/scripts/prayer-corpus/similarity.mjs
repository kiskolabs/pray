import { localWords, measure } from "./segmentation.mjs";

function shingles(units, width) {
  const keys = new Set();
  for (let i = 0; i + width <= units.length; i++) keys.add(JSON.stringify(units.slice(i, i + width)));
  return keys;
}

function overlap(left, right, width) {
  const a = shingles(left, width),
    b = shingles(right, width);
  const common = [...a].filter((key) => b.has(key)).length;
  return {
    jaccard: common / Math.max(1, a.size + b.size - common),
    containment: common / Math.max(1, Math.min(a.size, b.size)),
  };
}

function literals(text) {
  const matches = text.match(
    /--[a-z][a-z0-9-]*|!=|[<>=]=?|[\p{N}]+(?:[.,]\p{N}+)*|[a-zA-Z0-9_-]+\/[a-zA-Z0-9_./-]+/gu,
  );
  return JSON.stringify(matches ?? []);
}

function characters(text, locale) {
  return Array.from(text.normalize("NFC").toLocaleLowerCase(locale).replace(/\s+/gu, " ").trim());
}

export function classify(a, b, locale) {
  const words = overlap(localWords(a, locale), localWords(b, locale), 4);
  const chars = overlap(characters(a, locale), characters(b, locale), 3);
  const lexical = measure([a, b]).duplicates.some((row) => row.first[0] !== row.last[0]);
  const pair = chars.jaccard >= 0.6 || words.jaccard >= 0.6;
  return {
    literal: a === b,
    sharedSentence: lexical,
    fourWords: words.jaccard >= 0.6,
    contained: words.containment >= 0.9,
    threeChars: chars.jaccard >= 0.6,
    guarded: pair && literals(a) === literals(b),
  };
}
