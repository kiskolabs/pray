import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { passages, overlap, differences, literalDiff } from "./passages.mjs";
import { characters, repeats, prose } from "./signals.mjs";
import { standard } from "./inventory.mjs";

const doc = (text) => ({ path: "AGENTS.md", text, compose: true });

test("input offsets survive markup, a supplementary symbol and a numeric difference", () => {
  const docs = [doc("<!-- pray:abcdef -->\n🐈. Wait 5 seconds. Wait 6 seconds.\nWait 5 seconds.")];
  const result = repeats(docs);
  assert.deepEqual(result.groups[0].at, [
    [0, 2, 4],
    [0, 2, 20],
    [0, 3, 1],
  ]);
  assert.equal(result.groups[0].spellings, 2);
  assert.equal(result.groups[0].weight, 4);
  assert.deepEqual(result.first20, standard(docs).total.duplicates);
});

test("preserve invisible characters and comparison operators through review", () => {
  const result = characters([doc("e\u0301\u200b\u202e<=５")]);
  assert.equal(result.graphemes, 6);
  assert.equal(result.nfc, 1);
  assert.equal(result.nfkc, 1);
  assert.equal(result.invisible.length, 2);
  assert.equal(result.operators["<="], 1);
  assert.deepEqual(differences("Never retry if n < 5.", "Retry unless n > 6."), [
    "negation",
    "condition",
    "number",
    "exception",
    "operator",
  ]);
});

test("each distinct shingle contributes once even for repeated rows and phrases", () => {
  const x = "a b c d ".repeat(3).trim();
  const y = `${x} e f g h i j k l`;
  const lines = passages([doc([x, y, x, "short"].join("\n"))]);
  assert.equal(lines.length, 2);
  assert.equal(lines[0].at.length, 2);
  const result = overlap(lines, 4);
  assert.equal(result.shared, 1);
  assert.equal(result.extra, 1);
  assert.equal(result.pairs[0].common, 4);
  assert.equal(result.pairs[0].containment, 1);
  assert.equal(result.pairs[0].jaccard, 1 / 3);
});

test("repeated starters stop at file boundaries", () => {
  assert.equal(prose([doc("Run this. Run that."), doc("Run it.")]).runs.length, 0);
  assert.equal(prose([doc("Run this. Run that. Run it.")]).runs.length, 1);
});

test("literal review preserves changed flags, operators, numbers and case", () => {
  const a = "🐈 Keep userID < 5 --locked now.",
    b = "🐈 Keep userid > 6 locked now.";
  const delta = literalDiff(a, b);
  assert.deepEqual(delta, { start: 11, before: "ID < 5 --", after: "id > 6 " });
  const controls = JSON.parse(
    readFileSync("testdata/shared/analysis/multilingual/protected-rules.json", "utf8"),
  );
  for (const [, , left, right] of controls) {
    const { start, before, after } = literalDiff(left, right);
    const chars = Array.from(left);
    assert.notEqual(before, after);
    assert.equal(
      [...chars.slice(0, start), after, ...chars.slice(start + Array.from(before).length)].join(""),
      right,
    );
  }
});

test("review every loaded occurrence, including flags outside a phrase span", async () => {
  const { review } = await import("./loaded-review.mjs");
  const a = doc("🐈. Use --limit <= 5 now.\nUse --limit <= 5 now.");
  const b = { path: "user", text: "Use limit >= 6 now." };
  const report = review([a, b]);
  assert.equal(report.sentences.groups, 1);
  assert.equal(report.sentences.locations, 3);
  assert.equal(report.sentences.different, 1);
  assert.equal(report.sentences.crossDocument, 1);
  assert.deepEqual(report.sentences.changes, {
    number: 1,
    flag: 1,
    operator: 1,
  });
  assert.equal(review([a]).sentences.different, 0);
  const clipped = review([doc("--dry run\n dry run")]).phrases;
  assert.equal(clipped.different, 0);
  assert.equal(clipped.lineChanges.flag, 1);
  assert.equal(clipped.changes.flag, 0);
  assert.ok(!JSON.stringify(report).includes("limit"));
});

test("two distinct installed spellings must occur together in the same request", async () => {
  const { review, variants } = await import("./loaded-review.mjs");
  const baseline = variants([doc("Wait 5 seconds. Wait 6 seconds. Wait 7 seconds.")]);
  const first = review([doc("Wait 5 seconds. Wait 5 seconds. Wait 8 seconds.")], baseline);
  assert.equal(first.sentences.coLoaded, 0);
  const second = review([doc("Wait 7 seconds. Wait 6 seconds.")], baseline);
  assert.equal(second.sentences.coLoaded, 1);
});
