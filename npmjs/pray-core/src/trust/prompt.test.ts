import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import fs, {
  closeSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  openSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { syncBuiltinESMExports } from "node:module";
import { devNull, tmpdir } from "node:os";
import { join } from "node:path";
import { it } from "node:test";
import { ensureGitRepository, gitSourceCacheDirectory } from "../git/cache.js";
import { commitAll, runGit } from "../git-catalog.support.js";
import { loadTrustPolicy, trustPolicyPath } from "./store.js";

it("requires consent for the selected signed revision before materializing it", (context) => {
  const root = mkdtempSync(join(tmpdir(), "pray-git-trust-"));
  const names = [
    "PRAY_HOME",
    "PRAY_CACHE",
    "PRAY_TRUST_IMPORT",
    "PRAY_TRUST_GLOBAL",
    "PRAY_NO_INPUT",
    "GIT_CONFIG_GLOBAL",
  ] as const;
  const previous = names.map((name) => process.env[name]);
  context.after(() => {
    for (const [index, name] of names.entries()) {
      const value = previous[index];
      if (value === undefined) delete process.env[name];
      else process.env[name] = value;
    }
    rmSync(root, { recursive: true, force: true });
  });
  process.env.PRAY_HOME = join(root, "home");
  delete process.env.PRAY_CACHE;
  process.env.PRAY_TRUST_IMPORT = "1";
  delete process.env.PRAY_TRUST_GLOBAL;
  process.env.PRAY_NO_INPUT = "1";
  process.env.GIT_CONFIG_GLOBAL = devNull;

  const origin = join(root, "origin");
  mkdirSync(join(origin, "v1", "packages"), { recursive: true });
  writeFileSync(join(origin, "v1", "packages", "sample.json"), "{}");
  const key = join(root, "key");
  assert.equal(
    spawnSync("ssh-keygen", ["-q", "-t", "ed25519", "-N", "", "-f", key])
      .status,
    0,
  );
  runGit(origin, "init", "--template=", "-b", "main");
  runGit(origin, "add", "-A");
  runGit(
    origin,
    "-c",
    "gpg.format=ssh",
    "-c",
    "gpg.ssh.program=ssh-keygen",
    "-c",
    `user.signingkey=${key}`,
    "commit",
    "-S",
    "-m",
    "signed",
  );
  const revision = runGit(origin, "rev-parse", "HEAD").trim();
  writeFileSync(join(origin, "later"), "unsigned");
  commitAll(origin, "unsigned head");
  const source = `file://${origin}`;
  const resolve = () => ensureGitRepository(root, source, false, revision);

  assert.throws(resolve, /--trust requires interactive consent/);
  assert.ok(!existsSync(gitSourceCacheDirectory(root, source)));
  assert.ok(!existsSync(trustPolicyPath()));

  mkdirSync(join(root, "home"), { recursive: true });
  writeFileSync(
    trustPolicyPath(),
    "[default]\nrequire_signed_packages = true\n",
  );
  const input = join(root, "answer");
  writeFileSync(input, "yes\nyes\n");
  const descriptor = openSync(input, "r");
  context.after(() => closeSync(descriptor));

  const originalRead = fs.readSync;
  let waitingForInput = true;
  const read = context.mock.method(
    fs,
    "readSync",
    (...args: Parameters<typeof originalRead>) => {
      if (args[0] === descriptor && waitingForInput) {
        waitingForInput = false;
        throw Object.assign(new Error("input has not arrived"), {
          code: "EAGAIN",
        });
      }
      return Reflect.apply(originalRead, fs, args);
    },
  );
  syncBuiltinESMExports();
  context.after(() => {
    read.mock.restore();
    syncBuiltinESMExports();
  });

  const stdin: typeof process.stdin = Object.create(process.stdin);
  Object.defineProperties(stdin, {
    isTTY: { value: true },
    fd: { value: descriptor },
  });
  context.mock.getter(process, "stdin", () => stdin);
  let prompt = "";
  const fingerprint = spawnSync("ssh-keygen", ["-lf", `${key}.pub`], {
    encoding: "utf8",
  }).stdout.split(/\s+/)[1];
  assert.ok(fingerprint);
  const stderr: typeof process.stderr = Object.create(process.stderr);
  Object.defineProperties(stderr, {
    isTTY: { value: true },
    write: {
      value: (text: string) => {
        prompt += text;
        return true;
      },
    },
  });
  context.mock.getter(process, "stderr", () => stderr);
  delete process.env.PRAY_NO_INPUT;
  assert.equal(resolve().revision, revision);
  assert.ok(prompt.includes(fingerprint));
  const keys = loadTrustPolicy().rules[0]?.allowed_signing_keys;
  assert.ok(keys?.[0]?.startsWith("SHA256:"));
  assert.deepEqual(loadTrustPolicy().default.allowed_signing_keys ?? [], []);
  assert.equal(loadTrustPolicy().default.require_signed_packages, true);
  assert.equal(loadTrustPolicy().rules[0]?.require_signed_packages, true);

  process.env.PRAY_TRUST_GLOBAL = "1";
  assert.equal(resolve().revision, revision);
  assert.deepEqual(loadTrustPolicy().default.allowed_signing_keys, keys);

  process.env.PRAY_NO_INPUT = "1";
  assert.equal(resolve().revision, revision);
});
