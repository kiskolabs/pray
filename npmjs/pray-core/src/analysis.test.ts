import assert from "node:assert/strict";
import { it } from "node:test";
import { fileURLToPath } from "node:url";
import { analyze, prepare } from "./analysis/index.js";

it("respects document boundaries and alphabetic marks", () => {
  const root = fileURLToPath(
    new URL("../../../testdata/shared/analysis/", import.meta.url),
  );
  const result = analyze(root, root, root, "sample.prayspec", "options.json");
  const docs = result.reports[0]!.documents;
  assert.equal(docs.length, 3);
  assert.equal((docs[0]!.diversity as { mattr: number }).mattr, 0);
  assert.equal((docs[1]!.diversity as { mattr: number }).mattr, 0.777778);
  assert.equal(docs[2]!.tokens, 4);
  assert.deepEqual((docs[2]!.words as { top: unknown }).top, [
    ["25", 2],
    ["اَب", 2],
  ]);
});

it("ranks overlapping windows independently by width", () => {
  const root = fileURLToPath(
    new URL("../../../testdata/shared/analysis/", import.meta.url),
  );
  const { rows } = prepare(
    root,
    root,
    root,
    "sample.prayspec",
    "frequency.json",
  );
  assert.ok(rows);
  const phrases = [...rows].filter((r) => r.unit === "phrases");
  assert.deepEqual(
    phrases.map((r) => [r.normalized, r.total]),
    [
      ["one one", 3],
      ["one two", 3],
      ["two one", 3],
      ["one one two", 2],
      ["one two one", 2],
      ["one one two one", 1],
    ],
  );
});
