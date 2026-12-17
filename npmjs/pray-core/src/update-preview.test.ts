import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { it } from "node:test";
import { canonicalPlan, planId } from "./update-preview.js";

for (const name of ["actions", "empty"]) {
  it(`matches the ${name} plan vector`, () => {
    const read = (file: string) =>
      readFileSync(
        new URL(
          `../../../fixtures/update-preview/${name}/${file}`,
          import.meta.url,
        ),
        "utf8",
      );
    const plan = JSON.parse(read("input.json"));
    assert.equal(canonicalPlan(plan), read("canonical.json"));
    assert.equal(planId(plan), read("plan").trim());
  });
}

import { updateDiff } from "./resolve/update-diff.js";

function display(
  entries: Record<string, string>,
  before = new Map<string, Buffer>(),
) {
  const after = new Map(
    Object.entries(entries).map(([name, value]) => [name, Buffer.from(value)]),
  );
  const gitForkChanges = {
    before,
    base: new Map(),
    after,
    upstream: after,
    lineMerged: [],
    specBefore: Buffer.alloc(0),
    specPath: "spec",
  };
  return updateDiff({
    packages: [{ gitForkChanges }],
  });
}
it("counts whole omitted files inside the byte budget", () => {
  const size = 65536 - Buffer.byteLength(display({ a: "x\n" }));
  const result = display({ a: `${"x".repeat(size)}\n`, b: "extra" });
  assert.ok(Buffer.byteLength(result) <= 65536);
  assert.ok(result.includes("file diffs omitted"));
});
it("escapes controls, marks missing LF and describes binary files", () => {
  const result = display({ a: "x\r\nlast", b: "\0" });
  for (const part of [
    "--- /dev/null",
    "+x\\u000d",
    "\\ No newline at end of file",
    "Binary file b: replaced",
  ])
    assert.ok(result.includes(part));
});

it("shows a small change between large unchanged sections", () => {
  const padding = "a\n".repeat(70000);
  const old = Buffer.from(`${padding}old\n${padding}`);
  const result = display(
    { a: `${padding}new\n${padding}` },
    new Map([["a", old]]),
  );
  assert.ok(result.includes("@@ -70001,1 +70001,1 @@\n-old\n+new\n"));
});
