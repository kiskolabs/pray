import { compare } from "./metrics.js";
import type { Settings } from "./options.js";

type Span = [number, number, number];
export type Segment = {
  line: number;
  words: string[];
  raw: string;
  column: number;
  spans: Span[];
};
type Hit = { doc: number; line: number; column: number; raw: string };
type Source = { path: string; export: string | null; segments: Segment[] };

function index(sources: Source[], width: number) {
  const groups = new Map<string, Hit[]>();
  for (const [doc, source] of sources.entries()) {
    for (const { line, words, raw, column, spans } of source.segments) {
      const size = width || words.length;
      for (let i = 0; i + size <= words.length; i++) {
        const key = words.slice(i, i + size).join(" ");
        const [start, , at] = spans[i]!;
        const text = width ? raw.slice(start, spans[i + size - 1]![1]) : raw;
        let hits = groups.get(key);
        if (!hits) {
          hits = [];
          groups.set(key, hits);
        }
        hits.push({ doc, line, column: width ? at : column, raw: text });
      }
    }
  }
  return groups;
}

export class Frequencies {
  private sources: Source[] = [];
  constructor(
    private report: string,
    private settings: Settings,
  ) {}
  add(path: string, segments: Segment[], exportName?: string) {
    this.sources.push({ path, segments, export: exportName ?? null });
  }
  *rows() {
    const f = this.settings.frequency!;
    const stop = new Set(this.settings.stop_words);
    for (const unit of f.units) {
      const widths = unit === "phrases" ? f.ngrams : [unit === "words" ? 1 : 0];
      for (const width of widths) {
        const groups = index(this.sources, width);
        let total = 0;
        for (const hits of groups.values()) total += hits.length;
        const rows = [...groups].filter(
          ([key, hits]) =>
            hits.length >= f.min_count &&
            hits.length <= (f.max_count ?? total) &&
            (width !== 1 || !stop.has(key)),
        );
        const ranked = rows
          .map(([key, hits]) => {
            const words = width || key.split(" ").length;
            const score =
              width === 0 && f.order === "excess_words"
                ? words * (hits.length - 1)
                : hits.length;
            return { key, hits, words, score };
          })
          .filter((item) => width !== 0 || item.words >= f.min_words);
        ranked.sort((a, b) => b.score - a.score || compare(a.key, b.key));
        for (const { key, hits, words } of ranked.slice(
          0,
          f.limit ?? ranked.length,
        )) {
          yield this.row(unit, width, total, key, hits, words);
        }
      }
    }
  }

  private row(
    unit: string,
    ngram: number,
    total: number,
    normalized: string,
    hits: Hit[],
    words: number,
  ) {
    const f = this.settings.frequency!;
    const documents: { path: string; export: string | null; count: number }[] =
      [];
    const variants = new Map<string, number>();
    const originals: [string, number][] = [];
    const locations: [number, number, number, number | null][] = [];
    let previous = -1;
    for (const { doc, line, column, raw } of hits) {
      if (doc !== previous) {
        const source = this.sources[doc]!;
        documents.push({ path: source.path, export: source.export, count: 0 });
        previous = doc;
      }
      documents[documents.length - 1]!.count++;
      let variant: number | null = null;
      if (f.originals) {
        variant = variants.get(raw) ?? originals.length;
        if (variant === originals.length) {
          variants.set(raw, variant);
          originals.push([raw, 0]);
        }
        originals[variant]![1]++;
      }
      if (f.locations)
        locations.push([documents.length - 1, line, column, variant]);
    }
    const count = hits.length;
    return {
      report: this.report,
      unit,
      ngram,
      normalized,
      word_count: words,
      literal_equal: hits.every((h) => h.raw === hits[0]!.raw),
      excess_words: words * (count - 1),
      count,
      total,
      relative: Math.round((count * 1e6) / total) / 1e6,
      document_count: new Set(documents.map((d) => d.path)).size,
      documents,
      originals,
      locations,
    };
  }
}
