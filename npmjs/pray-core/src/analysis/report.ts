import { PrayError } from "../errors.js";
import { Frequencies, type Segment } from "./frequency.js";
import { Metrics, type Sentence } from "./metrics.js";
import { type Budget, limit, type Settings } from "./options.js";

function sentences(
  text: string,
  compose: boolean,
  s: Settings,
  budget: Budget,
) {
  const parts: Sentence[] = [];
  const segments: Segment[] = [];
  let index = 0;
  for (const [line] of text.matchAll(/[^\n]+\n?|\n/g)) {
    index++;
    if (
      compose &&
      /^<!-- pray:(?:[A-Za-z0-9]+|0 ignore-comments) -->$/.test(line.trim())
    )
      continue;
    let previous = 0,
      column = 1;
    function at(index: number) {
      for (let i = previous; i < index; i++) {
        if (line.codePointAt(i)! > 0xffff) i++;
        column++;
      }
      previous = index;
      return column;
    }
    for (const match of line.matchAll(/[^.!?。！？\r\n]+[.!?。！？\r]?/g)) {
      const part = match[0];
      const leading = s.frequency ? part.match(/^[ \t\f\v]*/)![0].length : 0;
      const start = s.frequency ? at(match.index + leading) : 0;
      const spans: Segment["spans"] = [];
      const words: string[] = [];
      for (const token of part.matchAll(
        /[\p{Alphabetic}\p{N}](?:[\p{Alphabetic}\p{N}]|[\u0300-\u036f])*/gu,
      )) {
        const word = token[0];
        if (!s.numbers && !/\p{Alphabetic}/u.test(word)) continue;
        if (++budget.tokens > 250000) limit();
        if (s.frequency)
          spans.push([
            token.index - leading,
            token.index - leading + word.length,
            at(match.index + token.index),
          ]);
        words.push(
          s.case_sensitive
            ? word
            : /Σ/u.test(word)
              ? Array.from(word, (ch) => ch.toLowerCase()).join("")
              : word.toLowerCase(),
        );
      }
      if (!words.length) continue;
      if (s.frequency) {
        let end = part.length;
        while (end > leading && /[ \t\f\v\r]/.test(part[end - 1]!)) end--;
        segments.push({
          line: index,
          words,
          raw: part.slice(leading, end),
          column: start,
          spans,
        });
      } else parts.push({ line: index, words });
    }
  }
  return { parts, segments };
}
export function decode(bytes: Buffer) {
  try {
    return new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(
      bytes,
    );
  } catch {
    return undefined;
  }
}

export class Report {
  private readonly total: Metrics;
  private readonly frequency?: Frequencies;
  private readonly docs: Record<string, unknown>[] = [];
  private readonly stats: Metrics[] = [];
  private readonly skipped: string[] = [];
  constructor(
    private readonly name: string,
    private readonly s: Settings,
    private readonly budget: Budget,
  ) {
    this.total = new Metrics(s);
    if (s.frequency) this.frequency = new Frequencies(name, s);
  }
  add(
    path: string,
    bytes: Buffer,
    text: string | undefined,
    compose = false,
    exportName?: string,
  ) {
    const size = text === undefined ? bytes.length : Buffer.byteLength(text);
    this.budget.accept(size);
    if (text === undefined) {
      if (this.frequency)
        throw PrayError.render("frequency export requires UTF-8 documents");
      this.skipped.push(path);
      return;
    }
    const { parts, segments } = sentences(text, compose, this.s, this.budget);
    if (this.frequency) return this.frequency.add(path, segments, exportName);
    const stats = new Metrics(this.s);
    for (const counter of [stats, this.total])
      counter.add(parts, this.docs.length, size);
    this.docs.push({ path, export: exportName, ...stats.output() });
    if (this.s.modules.includes("keywords")) this.stats.push(stats);
  }
  output() {
    const reach = new Map<string, number>();
    for (const stats of this.stats)
      for (const word of stats.words.keys())
        reach.set(word, (reach.get(word) ?? 0) + 1);
    for (const [i, stats] of this.stats.entries())
      this.docs[i]!.keywords = stats.keywords(reach, this.docs.length);
    return {
      ...(this.frequency ? { frequency: this.frequency } : {}),
      name: this.name,
      documents: this.docs,
      skipped: this.skipped,
      total: this.total.output(),
    };
  }
}
