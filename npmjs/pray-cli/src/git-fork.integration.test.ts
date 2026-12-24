import assert from "node:assert/strict";
import {
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  renameSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { join } from "node:path";
import { test } from "node:test";
import { unpackPraypkg } from "pray-core/archive/praypkg.js";
import { cacheKey } from "pray-core/git/paths.js";
import { parsePackageSpec } from "pray-core/package-spec/index.js";
import { history, setup } from "./git-fork.support.js";
import { addLicense } from "./license.support.js";
import { runGit } from "./package-upstream.support.js";

test("rejects credentials in Git declarations before contacting the origin", (context) => {
  const { workspace, project, cache, cli } = setup();
  context.after(() => rmSync(workspace, { recursive: true, force: true }));
  const path = join(project, "fork/fork.prayspec");
  writeFileSync(
    path,
    readFileSync(path, "utf8").replace(
      /file:\/\/[^"]+/,
      "https://placeholder@pray-git.f1a7c92e/skills.git",
    ),
  );
  const output = cli(["install"], false);
  assert.match(output, /Git upstream URL must omit credentials/);
  assert.doesNotMatch(output, /placeholder/);
  assert.equal(existsSync(join(cache, "git")), false);
});

test("imports and updates a Git fork while preserving local edits", (context) => {
  const { workspace, origin, project, cli, commit, locked } = setup();
  context.after(() => rmSync(workspace, { recursive: true, force: true }));
  cli(["plan"]);
  const mapped = join(project, "fork/vendor/review/SKILL.md");
  assert.equal(existsSync(mapped), false);
  cli(["install"]);
  assert.equal(readFileSync(mapped, "utf8"), history.base["SKILL.md"]);
  const base = locked();
  runGit(origin, "commit", "--allow-empty", "-m", "same tree");
  assert.match(cli(["outdated", "--remote"]), /All packages up to date/);
  cli(["update"]);
  assert.equal(locked(), base);
  const next = commit("upstream");
  writeFileSync(mapped, history.independent_local_edit);
  cli(["install"]);
  assert.equal(locked(), base);
  assert.ok(cli(["outdated", "--remote"]).includes(next));
  const preview = cli(["update", "sample/fork", "--dry-run", "--diff"]);
  assert.ok(preview.includes("-Original details.\n+Revised details."));
  const id = preview.trim().split("plan: ").at(-1) ?? "";
  assert.match(id, /^[a-f0-9]{24}$/);
  assert.ok(
    cli(["update", "sample/fork", "--dry-run", "--expect", id]).includes(id),
  );
  const local = join(project, "fork/local.md");
  const original = readFileSync(local);
  writeFileSync(local, "local edit");
  assert.ok(
    cli(["update", "sample/fork", "--expect", id, "--dry-run"], false).includes(
      id,
    ),
  );
  writeFileSync(local, original);
  const stale = "0".repeat(24);
  const mismatch = cli(["update", "sample/fork", "--expect", stale], false);
  assert.ok(mismatch.includes(id) && mismatch.includes(stale));
  assert.equal(locked(), base);
  const output = cli(["update", "sample/fork", "--expect", id]);
  const group = output
    .split("\n")
    .find((line) => line.includes("line-merged:"));
  assert.ok(group && group.includes("vendor/review/SKILL.md"), output);
  assert.ok(!group.includes("details.md"), output);
  assert.equal(readFileSync(mapped, "utf8"), history.merged);
  assert.equal(locked(), next);
});

test("imports into an origin cache that omits commit blobs", (context) => {
  const { workspace, origin, project, cache, cli } = setup();
  context.after(() => rmSync(workspace, { recursive: true, force: true }));
  runGit(origin, "config", "uploadpack.allowFilter", "true");
  const url = `file://${origin}`;
  const repositories = join(cache, "git");
  mkdirSync(repositories, { recursive: true });
  runGit(
    project,
    "clone",
    "--bare",
    "--filter=blob:none",
    url,
    join(repositories, cacheKey(url)),
  );
  cli(["install"]);
  rmSync(origin, { recursive: true, force: true });
  cli(["install", "--offline", "--frozen"]);
});

test("peels annotated tags and accepts unrelated history only with a full commit pin", (context) => {
  const { workspace, origin, project, cli, commit, locked } = setup();
  context.after(() => rmSync(workspace, { recursive: true, force: true }));
  const spec = join(project, "fork/fork.prayspec");
  writeFileSync(
    spec,
    readFileSync(spec, "utf8").replace('branch: "main"', 'tag: "review"'),
  );
  runGit(
    origin,
    "-c",
    "tag.gpgSign=false",
    "tag",
    "-a",
    "review",
    "-m",
    "base",
  );
  cli(["install"]);
  const base = locked();
  runGit(origin, "checkout", "--orphan", "replacement");
  const next = commit("upstream");
  runGit(
    origin,
    "-c",
    "tag.gpgSign=false",
    "tag",
    "-f",
    "-a",
    "review",
    "-m",
    "replacement",
  );
  assert.match(cli(["update"], false), /does not descend from locked commit/);
  assert.equal(locked(), base);

  writeFileSync(
    spec,
    readFileSync(spec, "utf8").replace('tag: "review"', `rev: "${next}"`),
  );
  cli(["update"]);
  assert.equal(locked(), next);
});

test("recovers the exact base from a bundle without changing the project", (context) => {
  const { workspace, origin, project, cache, cli, commit, locked } = setup();
  context.after(() => rmSync(workspace, { recursive: true, force: true }));
  cli(["install"]);
  const base = locked();
  const backup = join(workspace, "backup.bundle");
  runGit(origin, "bundle", "create", backup, "main");
  runGit(origin, "checkout", "--orphan", "replacement");
  commit("upstream");
  runGit(
    origin,
    "bundle",
    "create",
    join(workspace, "wrong.bundle"),
    "replacement",
  );
  const snapshot = () =>
    [
      "Prayfile.lock",
      "fork/fork.prayspec",
      "fork/vendor/review/SKILL.md",
      "AGENTS.md",
    ].map((path) => readFileSync(join(project, path)));
  const before = snapshot();
  cli(
    ["upstream", "recover", "sample/fork", "--from", "../wrong.bundle"],
    false,
  );
  rmSync(cache, { recursive: true, force: true });
  cli(["upstream", "recover", "sample/fork"]);
  cli(["clean"]);
  const repositories = join(cache, "git");
  runGit(
    join(repositories, readdirSync(repositories)[0]!),
    "gc",
    "--prune=now",
  );
  renameSync(origin, join(workspace, "backup-repo"));
  cli(["install", "--offline", "--frozen"]);
  rmSync(cache, { recursive: true, force: true });
  cli(["upstream", "recover", "sample/fork", "--from", "../backup-repo"]);
  rmSync(cache, { recursive: true, force: true });
  const failure = cli(["install", "--offline"], false);
  assert.ok(base && failure.includes(base));
  assert.match(failure, /pray upstream recover sample\/fork/);
  cli(["upstream", "recover", "sample/fork", "--from", "../backup.bundle"]);
  cli(["install", "--offline", "--frozen"]);
  assert.deepEqual(snapshot(), before);
});

test("previews a mapped file export and packages its Git provenance", (context) => {
  const { workspace, project, origin, cache, cli, locked } = setup();
  context.after(() => rmSync(workspace, { recursive: true, force: true }));
  writeFileSync(
    join(project, "Prayfile"),
    'prayfile "1"\npray "sample/fork", path: "fork", file: "REVIEW.md"\n',
  );
  const spec = join(project, "fork/fork.prayspec");
  writeFileSync(
    spec,
    readFileSync(spec, "utf8").replace('"fragment"', '"file"'),
  );
  addLicense(spec);
  assert.match(cli(["plan"]), /REVIEW.md/);
  assert.match(cli(["render"], false), /pray install/);
  assert.equal(existsSync(join(project, "REVIEW.md")), false);
  cli(["install"]);
  assert.equal(
    readFileSync(join(project, "REVIEW.md"), "utf8"),
    history.base["SKILL.md"],
  );
  cli(["package"]);
  const unpacked = join(project, "unpacked");
  mkdirSync(unpacked);
  unpackPraypkg(
    readFileSync(join(project, ".pray/packages/sample-fork-1.0.0.praypkg")),
    unpacked,
  );
  const declaration = parsePackageSpec(readFileSync(spec, "utf8")).gitUpstream;
  assert.ok(declaration);
  assert.deepEqual(
    parsePackageSpec(readFileSync(join(unpacked, "fork.prayspec"), "utf8"))
      .gitUpstream,
    declaration,
  );
  cli(["publish", "--root", "catalog"]);
  const row = JSON.parse(
    readFileSync(join(project, "catalog/v1/packages/sample/fork.json"), "utf8"),
  );
  assert.equal(row.versions[0].git_upstream, undefined);
  for (const path of [
    origin,
    cache,
    join(project, "Prayfile.lock"),
    join(project, "REVIEW.md"),
  ]) {
    rmSync(path, { recursive: true, force: true });
  }
  writeFileSync(
    join(project, "Prayfile"),
    'prayfile "1"\nsource "sample", "./catalog"\npray "sample/fork", file: "REVIEW.md"\n',
  );
  cli(["install"]);
  cli(["install", "--offline", "--frozen"]);
  assert.equal(locked(), undefined);
  assert.equal(
    readFileSync(join(project, "REVIEW.md"), "utf8"),
    history.base["SKILL.md"],
  );
});

test("rejects a conflicting merge and rechecks trust on a warm cache", (context) => {
  const { workspace, project, cli, commit } = setup();
  context.after(() => rmSync(workspace, { recursive: true, force: true }));
  cli(["install"]);
  commit("upstream");
  const mapped = join(project, "fork/vendor/review/SKILL.md");
  writeFileSync(mapped, history.conflicting_local_edit);
  const snapshot = () => [
    readFileSync(mapped),
    readFileSync(join(project, "Prayfile.lock")),
  ];
  const before = snapshot();
  assert.match(cli(["outdated", "--remote"]), /sample\/fork Git upstream/);
  const failed = cli(["update", "--dry-run", "--json"], false);
  assert.doesNotMatch(failed, /Check the release notes/);
  const report = JSON.parse(
    failed.split("\n").find((line) => line.startsWith("{")) ?? "",
  );
  assert.equal(report.conflicts, true);
  assert.equal(report.plan_id, null);
  const conflict = cli(["update"], false);
  assert.match(conflict, /upstream merge conflict.*SKILL.md/);
  assert.match(conflict, /base lines 5/);
  for (const snippet of [
    'base: "Check the spelling.',
    'upstream: "Check the syntax.',
    'local: "Check the release notes.',
  ]) {
    assert.ok(conflict.includes(snippet), conflict);
  }
  assert.deepEqual(snapshot(), before);
  mkdirSync(join(workspace, "home"), { recursive: true });
  writeFileSync(
    join(workspace, "home/trust.toml"),
    "[default]\nrequire_signed_commit = true\n",
  );
  assert.match(cli(["install", "--offline"], false), /signature/);
  assert.deepEqual(snapshot(), before);
});
