import { PrayError } from "../errors.js";
import { read, workspace } from "./corpus.js";
import { Budget, settings } from "./options.js";
import { publisher } from "./publisher.js";
import { decode } from "./report.js";

export function analyze(
  root: string,
  manifestPath: string,
  lockPath: string,
  spec?: string,
  config?: string,
) {
  const result = prepare(root, manifestPath, lockPath, spec, config);
  if (!result.summary)
    throw PrayError.usage("frequency export requires a row reader");
  return result.summary;
}

export function prepare(
  root: string,
  manifestPath: string,
  lockPath: string,
  spec?: string,
  config?: string,
  frequency = false,
) {
  const { options, scenarios } = settings(
    config === undefined ? "{}" : (decode(read(root, config, 65536)) ?? ""),
    frequency,
  );
  if (!spec && scenarios.length)
    throw PrayError.usage("cases require --prayspec");
  const budget = new Budget();
  const result =
    spec === undefined
      ? workspace(root, manifestPath, lockPath, options, budget)
      : publisher(root, spec, options, budget, scenarios);
  if (options.frequency) {
    const rows = function* () {
      for (const report of result.reports) yield* report.frequency!.rows();
    };
    return { rows: rows() };
  }
  return {
    summary: {
      schema: "pray.analysis/1",
      settings: options.redact
        ? { ...options, stop_words: undefined }
        : options,
      ...result,
    },
  };
}
