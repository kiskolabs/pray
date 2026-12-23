import assert from "node:assert/strict";
import {
  existsSync,
  mkdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { join } from "node:path";
import { type TestContext, test } from "node:test";
import { history, setup } from "./git-fork.support.js";
import { runGit } from "./package-upstream.support.js";

function editedProject(context: TestContext) {
  const fork = setup();
  context.after(() => rmSync(fork.workspace, { recursive: true, force: true }));
  const mapped = join(fork.project, "fork/vendor/review");
  mkdirSync(mapped, { recursive: true });
  writeFileSync(join(mapped, "SKILL.md"), history.independent_local_edit);
  return { ...fork, mapped, spec: join(fork.project, "fork/fork.prayspec") };
}

test("refuses an edited copy on first import and names install --adopt", (context) => {
  const { project, cli } = editedProject(context);
  const output = cli(["install"], false);
  for (const snippet of [
    "while importing",
    "vendor/review/SKILL.md",
    "To adopt an edited copy, pin `commit:` to the revision it came from and run `pray install --adopt`",
  ]) {
    assert.ok(output.includes(snippet), output);
  }
  assert.equal(existsSync(join(project, "Prayfile.lock")), false);
});

test("adopts an edited copy on a commit pin and keeps its deleted file deleted", (context) => {
  const { origin, mapped, spec, cli, locked } = editedProject(context);
  const base = runGit(origin, "rev-parse", "HEAD").trim();
  writeFileSync(
    spec,
    readFileSync(spec, "utf8").replace('branch: "main"', `commit: "${base}"`),
  );
  cli(["install", "--adopt"]);
  cli(["verify"]);
  assert.equal(
    readFileSync(join(mapped, "SKILL.md"), "utf8"),
    history.independent_local_edit,
  );
  assert.equal(existsSync(join(mapped, "details.md")), false);
  assert.ok(!readFileSync(spec, "utf8").includes("details.md"));
  assert.equal(locked(), base);
});

test("refuses install --adopt on a branch pin when mapped files exist", (context) => {
  const { project, cli } = editedProject(context);
  const output = cli(["install", "--adopt"], false);
  assert.ok(
    output.includes("`--adopt` needs a `commit:` pin for sample/fork"),
    output,
  );
  assert.equal(existsSync(join(project, "Prayfile.lock")), false);
});
