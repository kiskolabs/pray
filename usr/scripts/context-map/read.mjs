import { review } from "./review.mjs";

export function requireValid(value) {
  if (!value) throw new Error("invalid input");
}

const positive = (value) => Number.isSafeInteger(value) && value > 0;
const label = (value) => typeof value === "string" && value.length > 0 && value.length <= 4096;

export async function collect(input, options, measure) {
  const paths = [],
    terms = [],
    sentences = [];
  const exports = new Map(),
    index = new Map();
  const units = new Map(
    ["words", "sentences"].map((name) => [name, { seen: new Set(), points: new Set(), count: 0 }]),
  );
  for (const selector of [options.case, options.export])
    requireValid(selector === undefined || label(selector));
  let report = options.case;
  function accept(line) {
    const row = JSON.parse(line);
    if (options.case && row.report !== options.case) return;
    report ??= row.report;
    requireValid(label(row.report) && report === row.report);
    if (row.unit === "phrases") return;
    const unit = units.get(row.unit);
    requireValid(unit && positive(row.count) && positive(row.total) && row.total <= 250000);
    unit.total ??= row.total;
    unit.count += row.count;
    requireValid(unit.total === row.total && unit.count <= row.total);
    requireValid(typeof row.normalized === "string" && row.normalized && !unit.seen.has(row.normalized));
    unit.seen.add(row.normalized);
    const words = row.normalized.split(" ").length;
    requireValid(words === row.word_count && (row.unit === "sentences" || words === 1));
    const documents = row.documents.map((doc) => {
      requireValid(label(doc.path) && (doc.export === null || label(doc.export)) && positive(doc.count));
      if (options.export && doc.export !== options.export) return null;
      if (!index.has(doc.path)) {
        index.set(doc.path, paths.length);
        paths.push(doc.path);
        exports.set(doc.path, doc.export);
      }
      requireValid(paths.length <= 512 && exports.get(doc.path) === doc.export);
      return index.get(doc.path);
    });
    const forms = row.originals.map(([text, count]) => {
      requireValid(typeof text === "string" && text.length && positive(count));
      return text;
    });
    const counts = row.documents.map((d) => d.count);
    const variants = row.originals.map(([, n]) => n);
    requireValid(row.locations.length === row.count);
    const hits = [];
    for (const [doc, line, column, variant] of row.locations) {
      requireValid(
        positive(line) && positive(column) && Number.isInteger(doc) && Number.isInteger(variant),
      );
      requireValid(--counts[doc] >= 0 && --variants[variant] >= 0);
      requireValid(line <= 8388608 && column <= 8388608);
      if (documents[doc] != null) {
        const key = [documents[doc], line, column].join("/");
        requireValid(!unit.points.has(key));
        unit.points.add(key);
        hits.push([documents[doc], line, column, variant]);
      }
    }
    requireValid([...counts, ...variants].every((n) => n === 0));
    if (!hits.length) return;
    if (row.unit === "words") terms.push({ term: options.terms ? row.normalized : undefined, hits });
    else sentences.push({ words, forms, hits });
  }

  const decoder = new TextDecoder("utf-8", { fatal: true });
  const pending = [];
  let bytes = 0;
  for await (const chunk of input) {
    bytes += chunk.length;
    requireValid(bytes <= 128 * 1024 * 1024);
    const lines = decoder.decode(chunk, { stream: true }).split("\n");
    for (let i = 0; i < lines.length - 1; i++) {
      pending.push(lines[i]);
      accept(pending.join(""));
      pending.length = 0;
    }
    pending.push(lines.at(-1));
  }
  pending.push(decoder.decode());
  const last = pending.join("");
  if (last) accept(last);
  for (const unit of units.values()) requireValid(unit.count && unit.count === unit.total);
  requireValid(paths.length);
  const balance = paths.map(() => 0);
  for (const { hits } of terms) for (const [doc] of hits) balance[doc]++;
  for (const { words, hits } of sentences) for (const [doc] of hits) balance[doc] -= words;
  requireValid(balance.every((n) => n === 0));
  const signals = review(sentences, paths, options.markers);
  const groups = sentences.filter((s) => s.hits.length > 1).map(({ words, hits }) => ({ words, hits }));
  const influence = measure?.({ report, paths, exports, sentences });
  return { paths, terms, groups, ...signals, influence };
}
