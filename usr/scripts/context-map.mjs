import { parseArgs } from "node:util";
import { lstatSync, readFileSync } from "node:fs";
import { summarize } from "./context-map/trials.mjs";
import { collect, requireValid } from "./context-map/read.mjs";
import { simulate } from "./context-map/simulate.mjs";
import { influence } from "./context-map/influence.mjs";

const usage = `pray analyze --format jsonl | node usr/scripts/context-map.mjs
  [--format json|html] [--case NAME] [--export NAME] [--limit N] [--terms]
  [--base PATH ...] [--add SKILL[,SKILL...] ...] [--trials FILE]
  [--influence FILE [--show-rules]]  Paired edits with optional attention weights
  [--watch FILE]  JSON array of 1–32 exact markers, incompatible with --terms
Use complete word and sentence rows with originals and locations.
Defaults to AGENTS.md plus each skill separately. Keep reports local.
--terms includes normalized words. --show-rules includes original measured segments.
Both may expose confidential data and cannot be combined with --watch.`;

function localJson(path, limit) {
  const stat = lstatSync(path);
  requireValid(stat.isFile() && stat.size <= limit);
  return JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(readFileSync(path)));
}

function select(paths, options) {
  function resolve(name) {
    const exact = paths.indexOf(name);
    if (exact >= 0) return exact;
    const matches = paths.filter(
      (path) => path.endsWith(`/${name}/SKILL.md`) || path === `${name}/SKILL.md`,
    );
    requireValid(matches.length === 1 && /^[\w-]+$/.test(name));
    return paths.indexOf(matches[0]);
  }
  const base = (options.base ?? ["AGENTS.md"]).map(resolve);
  const additions =
    options.add?.map((value) => value.split(",").map(resolve)) ??
    paths.flatMap((path, i) => (/(^|\/)SKILL\.md$/.test(path) && !base.includes(i) ? [[i]] : []));
  const sets = [base, ...additions.map((extra) => [...base, ...extra])];
  requireValid(sets.length <= 65 && new Set(sets.map((set) => set.join(","))).size === sets.length);
  for (const set of sets) requireValid(set.length <= 32 && new Set(set).size === set.length);
  return sets;
}

async function main() {
  const string = { type: "string" },
    list = { ...string, multiple: true },
    flag = { type: "boolean" };
  const { values: options } = parseArgs({
    options: {
      base: list,
      add: list,
      case: string,
      export: string,
      limit: string,
      format: string,
      terms: flag,
      help: flag,
      trials: string,
      influence: string,
      "show-rules": flag,
      watch: string,
    },
  });
  if (options.help) return console.log(usage);
  const limit = Number(options.limit ?? 10);
  requireValid(limit >= 1 && limit <= 100 && Number.isInteger(limit));
  requireValid(["json", "html"].includes(options.format ?? "json"));
  if (options.watch !== undefined) {
    requireValid(!options.terms);
    const markers = localJson(options.watch, 65536);
    requireValid(Array.isArray(markers) && markers.length > 0 && markers.length <= 32);
    requireValid(
      markers.every((item) => typeof item === "string" && item.trim() && item.length <= 512),
    );
    options.markers = markers;
  }
  const showRules = options["show-rules"];
  requireValid(!showRules || (options.influence !== undefined && options.watch === undefined));
  const measure =
    options.influence === undefined
      ? undefined
      : (corpus) => influence(localJson(options.influence, 1024 * 1024), corpus, showRules);
  const data = await collect(process.stdin, options, measure);
  const sets = select(data.paths, options);
  const weights = data.paths.map(() => 0);
  for (const { hits } of data.terms) for (const [doc] of hits) weights[doc]++;
  requireValid(sets.flat().reduce((sum, doc) => sum + weights[doc], 0) <= 1500000);
  let trials;
  if (options.trials !== undefined) {
    trials = summarize(localJson(options.trials, 16 * 1024 * 1024));
  }
  if (options.format === "html") {
    const { html } = await import("./context-map/html.mjs");
    process.stdout.write(html(data, sets, limit, trials));
    return;
  }
  const scenarios = sets.map((set) => simulate(data, set, limit, sets[0]));
  process.stdout.write(
    `${JSON.stringify({ paths: data.paths, scenarios, trials, influence: data.influence })}\n`,
  );
}

main().catch(() => {
  console.error(
    `Context map failed. Check the complete JSONL export, selected paths, case, measurements and limits.\n${usage}`,
  );
  process.exitCode = 1;
});
