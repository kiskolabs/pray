import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { it } from "node:test";
import { readLockfile } from "../lockfile/index.js";
import { materializeProject } from "../materialize.js";
import { resolveProject } from "./project.js";

function packageAt(
  root: string,
  name: string,
  dependency?: string,
  constraint = "~> 1.0",
) {
  const directory = join(root, "packages", name);
  mkdirSync(directory, { recursive: true });
  writeFileSync(join(directory, "README.md"), `${name}\n`);
  writeFileSync(
    join(directory, `${name}.prayspec`),
    `Package::Specification.new do |spec|
  spec.name = "sample/${name}"
  spec.version = "1.0.0"
  spec.files = ["README.md"]
  spec.exports = {"readme" => {type: "fragment", path: "README.md"}}
${dependency ? `  spec.add_dependency "sample/${dependency}", "${constraint}"\n` : ""}end
`,
  );
}

it("locks required transitive packages without composing their exports", async () => {
  const root = mkdtempSync(join(tmpdir(), "pray-required-dependencies-"));
  try {
    packageAt(root, "first", "second");
    packageAt(root, "second", "third");
    packageAt(root, "third");
    const manifest = join(root, "Prayfile");
    writeFileSync(
      manifest,
      `prayfile "1"
target :notes do
  output "NOTES.md"
end
pray "sample/first", path: "packages/first"
`,
    );
    await materializeProject({ manifestPath: manifest });
    const lock = readLockfile(join(root, "Prayfile.lock"));
    assert.deepEqual(
      new Set(lock.package.map(({ name }) => name)),
      new Set(["sample/first", "sample/second", "sample/third"]),
    );
    assert.deepEqual(
      lock.managed_span.map(({ package: name }) => name),
      ["sample/first"],
    );
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});

it("rejects a selected dependency that violates an additional required edge", async () => {
  const root = mkdtempSync(join(tmpdir(), "pray-required-constraint-"));
  try {
    packageAt(root, "alpha");
    packageAt(root, "beta", "alpha", "~> 2.0");
    const manifest = join(root, "Prayfile");
    writeFileSync(
      manifest,
      `prayfile "1"
pray "sample/alpha", path: "packages/alpha"
pray "sample/beta", path: "packages/beta"
`,
    );
    await assert.rejects(
      resolveProject(manifest),
      /sample\/beta.*sample\/alpha.*~> 2\.0/,
    );
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});
