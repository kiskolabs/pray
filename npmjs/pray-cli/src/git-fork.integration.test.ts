import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  cpSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  renameSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { unpackPraypkg } from "pray-core/archive/praypkg.js";
import { cacheKey } from "pray-core/git/paths.js";
import { readLockfile } from "pray-core/lockfile/index.js";
import { parsePackageSpec } from "pray-core/package-spec/index.js";
import { runGit } from "./package-upstream.support.js";

const fixture = fileURLToPath(
  new URL("../../../fixtures/resolver/git-path-fork/", import.meta.url),
);
const history = JSON.parse(readFileSync(join(fixture, "history.json"), "utf8"));
const executable = fileURLToPath(new URL("../bin/pray.js", import.meta.url));

function setup(): {
  workspace: string;
  origin: string;
  project: string;
  cache: string;
  cli: (argumentsList: string[], success?: boolean) => string;
  commit: (stage: string) => string;
  locked: () => string | undefined;
} {
  const workspace = mkdtempSync(join(tmpdir(), "pray-git-fork-"));
  const origin = join(workspace, "origin");
  const project = join(workspace, "project");
  const cache = join(workspace, "cache");
  mkdirSync(origin);
  cpSync(join(fixture, "fork"), join(project, "fork"), { recursive: true });
  cpSync(join(fixture, "Prayfile"), join(project, "Prayfile"));
  const spec = join(project, "fork/fork.prayspec");
  writeFileSync(
    spec,
    readFileSync(spec, "utf8").replace(/https:\/\/[^"]+/, `file://${origin}`),
  );
  runGit(origin, "init", "-b", "main");
  runGit(origin, "config", "user.name", "Pray Test");
  runGit(origin, "config", "user.email", "pray@example.com");
  runGit(origin, "config", "commit.gpgsign", "false");
  function commit(stage: string): string {
    const directory = join(origin, "skills/review");
    mkdirSync(directory, { recursive: true });
    for (const [name, bytes] of Object.entries(
      history[stage] as Record<string, string>,
    )) {
      writeFileSync(join(directory, name), bytes);
    }
    runGit(origin, "add", ".");
    runGit(origin, "commit", "-m", stage);
    return runGit(origin, "rev-parse", "HEAD").trim();
  }
  function cli(argumentsList: string[], success = true): string {
    const result = spawnSync(process.execPath, [executable, ...argumentsList], {
      cwd: project,
      env: {
        ...process.env,
        PRAY_CACHE: cache,
        PRAY_HOME: join(workspace, "home"),
      },
      encoding: "utf8",
    });
    const output = result.stdout + result.stderr;
    assert.equal(result.status === 0, success, output);
    return output;
  }
  commit("base");
  return {
    workspace,
    origin,
    project,
    cache,
    cli,
    commit,
    locked: () =>
      readLockfile(join(project, "Prayfile.lock")).package[0]?.git_upstream
        ?.commit,
  };
}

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
  cli(["update", "sample/fork", "--dry-run"]);
  assert.equal(locked(), base);
  cli(["update", "sample/fork"]);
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

test("previews a mapped file export and packages portable bytes", (context) => {
  const { workspace, project, cli } = setup();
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
  assert.equal(
    parsePackageSpec(readFileSync(join(unpacked, "fork.prayspec"), "utf8"))
      .gitUpstream,
    undefined,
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
  assert.match(cli(["update"], false), /upstream merge conflict.*SKILL.md/);
  assert.deepEqual(snapshot(), before);
  mkdirSync(join(workspace, "home"), { recursive: true });
  writeFileSync(
    join(workspace, "home/trust.toml"),
    "[default]\nrequire_signed_commit = true\n",
  );
  assert.match(cli(["install", "--offline"], false), /signature/);
  assert.deepEqual(snapshot(), before);
});
