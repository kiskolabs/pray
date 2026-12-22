import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { standard } from "../prayer-corpus/inventory.mjs";
import { prepare } from "../../../npmjs/pray-core/dist-test/analysis/index.js";

const source = "Choose 5. Choose 6.\nChoose 5.";
const rows = standard([{ path: "AGENTS.md", text: source }], {
  frequency: { units: ["words", "sentences"] },
}).frequency.rows();
const input = Array.from(rows, (row) => JSON.stringify(row)).join("\n");
function rule(text, line, column) {
  return {
    path: "AGENTS.md",
    export: null,
    line,
    column,
    tokens: 4,
    sha256: createHash("sha256").update(text).digest("hex"),
  };
}
const rules = [rule("Choose 6.", 1, 11), rule("Choose 5.", 2, 1)];
const task = {
  task: "number",
  expected: "B",
  input: 20,
  before: 0.75,
  after: [0.25, 0.875],
  attention: [0.125, 0],
};
const study = {
  schema: "pray.influence/1",
  report: "study",
  model: "test",
  order: "AB",
  rules,
  tasks: [task],
};

test("import the recorded Qwen experiment from a real publisher export", () => {
  const fixture = "testdata/shared/analysis/influence";
  const { rows } = prepare(
    process.cwd(),
    "Prayfile",
    "Prayfile.lock",
    join(fixture, "rules.prayspec"),
    undefined,
    true,
  );
  const file = join(fixture, "study.json");
  const args = ["usr/scripts/context-map.mjs", "--base", "rules.txt", "--influence", file];
  const result = spawnSync(process.execPath, args, {
    input: Array.from(rows, (row) => JSON.stringify(row)).join("\n"),
    encoding: "utf8",
  });
  assert.equal(result.status, 0, result.stderr);
  const { influence } = JSON.parse(result.stdout);
  const patch = influence.tasks.find((t) => t.task === "patch");
  assert.equal(patch.before, "B");
  assert.deepEqual(
    patch.cells.map((c) => c.after),
    ["A", "B", "B"],
  );
  assert.ok(patch.cells[0].attention < 0.06 && patch.cells[0].delta < -0.95);
});

function run(t, data, ...args) {
  const dir = mkdtempSync(join(tmpdir(), "map-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  const file = join(dir, "study.json");
  writeFileSync(file, JSON.stringify(data));
  return spawnSync(
    process.execPath,
    ["usr/scripts/context-map.mjs", "--influence", file, ...args],
    { input, encoding: "utf8" },
  );
}

test("link literal occurrences in prompt order and separate attention from changing the answer", (t) => {
  const result = run(t, study);
  assert.equal(result.status, 0, result.stderr);
  const { influence } = JSON.parse(result.stdout);
  assert.deepEqual(influence.rules, [
    { at: [0, 1, 11], tokens: 4 },
    { at: [0, 2, 1], tokens: 4 },
  ]);
  assert.deepEqual(influence.tasks[0], {
    task: "number",
    expected: "B",
    input: 20,
    before: "A",
    probability: 0.25,
    cells: [
      { attention: 0.125, after: "B", delta: 0.5 },
      { attention: 0, after: "A", delta: -0.125 },
    ],
  });
  assert.equal(result.stdout.includes("Choose"), false);
  assert.equal(result.stdout.includes(rules[0].sha256), false);
});

test("show only selected originals on request and preserve missing attention and ties", (t) => {
  const data = {
    ...study,
    tasks: [{ ...task, expected: "A", attention: undefined, after: [0.5, 1] }],
  };
  const result = run(t, data, "--show-rules");
  assert.equal(result.status, 0, result.stderr);
  const { influence } = JSON.parse(result.stdout);
  assert.deepEqual(
    influence.rules.map((r) => r.text),
    ["Choose 6.", "Choose 5."],
  );
  assert.deepEqual(influence.tasks[0].cells[0], { after: "tie", delta: -0.25 });
  assert.notEqual(
    run(t, data, "--watch", "testdata/shared/analysis/watch.json", "--show-rules").status,
    0,
  );
});

test("reject mismatched exports, stale literals, duplicate or unpaired observations and invalid mass", (t) => {
  for (const patch of [
    { report: "applied" },
    { schema: "unknown" },
    { rules: [rules[0], rules[0]] },
    ...[{ column: 1 }, { line: 7 }, { export: "other" }, { tokens: 18 }, { path: "other.md" }].map(
      (change) => ({ rules: [{ ...rules[0], ...change }, rules[1]] }),
    ),
    { tasks: [task, task] },
    { tasks: [] },
    ...[
      { attention: [0.6, 0.5] },
      { attention: [0] },
      { after: [0] },
      { before: null },
      { after: [0, 2] },
      { expected: "C" },
    ].map((change) => ({ tasks: [{ ...task, ...change }] })),
  ]) {
    const result = run(t, { ...study, ...patch });
    assert.notEqual(result.status, 0, JSON.stringify(patch));
    assert.equal(result.stdout, "");
    assert.equal(result.stderr.includes("Choose"), false);
  }
});
