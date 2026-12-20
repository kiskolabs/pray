import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import fs, {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  renameSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { syncBuiltinESMExports } from "node:module";
import { tmpdir } from "node:os";
import { join, sep } from "node:path";
import { afterEach, beforeEach, it } from "node:test";
import { Journal } from "pray-core/transaction/journal.js";
import { runCli } from "./cli/main.js";

let root: string;
const path = (name: string) => join(root, name);
const secondLeaf = sep + join("skills", "files", "b.md");
const run = (command: string) => runCli(["--path", root, command]);
const outputs = () =>
  ["a.md", "b.md"].map((name) =>
    readFileSync(path(`skills/files/${name}`), "utf8"),
  );
function source(bytes: string) {
  for (const name of ["a.md", "b.md"])
    writeFileSync(path(`package/files/${name}`), bytes);
}

beforeEach(async () => {
  root = mkdtempSync(join(tmpdir(), "pray-interrupt-"));
  mkdirSync(path("package/files"), { recursive: true });
  writeFileSync(
    path("Prayfile"),
    `prayfile "1"
tree "skills" do
  pray "sample/files", "~> 1.0", path: "package"
end
`,
  );
  writeFileSync(
    path("package/files.prayspec"),
    `Package::Specification.new do |spec|
  spec.name = "sample/files"
  spec.version = "1.0.0"
  spec.files = ["files/a.md", "files/b.md"]
  spec.exports = { "files" => { type: "folder", path: "files" } }
end
`,
  );
  source("old");
  assert.equal(await run("install"), 0);
  source("candidate");
});
afterEach(() => rmSync(root, { recursive: true, force: true }));

it("keeps both interrupted writes until the operator resolves the conflict", async () => {
  const lock = path("Prayfile.lock");
  const original = readFileSync(lock);
  const result = spawnSync(
    process.execPath,
    [
      "--input-type=module",
      "-e",
      `
 import { basename } from "node:path";
 import { Journal } from "pray-core/transaction/journal.js";
 import { runCli } from "./cli/main.js";
 const replace = Journal.prototype.replace;
 Journal.prototype.replace = function (file,...args) {
   if (basename(file) === "Prayfile.lock") process.exit(91);
   return replace.call(this,file,...args);
 };
 await runCli(["--path",process.argv[1],"install"]);
 `,
      root,
    ],
    { cwd: new URL(".", import.meta.url), encoding: "utf8", timeout: 30000 },
  );
  assert.equal(result.status, 91, result.stderr);
  assert.deepEqual(outputs(), ["candidate", "candidate"]);
  assert.deepEqual(readFileSync(lock), original);
  const edited = path("skills/files/a.md");
  writeFileSync(edited, "operator");
  for (const command of ["plan", "install"]) {
    assert.equal(await run(command), 5);
    assert.deepEqual(outputs(), ["operator", "candidate"]);
    assert.deepEqual(readFileSync(lock), original);
  }
  renameSync(edited, path("saved"));
  assert.equal(await run("plan"), 0);
  assert.deepEqual(outputs(), ["old", "old"]);
  assert.deepEqual(readFileSync(lock), original);
  assert.notEqual(await runCli(["--path", root, "install", "--locked"]), 0);
  assert.deepEqual(outputs(), ["old", "old"]);
  assert.deepEqual(readFileSync(lock), original);
  assert.equal(await run("install"), 0);
  assert.deepEqual(outputs(), ["candidate", "candidate"]);
  assert.notDeepEqual(readFileSync(lock), original);
  assert.equal(await run("verify"), 0);
  assert.equal(readFileSync(path("saved"), "utf8"), "operator");
});

for (const command of ["update", "install", "install --locked"]) {
  for (const name of ["Prayfile", "Prayfile.lock", "package/files/a.md"]) {
    it(`${command} preserves a concurrent edit to ${name}`, async (t) => {
      const lock = path("Prayfile.lock");
      const original = readFileSync(lock);
      const locked = command === "install --locked";
      if (locked) {
        source("old");
        rmSync(path("skills/files/b.md"));
      }
      const edited = `${readFileSync(path(name), "utf8")}\n# concurrent edit\n`;
      const replace = Journal.prototype.replace;
      t.mock.method(
        Journal.prototype,
        "replace",
        function (
          this: Journal,
          file: string,
          before: Buffer | undefined,
          after: Buffer | undefined,
        ) {
          replace.call(this, file, before, after);
          if (file.endsWith(secondLeaf)) writeFileSync(path(name), edited);
        },
      );
      assert.notEqual(await runCli(["--path", root, ...command.split(" ")]), 0);
      assert.equal(readFileSync(path(name), "utf8"), edited);
      if (name !== "Prayfile.lock")
        assert.deepEqual(readFileSync(lock), original);
      if (locked) assert.equal(existsSync(path("skills/files/b.md")), false);
      else assert.deepEqual(outputs(), ["old", "old"]);
    });
  }
}
for (const operation of ["replace", "prune"]) {
  it(`keeps an edit at the final ${operation} operation`, async (t) => {
    const original = readFileSync(path("Prayfile.lock"));
    if (operation === "prune")
      writeFileSync(path("Prayfile"), 'prayfile "1"\n');
    const leaf = path("skills/files/a.md");
    let injected = false;
    const intercept = (...paths: unknown[]) => {
      if (
        !injected &&
        paths.some((name) =>
          String(name).endsWith(sep + join("skills", "files", "a.md")),
        )
      ) {
        injected = true;
        writeFileSync(leaf, "operator");
      }
    };
    const { renameSync: rename, unlinkSync: unlink } = fs;
    t.mock.method(fs, "renameSync", (from: string, to: string) => {
      intercept(from, to);
      rename(from, to);
    });
    t.mock.method(fs, "unlinkSync", (file: string) => {
      intercept(file);
      unlink(file);
    });
    syncBuiltinESMExports();
    try {
      const status = await run("install");
      assert.ok(injected);
      assert.equal(status, 5);
      assert.equal(readFileSync(leaf, "utf8"), "operator");
      assert.deepEqual(readFileSync(path("Prayfile.lock")), original);
    } finally {
      t.mock.restoreAll();
      syncBuiltinESMExports();
    }
  });

  it(`refuses to ${operation} a leaf edited after the ownership check`, async (t) => {
    const lock = path("Prayfile.lock");
    const original = readFileSync(lock);
    if (operation === "prune")
      writeFileSync(path("Prayfile"), 'prayfile "1"\n');
    const replace = Journal.prototype.replace;
    t.mock.method(
      Journal.prototype,
      "replace",
      function (
        this: Journal,
        file: string,
        before: Buffer | undefined,
        after: Buffer | undefined,
      ) {
        if (file.endsWith(secondLeaf)) writeFileSync(file, "operator");
        replace.call(this, file, before, after);
      },
    );
    assert.equal(await run("install"), 5);
    assert.deepEqual(readFileSync(lock), original);
    assert.deepEqual(outputs(), ["old", "operator"]);
  });
}
