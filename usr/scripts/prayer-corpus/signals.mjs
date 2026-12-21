import { lines, differences } from "./passages.mjs";

const column = (text, index) => Array.from(text.slice(0, index)).length + 1;

export function characters(docs) {
  const result = { scalars: 0, graphemes: 0, nfc: 0, nfkc: 0, invisible: [], operators: {} };
  const splitter = new Intl.Segmenter("en", { granularity: "grapheme" });
  for (const [d, { text }] of docs.entries()) {
    result.scalars += Array.from(text).length;
    for (const _ of splitter.segment(text)) result.graphemes++;
    if (text.normalize("NFC") !== text) result.nfc++;
    if (text.normalize("NFKC") !== text) result.nfkc++;
    for (const [i, line] of text.split("\n").entries()) {
      for (const hit of line.matchAll(/[\p{Default_Ignorable_Code_Point}\p{Cf}\u00a0\u202f]/gu)) {
        result.invisible.push([d, i + 1, column(line, hit.index), hit[0].codePointAt(0)]);
      }
      for (const [op] of line.matchAll(/!=|[<>=]=?|[≤≥≠]/gu))
        result.operators[op] = (result.operators[op] ?? 0) + 1;
    }
  }
  return result;
}

function* segments(docs) {
  for (const { text, at } of lines(docs)) {
    for (const part of text.matchAll(/[^.!?。！？\r\n]+/gu)) {
      const words = [];
      for (const [word] of part[0].matchAll(
        /[\p{Alphabetic}\p{N}](?:[\p{Alphabetic}\p{N}]|[\u0300-\u036f])*/gu,
      )) {
        if (/\p{Alphabetic}/u.test(word))
          words.push(
            word.includes("Σ") ? Array.from(word, (c) => c.toLowerCase()).join("") : word.toLowerCase(),
          );
      }
      if (words.length)
        yield {
          words,
          at: [...at, column(text, part.index + part[0].search(/\S/))],
          raw: part[0].trim(),
        };
    }
  }
}

export function repeats(docs) {
  const index = new Map();
  let tokens = 0,
    count = 0;
  for (const { words, at, raw } of segments(docs)) {
    count++;
    tokens += words.length;
    const key = words.join(" ");
    if (!index.has(key)) index.set(key, { key, length: words.length, at: [], forms: new Set() });
    const group = index.get(key);
    group.at.push(at);
    group.forms.add(raw);
  }
  const rows = [...index.values()].filter((g) => g.at.length > 1);
  const tie = (a, b) => Buffer.compare(Buffer.from(a.key), Buffer.from(b.key));
  rows.sort((a, b) => b.at.length - a.at.length || tie(a, b));
  const first20 = rows
    .slice(0, 20)
    .map(({ at }) => ({ count: at.length, first: at[0].slice(0, 2), last: at.at(-1).slice(0, 2) }));
  const weight = (g) => g.length * (g.at.length - 1);
  const summarize = (list) => {
    const long = list.slice(0, 20).filter((g) => g.length >= 8);
    return { long: long.length, words: long.reduce((s, g) => s + weight(g), 0) };
  };
  const frequency = summarize(rows);
  rows.sort((a, b) => weight(b) - weight(a) || tie(a, b));
  const long = rows.filter((g) => g.length >= 8);
  const groups = rows.map((g) => {
    const [first, ...rest] = g.forms;
    return {
      length: g.length,
      weight: weight(g),
      at: g.at,
      spellings: g.forms.size,
      diff: [...new Set(rest.flatMap((text) => differences(first, text)))],
    };
  });
  return {
    tokens,
    count,
    first20,
    frequency,
    weighted: summarize(rows),
    filtered: summarize(long),
    groups,
  };
}

export function prose(docs) {
  const runs = [],
    complex = [],
    lengths = [];
  let previous,
    run = [];
  for (const { words, at, raw } of segments(docs)) {
    lengths.push(words.length);
    const key = [at[0], words[0]].join(":");
    if (key !== previous) run = [];
    run.push(at);
    if (run.length === 3) runs.push(run);
    previous = key;
    if (
      words.length >= 30 &&
      (raw.match(/\b(?:if|when|unless|except|until|before|after)\b/gi) ?? []).length >= 2
    )
      complex.push(at);
  }
  const mean = lengths.reduce((sum, n) => sum + n, 0) / lengths.length;
  const sd = Math.sqrt(lengths.reduce((sum, n) => sum + (n - mean) ** 2, 0) / lengths.length);
  const terms = {};
  for (const { text } of lines(docs)) {
    for (const [word] of text.matchAll(
      /\b(?:lock[ -]?files?|work[ -]?spaces?|pray[ -]?files?|pray[ -]?specs?)\b/gi,
    )) {
      terms[word] = (terms[word] ?? 0) + 1;
    }
  }
  return { runs, complex, sd, terms };
}
