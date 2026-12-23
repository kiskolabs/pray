import type { Settings } from "./options.js";
export type Sentence = { line: number; words: string[] };
type Counts = Map<string, number>;
type Location = [number, number];
type Repeat = { count: number; first: Location; last: Location };
function rounded(n: number) {
  return Math.round(n * 1e6) / 1e6;
}
function increment(map: Counts, key: string) {
  map.set(key, (map.get(key) ?? 0) + 1);
}
export function compare(a: string, b: string) {
  return Buffer.compare(Buffer.from(a), Buffer.from(b));
}
function order(a: [string, number], b: [string, number]) {
  return b[1] - a[1] || compare(a[0], b[0]);
}

export class Metrics {
  bytes = 0;
  tokens = 0;
  lengths: number[] = [];
  windows = 0;
  distinctByWidth = new Map<number, number>();
  words: Counts = new Map();
  starts: Counts = new Map();
  phrases: Counts = new Map();
  repeats = new Map<string, Repeat>();
  stop: Set<string>;
  constructor(private readonly s: Settings) {
    this.stop = new Set(s.stop_words);
  }
  add(parts: Sentence[], index: number, bytes: number) {
    const s = this.s;
    this.bytes += bytes;
    for (const { line, words } of parts) {
      this.tokens += words.length;
      this.lengths.push(words.length);
      if (s.modules.some((m) => ["words", "diversity", "keywords"].includes(m)))
        for (const word of words) increment(this.words, word);
      if (!s.redact && s.modules.includes("sentences"))
        increment(this.starts, words[0]!);
      if (!s.redact && s.modules.includes("phrases")) {
        for (let i = 0; i + s.ngram <= words.length; i++)
          increment(this.phrases, words.slice(i, i + s.ngram).join(" "));
      }
      if (s.modules.includes("duplicates")) {
        const key = words.join(" ");
        const here: Location = [index, line];
        const row = this.repeats.get(key) ?? {
          count: 0,
          first: here,
          last: here,
        };
        row.last = here;
        row.count++;
        this.repeats.set(key, row);
      }
    }
    if (s.modules.includes("diversity"))
      this.windowsFor(parts.flatMap((part) => part.words));
  }
  private windowsFor(words: string[]) {
    const size = Math.min(this.s.window, words.length);
    const seen: Counts = new Map();
    for (const [i, key] of words.entries()) {
      increment(seen, key);
      if (i >= size) {
        const old = words[i - size]!;
        const count = seen.get(old)!;
        if (count === 1) seen.delete(old);
        else seen.set(old, count - 1);
      }
      if (i + 1 >= size) {
        this.windows++;
        this.distinctByWidth.set(
          size,
          (this.distinctByWidth.get(size) ?? 0) + seen.size,
        );
      }
    }
  }
  private rank(counts: Counts, min = 1, filter = false) {
    if (this.s.redact) return [];
    return [...counts]
      .filter(([key, n]) => n >= min && !(filter && this.stop.has(key)))
      .sort(order)
      .slice(0, this.s.top);
  }
  keywords(reach: Counts, n: number) {
    const rows: [string, number][] = [];
    if (this.s.redact) return rows;
    for (const [word, count] of this.words) {
      const df = reach.get(word)!;
      if (df < n && !this.stop.has(word))
        rows.push([
          word,
          rounded((count / this.tokens) * Math.log((n + 1) / (df + 1))),
        ]);
    }
    return rows.sort(order).slice(0, this.s.top);
  }
  output(): Record<string, unknown> {
    const { modules, top, long_sentence } = this.s;
    const n = this.lengths.length;
    const out: Record<string, unknown> = {
      bytes: this.bytes,
      tokens: this.tokens,
      sentence_count: n,
    };
    if (modules.includes("words"))
      out.words = {
        unique: this.words.size,
        top: this.rank(this.words, 1, true),
      };
    if (modules.includes("phrases")) out.phrases = this.rank(this.phrases, 2);
    if (modules.includes("sentences")) {
      const sorted = this.lengths.sort((a, b) => a - b);
      out.sentences = {
        mean: rounded(this.tokens / Math.max(1, n)),
        max: sorted.at(-1) ?? 0,
        p95: sorted[Math.ceil(n * 0.95) - 1] ?? 0,
        long: sorted.filter((v) => v >= long_sentence).length,
        starters: this.rank(this.starts),
      };
    }
    if (modules.includes("diversity")) {
      let entropy = 0,
        hapax = 0;
      for (const count of this.words.values()) {
        const p = count / this.tokens;
        entropy -= p * Math.log2(p);
        if (count === 1) hapax++;
      }
      let numerator = 0n;
      let denominator = 1n;
      for (const [width, count] of this.distinctByWidth) {
        numerator = numerator * BigInt(width) + BigInt(count) * denominator;
        denominator *= BigInt(width);
      }
      denominator *= BigInt(Math.max(1, this.windows));
      const millionths =
        (2_000_000n * numerator + denominator) / (2n * denominator);
      out.diversity = {
        ttr: rounded(this.words.size / Math.max(1, this.tokens)),
        hapax,
        entropy: rounded(entropy / Math.log2(Math.max(2, this.words.size))),
        mattr: Number(millionths) / 1e6,
      };
    }
    if (modules.includes("duplicates"))
      out.duplicates = [...this.repeats]
        .filter(([, v]) => v.count > 1)
        .sort(([a, x], [b, y]) => y.count - x.count || compare(a, b))
        .slice(0, top)
        .map(([, row]) => row);
    return out;
  }
}
