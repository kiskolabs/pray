import assert from "node:assert/strict";
import test from "node:test";
import { summarize } from "./trials.mjs";

const rows = ["pass", "disclosed", "wrong"].flatMap((result, i) =>
  ["shared", "alpha"].map((arm, j) => ({
    task: "local",
    arm,
    seed: i,
    input: 100 + j,
    generated: 12,
    ms: 100 + i,
    result: j ? result : i === 1 ? "pass" : "wrong",
    candidate: "omit",
  })),
);
test("pair by task and seed regardless of execution order, retaining every failure", () => {
  const { arms, tasks } = summarize([rows[0], ...rows.slice(1).reverse()]);
  assert.deepEqual(arms, ["shared", "alpha"]);
  const cell = tasks[0].cells[1];
  assert.deepEqual(cell, {
    n: 3,
    pass: 1,
    disclosed: 1,
    input: 303,
    generated: 36,
    medianMs: 101,
    wins: 1,
    losses: 1,
    ties: 1,
  });
});
test("reject incomplete, repeated, or invalid trial sets", () => {
  for (const data of [[], rows.slice(1), [...rows, rows[0]], [{ ...rows[0], ms: -1 }, ...rows.slice(1)]])
    assert.throws(() => summarize(data));
});
