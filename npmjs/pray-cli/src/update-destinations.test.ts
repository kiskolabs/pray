import assert from "node:assert/strict";
import {
  readFileSync,
  renameSync,
  rmSync,
  statSync,
  symlinkSync,
  truncateSync,
  writeFileSync,
} from "node:fs";
import { join } from "node:path";
import { afterEach, it } from "node:test";
import { sha256Prefixed } from "pray-core/hashing.js";
import { readLockfile, writeLockfile } from "pray-core/lockfile/index.js";

import { UpdateFixture } from "./update-fixture.support.js";

let fixture: UpdateFixture;
afterEach(() => {
  if (fixture) rmSync(fixture.root, { recursive: true, force: true });
});

it("preserves the recipe and compose files and reports every collision", () => {
  fixture = new UpdateFixture("~> 1.0");
  fixture.omitLedger();
  const files = ["Prayfile", "Prayfile.lock", "INSTRUCTIONS.md"];
  const before = files.map((path) =>
    readFileSync(join(fixture.consumer, path)),
  );
  fixture.publish("2.0.0");
  writeFileSync(join(fixture.consumer, "rules/rules.md"), "new rules\n");
  for (const flags of [
    ["update", "--latest"],
    ["update", "--latest", "--json"],
  ]) {
    const output = fixture.run(flags);
    assert.equal(output.status, 5, output.stderr);
    files.forEach((path, index) => {
      assert.deepEqual(
        readFileSync(join(fixture.consumer, path)),
        before[index],
      );
    });
    for (const expected of ["a.md", "b.md", "sample/files", "move"])
      assert.ok(output.stderr.includes(expected), output.stderr);
  }
  fixture.success(["install"]);
  fixture.success(["update", "--latest"]);
  assert.equal(
    readLockfile(join(fixture.consumer, "Prayfile.lock")).package.find(
      (entry) => entry.name === "sample/files",
    )?.version,
    "2.0.0",
  );
});

it("checks candidate destinations in latest dry-run without writes", () => {
  fixture = new UpdateFixture("~> 1.0");
  fixture.omitLedger();
  const before = readFileSync(join(fixture.consumer, "Prayfile"));
  fixture.publish("2.0.0");
  const output = fixture.run(["update", "--latest", "--dry-run"]);
  assert.equal(output.status, 5, output.stderr);
  assert.ok(
    output.stderr.includes("a.md") && output.stderr.includes("b.md"),
    output.stderr,
  );
  assert.deepEqual(readFileSync(join(fixture.consumer, "Prayfile")), before);
});

it("updates in JSON mode when the constraint already admits the new version", () => {
  fixture = new UpdateFixture(">= 1.0");
  fixture.publish("2.0.0");
  const output = fixture.success(["update", "--latest", "--json"]);
  assert.equal(JSON.parse(output.stdout).status, "updated");
  assert.equal(
    readLockfile(join(fixture.consumer, "Prayfile.lock")).package.find(
      (entry) => entry.name === "sample/files",
    )?.version,
    "2.0.0",
  );
});

it("gives a recovery that preserves an edited destination", () => {
  fixture = new UpdateFixture("~> 1.0");
  const lockfile = readLockfile(join(fixture.consumer, "Prayfile.lock"));
  const destination = join(fixture.consumer, lockfile.provisioned![0]!.path);
  writeFileSync(destination, "operator changes");
  const output = fixture.run(["verify"]);
  assert.equal(output.status, 6, output.stderr);
  assert.ok(output.stderr.includes("move"), output.stderr);
  renameSync(destination, `${destination}.saved`);
  fixture.success(["install"]);
  fixture.success(["verify"]);
  assert.equal(
    readFileSync(`${destination}.saved`, "utf8"),
    "operator changes",
  );
});

it("rejects oversized destinations before changing output", () => {
  fixture = new UpdateFixture("~> 1.0");
  const lockPath = join(fixture.consumer, "Prayfile.lock");
  const destination = join(
    fixture.consumer,
    readLockfile(lockPath).provisioned[0]!.path,
  );
  truncateSync(destination, 32 * 1024 * 1024 + 1);
  const previousLock = readFileSync(lockPath);
  const compose = join(fixture.consumer, "INSTRUCTIONS.md");
  const previousCompose = readFileSync(compose);
  writeFileSync(join(fixture.consumer, "rules/rules.md"), "new rules\n");
  const output = fixture.run(["install"]);
  assert.equal(output.status, 5, output.stderr);
  assert.ok(output.stderr.includes("32 MiB"), output.stderr);
  assert.equal(statSync(destination).size, 32 * 1024 * 1024 + 1);
  assert.deepEqual(readFileSync(lockPath), previousLock);
  assert.deepEqual(readFileSync(compose), previousCompose);
});

it("restores constraints, outputs and pruning after a late lock write failure", () => {
  fixture = new UpdateFixture("~> 1.0");
  const lockPath = join(fixture.consumer, "Prayfile.lock");
  const lockfile = readLockfile(lockPath);
  writeFileSync(join(fixture.consumer, "dropped.txt"), "old export");
  lockfile.provisioned.push({
    path: "dropped.txt",
    content_hash: sha256Prefixed("old export"),
    package: "sample/files",
    export: "files",
  });
  writeLockfile(lockPath, lockfile);
  const paths = [
    "Prayfile",
    "Prayfile.lock",
    "INSTRUCTIONS.md",
    ...lockfile.provisioned.map((file) => file.path),
  ];
  const original = paths.map((path) =>
    readFileSync(join(fixture.consumer, path)),
  );
  renameSync(lockPath, join(fixture.consumer, "original.lock"));
  symlinkSync("original.lock", lockPath);
  fixture.publish("2.0.0");
  writeFileSync(join(fixture.consumer, "rules/rules.md"), "new rules\n");
  const output = fixture.run(["update", "--latest"]);
  assert.equal(output.status, 5, output.stderr);
  assert.ok(output.stderr.includes("symbolic link"), output.stderr);
  assert.equal(output.stdout, "");
  paths.forEach((path, index) => {
    assert.deepEqual(
      readFileSync(join(fixture.consumer, path)),
      original[index],
      path,
    );
  });
});
