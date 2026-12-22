import assert from "node:assert/strict";
import { settings, Budget } from "../../../npmjs/pray-core/dist-test/analysis/options.js";
import { Report } from "../../../npmjs/pray-core/dist-test/analysis/report.js";

export function measure(texts, numbers = false) {
  const { options } = settings(JSON.stringify({ numbers, top: 100, modules: ["words", "duplicates"] }));
  const report = new Report("study", options, new Budget());
  for (const [i, text] of texts.entries()) report.add(String(i), Buffer.from(text), text);
  return report.output().total;
}

export function parseLabels(lines) {
  let text = "";
  const words = [],
    starts = [];
  for (const line of lines) {
    assert.match(line, /\[[^\]]+\]/);
    assert.doesNotMatch(line.replace(/\[[^[\]]+\]/gu, ""), /[\p{Alphabetic}\p{N}]/u);
    let at = 0;
    for (const match of line.matchAll(/\[([^[\]]+)\]/gu)) {
      text += line.slice(at, match.index);
      words.push([text.length, text.length + match[1].length]);
      text += match[1];
      at = match.index + match[0].length;
    }
    text += line.slice(at);
    const plain = line.replace(/[[\]]/gu, "");
    starts.push(text.length - plain.trimStart().length);
  }
  assert.doesNotMatch(text, /[[\]]/);
  return { text, words, breaks: starts.slice(1) };
}

// Reconstruct spans missing from the public report and verify counts against the actual analyzer.
function portable(text, numbers) {
  const words = [],
    starts = [],
    dictionary = new Map();
  for (const part of text.matchAll(/[^.!?。！？\r\n]+/gu)) {
    const before = words.length;
    for (const token of part[0].matchAll(
      /[\p{Alphabetic}\p{N}](?:[\p{Alphabetic}\p{N}]|[\u0300-\u036f])*/gu,
    )) {
      if (!numbers && !/\p{Alphabetic}/u.test(token[0])) continue;
      const start = part.index + token.index;
      words.push([start, start + token[0].length]);
      const term = token[0].toLowerCase();
      dictionary.set(term, (dictionary.get(term) ?? 0) + 1);
    }
    if (words.length > before) starts.push(part.index + part[0].search(/\S/));
  }
  const total = measure([text], numbers);
  assert.deepEqual(new Map(total.words.top), dictionary);
  assert.equal(total.tokens, words.length);
  assert.equal(total.sentence_count, starts.length);
  return { words, breaks: starts.slice(1) };
}

const technical =
  /--[a-z][a-z0-9-]*|[a-zA-Z0-9_/-]+\.[a-zA-Z0-9_./-]*[a-zA-Z0-9_]|[a-zA-Z]+_\w+|\p{N}+(?:[,.]\p{N}+)*/gu;

function localized(text, locale, protect) {
  const word = new Intl.Segmenter(locale, { granularity: "word" });
  const sentence = new Intl.Segmenter(locale, { granularity: "sentence" });
  const words = [],
    starts = [];
  function addPlain(from, to) {
    for (const part of word.segment(text.slice(from, to))) {
      if (part.isWordLike) words.push([from + part.index, from + part.index + part.segment.length]);
    }
  }
  let at = 0;
  if (protect) {
    for (const token of text.matchAll(technical)) {
      addPlain(at, token.index);
      at = token.index + token[0].length;
      words.push([token.index, at]);
    }
  }
  addPlain(at, text.length);
  const masked = protect ? text.replace(technical, (s) => "x".repeat(s.length)) : text;
  for (const { index, segment } of sentence.segment(masked)) {
    if (segment.trim()) starts.push(index + segment.search(/\S/));
  }
  return { words, breaks: starts.slice(1) };
}

export const splitters = {
  defaults: (text) => portable(text, false),
  numbers: (text) => portable(text, true),
  english: (text) => localized(text, "en", false),
  locale: (text, locale) => localized(text, locale, false),
  protected: (text, locale) => localized(text, locale, true),
};

export function localWords(text, locale) {
  const normalized = text.normalize("NFC");
  return splitters
    .protected(normalized, locale)
    .words.map(([a, b]) => normalized.slice(a, b).toLocaleLowerCase(locale));
}
