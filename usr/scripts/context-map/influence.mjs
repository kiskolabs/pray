import { createHash } from "node:crypto";
import { requireValid } from "./read.mjs";

const name = (value) => typeof value === "string" && /^[\w.+-]{1,128}$/.test(value);
const positive = (value) => Number.isSafeInteger(value) && value > 0;
const probability = (value) => Number.isFinite(value) && value >= 0 && value <= 1;
const choice = (value) => (value === 0.5 ? "tie" : value > 0.5 ? "A" : "B");

function locate(rules, { paths, exports, sentences }, showRules) {
  requireValid(Array.isArray(rules) && rules.length > 0 && rules.length <= 64);
  const pending = new Map();
  const result = rules.map(({ path, line, column, export: source, tokens, sha256 }) => {
    const doc = paths.indexOf(path);
    requireValid(doc >= 0 && exports.get(path) === source && positive(line) && positive(column));
    requireValid(positive(tokens) && tokens <= 250000);
    const at = [doc, line, column];
    const rule = { at, tokens };
    pending.set(at.join("/"), { rule, sha256 });
    return rule;
  });
  requireValid(pending.size === rules.length);
  let bytes = 0;
  for (const { hits, forms } of sentences) {
    for (const [doc, line, column, variant] of hits) {
      const key = [doc, line, column].join("/");
      const match = pending.get(key);
      if (!match) continue;
      const text = forms[variant];
      bytes += Buffer.byteLength(text);
      requireValid(bytes <= 8 * 1024 * 1024);
      requireValid(createHash("sha256").update(text).digest("hex") === match.sha256);
      if (showRules) match.rule.text = text;
      pending.delete(key);
    }
    if (!pending.size) break;
  }
  requireValid(!pending.size);
  return result;
}

export function influence(study, corpus, showRules) {
  const { schema, report, model, order, tasks } = study;
  requireValid(schema === "pray.influence/1" && report === corpus.report);
  requireValid(name(model) && ["AB", "BA"].includes(order));
  const rules = locate(study.rules, corpus, showRules);
  const tokens = rules.reduce((sum, rule) => sum + rule.tokens, 0);
  const vector = (values) =>
    Array.isArray(values) && values.length === rules.length && values.every(probability);
  requireValid(Array.isArray(tasks) && tasks.length > 0 && tasks.length <= 128);
  const seen = new Set();
  const results = tasks.map(({ task, input, expected, before, after, attention }) => {
    requireValid(name(task) && !seen.has(task) && ["A", "B"].includes(expected));
    seen.add(task);
    requireValid(positive(input) && input >= tokens && probability(before) && vector(after));
    if (attention !== undefined) {
      requireValid(
        vector(attention) && attention.reduce((sum, value) => sum + value, 0) <= 1 + 1e-6,
      );
    }
    const sign = expected === "A" ? 1 : -1;
    return {
      task,
      input,
      expected,
      before: choice(before),
      probability: sign === 1 ? before : 1 - before,
      cells: after.map((value, i) => ({
        after: choice(value),
        delta: sign * (value - before),
        attention: attention?.[i],
      })),
    };
  });
  return { model, order, rules, tasks: results };
}
