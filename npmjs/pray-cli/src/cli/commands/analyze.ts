import { once } from "node:events";
import { prepare } from "pray-core/analysis/index.js";
import { PrayError } from "pray-core/errors.js";
import { lockfilePath, manifestPath, projectRoot } from "../invocation.js";
export async function runAnalyze(args: string[]) {
  const flags = new Map<string, string>();
  const usage = () =>
    PrayError.usage(
      "pray analyze [--prayspec FILE] [--config FILE] [--frequency] [--json | --format json|text|counts|jsonl|csv]",
    );
  for (let i = 0; i < args.length; i++) {
    const arg = args[i]!;
    if (arg === "--frequency" && !flags.has(arg)) {
      flags.set(arg, "true");
      continue;
    }
    const key = arg === "--json" ? "--format" : arg;
    const value = arg === "--json" ? "json" : args[++i];
    if (
      !["--format", "--config", "--prayspec"].includes(key) ||
      flags.has(key) ||
      !value ||
      value.startsWith("--")
    )
      throw usage();
    flags.set(key, value);
  }
  const format = flags.get("--format") ?? "json";
  if (!["json", "text", "counts", "csv", "jsonl"].includes(format))
    throw usage();
  const { summary: result, rows } = prepare(
    projectRoot(),
    manifestPath(),
    lockfilePath(),
    flags.get("--prayspec"),
    flags.get("--config"),
    flags.has("--frequency") || format === "csv" || format === "jsonl",
  );
  if (rows) {
    if (format === "text" || format === "counts") throw usage();
    return exportRows(rows, format);
  }
  if (format === "counts") {
    const counts = result.reports.map(({ documents, skipped, total }) => ({
      documents: documents.length,
      skipped: skipped.length,
      bytes: total.bytes,
      tokens: total.tokens,
      sentence_count: total.sentence_count,
    }));
    process.stdout.write(`${JSON.stringify(counts)}\n`);
  } else if (format === "json")
    process.stdout.write(`${JSON.stringify(result)}\n`);
  else
    for (const { name, documents, skipped, total } of result.reports)
      process.stdout.write(
        `${name}  ${documents.length} documents  ${total.tokens} tokens  ${total.sentence_count} sentences  ${total.bytes} bytes  ${skipped.length} skipped\n`,
      );
}

const fields = [
  "report",
  "unit",
  "ngram",
  "normalized",
  "count",
  "total",
  "relative",
  "document_count",
  "documents",
  "originals",
  "locations",
  "word_count",
  "literal_equal",
  "excess_words",
];

function csv(row: Record<string, unknown>) {
  return fields
    .map((key) => {
      const value = row[key];
      if (typeof value === "number") return String(value);
      let text = typeof value === "string" ? value : JSON.stringify(value);
      if (key === "report" && text.startsWith("-")) text = `'${text}`;
      return `"${text.replaceAll('"', '""')}"`;
    })
    .join(",");
}

async function exportRows(
  rows: Iterable<Record<string, unknown>>,
  format: string,
) {
  let pending =
    format === "json" ? "[" : format === "csv" ? `${fields.join(",")}\n` : "";
  let first = true;
  for (const row of rows) {
    if (format === "csv") pending += `${csv(row)}\n`;
    else if (format === "jsonl") pending += `${JSON.stringify(row)}\n`;
    else pending += (first ? "" : ",") + JSON.stringify(row);
    first = false;
    if (pending.length >= 65536) {
      if (!process.stdout.write(pending)) await once(process.stdout, "drain");
      pending = "";
    }
  }
  if (format === "json") pending += "]\n";
  if (pending) process.stdout.write(pending);
}
