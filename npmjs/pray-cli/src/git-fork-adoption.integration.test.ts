import assert from "node:assert/strict";
import { existsSync, mkdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { setup } from "./git-fork.support.js";

test("refuses an edited copy on first import and names the steps that adopt it", (context) => {
  const { workspace, project, cli } = setup();
  context.after(() => rmSync(workspace, { recursive: true, force: true }));
  const mapped = join(project, "fork/vendor/review");
  mkdirSync(mapped, { recursive: true });
  writeFileSync(join(mapped, "SKILL.md"), "Preexisting local skill.\n");
  const output = cli(["install"], false);
  for (const snippet of [
    "while importing",
    "vendor/review/SKILL.md",
    "To adopt an edited copy, pin `commit:` to the revision it came from",
    "move fork/vendor/review aside, run `pray install`, replace fork/vendor/review with your copy",
    "remove the files it lacks from `spec.files`, and run `pray install` again",
  ]) {
    assert.ok(output.includes(snippet), output);
  }
  assert.equal(existsSync(join(project, "Prayfile.lock")), false);
});
