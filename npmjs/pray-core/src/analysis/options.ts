import { PrayError } from "../errors.js";
import { argument, type Binds } from "../inputs.js";
import { isPraySymbolKey } from "../substitute.js";

export interface Scenario {
  name: string;
  binds?: Binds;
  exports?: string[];
}
const defaults = {
  modules: [
    "words",
    "sentences",
    "diversity",
    "phrases",
    "duplicates",
    "keywords",
  ],
  top: 20,
  window: 100,
  long_sentence: 30,
  ngram: 2,
  numbers: false,
  case_sensitive: false,
  redact: false,
  stop_words: [] as string[],
};
export type Settings = typeof defaults & {
  frequency?: ReturnType<typeof frequencyOptions>;
};

function frequencyOptions(raw: unknown, ngram: number) {
  const base = {
    units: ["words", "sentences", "phrases"],
    ngrams: [ngram],
    limit: null as number | null,
    min_count: 1,
    min_words: 1,
    order: "frequency",
    max_count: null as number | null,
    locations: true,
    originals: true,
  };
  if (!record(raw) || Object.keys(raw).some((k) => !Object.hasOwn(base, k)))
    invalid();
  const options = { ...base, ...raw };
  const positive = (n: number) => Number.isInteger(n) && n >= 1 && n <= 250000;
  if (
    !selection(options.units) ||
    options.units.some((k) => !base.units.includes(k)) ||
    !Array.isArray(options.ngrams) ||
    !options.ngrams.length ||
    new Set(options.ngrams).size !== options.ngrams.length ||
    options.ngrams.some((n) => !Number.isInteger(n) || n < 2 || n > 5) ||
    !positive(options.min_count) ||
    !positive(options.min_words) ||
    !["frequency", "excess_words"].includes(options.order) ||
    (options.max_count !== null &&
      (!positive(options.max_count) ||
        options.max_count < options.min_count)) ||
    (options.limit !== null && !positive(options.limit)) ||
    typeof options.locations !== "boolean" ||
    typeof options.originals !== "boolean"
  )
    invalid();
  return options;
}
function invalid(): never {
  throw PrayError.usage("invalid analysis configuration");
}
function record(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === "object" && !Array.isArray(value);
}
function strings(value: unknown): value is string[] {
  return Array.isArray(value) && value.every((v) => typeof v === "string");
}
function selection(value: unknown): value is string[] {
  return (
    strings(value) && value.length > 0 && new Set(value).size === value.length
  );
}
function scenario(item: unknown): Scenario {
  if (
    !record(item) ||
    Object.keys(item).some((k) => !["name", "exports", "binds"].includes(k))
  )
    invalid();
  if (
    typeof item.name !== "string" ||
    !isPraySymbolKey(item.name) ||
    item.name.length > 64
  )
    invalid();
  if ("exports" in item && !selection(item.exports)) invalid();
  if (
    "binds" in item &&
    (!record(item.binds) ||
      Object.entries(item.binds).some(
        ([k, v]) => !isPraySymbolKey(k) || !argument(v),
      ))
  )
    invalid();
  return item as unknown as Scenario;
}
export function settings(raw: string, forceFrequency = false) {
  let data: unknown;
  try {
    data = JSON.parse(raw);
  } catch {
    invalid();
  }
  if (!record(data)) invalid();
  const { cases, frequency, ...rest } = data;
  if (Object.keys(rest).some((k) => !Object.hasOwn(defaults, k))) invalid();
  const options: Settings = { ...defaults, ...rest };
  if (
    !selection(options.modules) ||
    options.modules.some((m) => !defaults.modules.includes(m)) ||
    !strings(options.stop_words)
  )
    invalid();
  if (
    ![options.redact, options.case_sensitive, options.numbers].every(
      (v) => typeof v === "boolean",
    )
  )
    invalid();
  function inRange(n: number, min: number, max: number) {
    return Number.isInteger(n) && n >= min && n <= max;
  }
  if (
    !inRange(options.top, 1, 100) ||
    !inRange(options.ngram, 2, 5) ||
    !inRange(options.window, 1, 10000) ||
    !inRange(options.long_sentence, 1, 10000)
  )
    invalid();
  if (cases !== undefined && (!Array.isArray(cases) || !cases.length))
    invalid();
  if (Array.isArray(cases) && cases.length > 32) limit();
  const scenarios: Scenario[] = (cases ?? []).map(scenario);
  if (new Set(scenarios.map((c) => c.name)).size !== scenarios.length)
    invalid();
  if (forceFrequency || frequency !== undefined) {
    if (options.redact) invalid();
    options.frequency = frequencyOptions(
      frequency === undefined ? {} : frequency,
      options.ngram,
    );
  }
  return { options, scenarios };
}

export const maxBytes = 8 * 1024 * 1024;
export function limit(): never {
  throw PrayError.render(
    "analysis limit exceeded; select fewer exports or cases",
  );
}
export class Budget {
  remaining = maxBytes;
  files = 0;
  tokens = 0;
  accept(size: number) {
    this.remaining -= size;
    if (this.remaining < 0 || ++this.files > 512) limit();
  }
}
