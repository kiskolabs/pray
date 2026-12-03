import assert from "node:assert/strict";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { it } from "node:test";
import { loadTrustPolicy } from "pray-core/trust/store.js";
import { runCli } from "./cli/main.js";

it("runs version with --rm and restores the home on success and failure", async (context) => {
  const root = mkdtempSync(join(tmpdir(), "pray-cli-flags-"));
  const home = join(root, "override");
  const persistent = join(root, "persistent");
  mkdirSync(join(persistent, "trust", "allowed_signers"), { recursive: true });
  writeFileSync(
    join(persistent, "trust.toml"),
    '[default]\nallowed_signing_keys = ["FIXTURE-KEY"]\n',
  );
  const signer = join(persistent, "trust", "allowed_signers", "sample");
  if (process.platform === "win32") {
    writeFileSync(signer, "public key");
  } else {
    const sourceSigner = join(root, "public-key");
    writeFileSync(sourceSigner, "public key");
    symlinkSync(sourceSigner, signer);
  }
  const temporary = join(root, "temporary");
  mkdirSync(temporary);
  const names = [
    "PRAY_HOME",
    "PRAY_USER_HOME",
    "TMPDIR",
    "TEMP",
    "TMP",
  ] as const;
  const previous = names.map((name) => process.env[name]);
  process.env.PRAY_HOME = home;
  process.env.PRAY_USER_HOME = persistent;
  process.env.TMPDIR = temporary;
  process.env.TEMP = temporary;
  process.env.TMP = temporary;
  context.after(() => {
    for (const [index, name] of names.entries()) {
      const value = previous[index];
      if (value === undefined) delete process.env[name];
      else process.env[name] = value;
    }
    rmSync(root, { recursive: true, force: true });
  });
  const homes: string[] = [];
  context.mock.method(process.stdout, "write", () => {
    const active = process.env.PRAY_HOME;
    assert.ok(active);
    assert.notEqual(active, home);
    assert.deepEqual(loadTrustPolicy().default.allowed_signing_keys, [
      "FIXTURE-KEY",
    ]);
    assert.ok(existsSync(join(active, "trust", "allowed_signers", "sample")));
    homes.push(active);
    return true;
  });
  assert.equal(await runCli(["--rm", "version"]), 0);
  assert.equal(await runCli(["--rm", "unknown-command"]), 2);
  assert.equal(process.env.PRAY_HOME, home);
  assert.equal(homes.length, 1);
  assert.ok(homes.every((directory) => !existsSync(directory)));
  assert.deepEqual(readdirSync(temporary), []);
});

it("requires --trust for global import and restores the flags after a command", async (context) => {
  const prior = [process.env.PRAY_TRUST_IMPORT, process.env.PRAY_TRUST_GLOBAL];
  assert.equal(await runCli(["--global", "version"]), 8);
  context.mock.method(process.stdout, "write", () => {
    assert.equal(process.env.PRAY_TRUST_IMPORT, "1");
    assert.equal(process.env.PRAY_TRUST_GLOBAL, "1");
    return true;
  });
  assert.equal(await runCli(["--trust", "version", "--global"]), 0);
  assert.deepEqual(
    [process.env.PRAY_TRUST_IMPORT, process.env.PRAY_TRUST_GLOBAL],
    prior,
  );
});

it("isolates overlapping calls that use different trust homes", async (context) => {
  const priorHome = process.env.PRAY_HOME;
  const observed: (string | undefined)[] = [];
  context.mock.method(process.stdout, "write", () => {
    observed.push(process.env.PRAY_HOME);
    return true;
  });
  assert.deepEqual(
    await Promise.all([runCli(["--rm", "version"]), runCli(["version"])]),
    [0, 0],
  );
  assert.equal(observed.length, 2);
  assert.notEqual(observed[0], priorHome);
  assert.equal(observed[1], priorHome);
  assert.equal(process.env.PRAY_HOME, priorHome);
});
