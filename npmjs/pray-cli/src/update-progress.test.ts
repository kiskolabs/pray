import assert from "node:assert/strict";
import {
  appendFileSync,
  closeSync,
  openSync,
  readFileSync,
  rmSync,
} from "node:fs";
import { join } from "node:path";
import { it } from "node:test";
import { ensureGitRepository } from "pray-core/git/cache.js";
import { quiet, verbose } from "pray-core/output.js";
import { withResolutionSession } from "pray-core/resolve/session.js";
import { runCli } from "./cli/main.js";
import { setup } from "./git-fork.support.js";
import { UpdateFixture } from "./update-fixture.support.js";

for (const flags of [
  ["--latest"],
  ["--latest", "--dry-run"],
  ["sample/files", "--major"],
]) {
  it(`announces a single refresh before Git starts for ${flags.join(" ")}`, (context) => {
    const fixture = new UpdateFixture(
      "~> 1.0",
      flags.includes("--dry-run") ? "nested/catalog" : undefined,
    );
    context.after(() => rmSync(fixture.root, { recursive: true, force: true }));
    fixture.publish("2.0.0");
    const file = join(fixture.root, "trace");
    const fd = openSync(file, "a");
    try {
      const result = fixture.run(["-v", "update", ...flags], fixture.consumer, {
        file,
        fd,
      });
      assert.equal(result.status, 0, readFileSync(file, "utf8").slice(-500));
    } finally {
      closeSync(fd);
    }
    const lines = readFileSync(file, "utf8").split("\n");
    const commands = (command: string) =>
      lines.filter((line) => {
        if (!line.startsWith("{")) return false;
        const event = JSON.parse(line);
        return event.event === "start" && event.argv.includes(command);
      });
    assert.equal(commands("fetch").length, 1);
    assert.equal(commands("archive").length, 1);
    const resolve = lines.indexOf("Resolving packages...");
    const fetch = lines.indexOf("Fetching Git catalog...");
    assert.ok(
      resolve >= 0 &&
        resolve < fetch &&
        fetch < lines.indexOf(commands("fetch")[0]!),
    );
    assert.equal(
      lines.includes("Applying update..."),
      !flags.includes("--dry-run"),
    );
  });
}

it("uses the clone as the refresh and keeps JSON and quiet mode clean", (context) => {
  const fixture = new UpdateFixture("~> 1.0");
  context.after(() => rmSync(fixture.root, { recursive: true, force: true }));
  rmSync(fixture.environment.PRAY_CACHE, { recursive: true });
  const result = fixture.success(["-v", "update", "--latest"]);
  assert.ok(result.stderr.includes("Cloning Git catalog..."));
  assert.ok(!result.stderr.includes("Fetching"));
  const preview = fixture.success([
    "-v",
    "update",
    "--latest",
    "--dry-run",
    "--json",
  ]);
  assert.ok(JSON.parse(preview.stdout).plan_id);
  assert.equal(preview.stderr, "");
  assert.equal(fixture.success(["-q", "-v", "update"]).stderr, "");
});

it("refreshes a Git branch once when planning a latest merge", (context) => {
  const { workspace, cli, commit, locked } = setup();
  context.after(() => rmSync(workspace, { recursive: true, force: true }));
  cli(["install"]);
  const revision = commit("upstream");
  const output = cli(["-v", "update", "--latest"]);
  assert.equal(
    output.split("\n").filter((line) => line === "Fetching Git upstream...")
      .length,
    1,
  );
  assert.equal(locked(), revision);
});

it("shares an unavailable source failure across packages", (context) => {
  const fixture = new UpdateFixture("~> 1.0");
  context.after(() => rmSync(fixture.root, { recursive: true, force: true }));
  appendFileSync(
    join(fixture.consumer, "Prayfile"),
    'pray "sample/missing", source: "dist"\n',
  );
  rmSync(fixture.distribution, { recursive: true });
  const result = fixture.run(["-v", "update"]);
  assert.notEqual(result.status, 0);
  assert.equal(
    result.stderr
      .split("\n")
      .filter((line) => line === "Fetching Git catalog...").length,
    1,
  );
  assert.equal(result.stdout, "");
});

it("restores quiet and verbose settings between embedded CLI runs", async () => {
  const before = [quiet(), verbose()];
  await runCli(["-q", "-v", "version"]);
  assert.deepEqual([quiet(), verbose()], before);
});

it("keeps the selected commit when a second invocation moves the shared cache", (context) => {
  const fixture = new UpdateFixture("~> 1.0");
  const previous = process.env.PRAY_CACHE;
  context.after(() => {
    if (previous === undefined) delete process.env.PRAY_CACHE;
    else process.env.PRAY_CACHE = previous;
    rmSync(fixture.root, { recursive: true, force: true });
  });
  process.env.PRAY_CACHE = fixture.environment.PRAY_CACHE;
  const resolve = (pin?: string) =>
    ensureGitRepository(
      fixture.consumer,
      `file://${fixture.distribution}`,
      !pin,
      pin,
    ).revision;
  const next = withResolutionSession(undefined, () => {
    const initial = resolve();
    fixture.publish("2.0.0");
    const updated = withResolutionSession(undefined, () => resolve());
    assert.notEqual(updated, initial);
    assert.equal(resolve(updated), updated);
    assert.equal(resolve(), initial);
    return updated;
  });
  assert.equal(resolve(), next);
});
