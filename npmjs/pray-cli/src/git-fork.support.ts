import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  cpSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { readLockfile } from "pray-core/lockfile/index.js";
import { runGit } from "./package-upstream.support.js";

const fixture = fileURLToPath(
  new URL("../../../fixtures/resolver/git-path-fork/", import.meta.url),
);
export const history = JSON.parse(
  readFileSync(join(fixture, "history.json"), "utf8"),
);
const executable = fileURLToPath(new URL("../bin/pray.js", import.meta.url));

export function setup(): {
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
  runGit(origin, "config", "user.email", "pray@pray-fixture.7c3e9a1b");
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
        GIT_ALLOW_PROTOCOL: "file",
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
