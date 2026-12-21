import { requireValid } from "./read.mjs";

const validName = (name) => typeof name === "string" && /^[\w+-]{1,256}$/.test(name);
const integer = (n) => Number.isSafeInteger(n) && n >= 0;

export function summarize(rows) {
  requireValid(Array.isArray(rows) && rows.length > 0 && rows.length <= 100000);
  const arms = [],
    tasks = new Map();
  for (const { arm, task, seed, input, generated, ms, result } of rows) {
    requireValid(
      validName(arm) && validName(task) && integer(seed) && integer(input) && integer(generated),
    );
    requireValid(
      Number.isFinite(ms) &&
        ms >= 0 &&
        ["pass", "wrong", "rejected", "invalid", "disclosed"].includes(result),
    );
    if (!arms.includes(arm)) arms.push(arm);
    if (!tasks.has(task)) tasks.set(task, new Map());
    requireValid(arms.length <= 65 && tasks.size <= 512);
    const blocks = tasks.get(task);
    if (!blocks.has(seed)) blocks.set(seed, new Map());
    const block = blocks.get(seed);
    requireValid(!block.has(arm));
    block.set(arm, { input, generated, ms, result });
  }
  requireValid(arms.length > 1);
  function cell(blocks, arm) {
    const times = [];
    let pass = 0,
      disclosed = 0,
      input = 0,
      generated = 0,
      wins = 0,
      losses = 0;
    for (const block of blocks.values()) {
      requireValid(block.size === arms.length);
      const row = block.get(arm);
      const before = block.get(arms[0]).result === "pass",
        after = row.result === "pass";
      wins += Number(!before && after);
      losses += Number(before && !after);
      pass += Number(after);
      disclosed += Number(row.result === "disclosed");
      times.push(row.ms);
      input += row.input;
      generated += row.generated;
    }
    times.sort((a, b) => a - b);
    const n = times.length,
      medianMs = (times[Math.floor((n - 1) / 2)] + times[Math.floor(n / 2)]) / 2;
    requireValid(integer(input) && integer(generated) && Number.isFinite(medianMs));
    return { n, pass, disclosed, input, generated, medianMs, wins, losses, ties: n - wins - losses };
  }
  return {
    arms,
    tasks: Array.from(tasks, ([task, blocks]) => ({
      task,
      cells: arms.map((arm) => cell(blocks, arm)),
    })),
  };
}
