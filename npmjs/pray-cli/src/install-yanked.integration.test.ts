import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { it } from "node:test";
import { writePackage } from "pray-core/render-test-package.js";
import { runCli } from "./cli/main.js";
import { addLicense } from "./license.support.js";

it("keeps a locked yanked release, rejects it under strict, and skips it on fresh install", async () => {
  const root = mkdtempSync(join(tmpdir(), "pray-yanked-install-"));
  try {
    const distribution = join(root, "distribution");
    const sourceManifest = join(root, "Prayfile");
    writePackage(
      root,
      "base",
      "sample/base",
      "guide",
      "fragment",
      "exports/guide.md",
      "Guidance\n",
    );
    addLicense(join(root, "packages/base/base.prayspec"));
    writeFileSync(
      sourceManifest,
      'prayfile "1"\npray "sample/base", path: "packages/base"\n',
    );
    assert.equal(
      await runCli(["--path", root, "publish", "--root", distribution]),
      0,
    );

    writeFileSync(
      sourceManifest,
      `prayfile "1"
source "dist", "${distribution}", kind: :registry
compose "AGENTS.md" do
  pray "sample/base", source: "dist"
end
`,
    );
    assert.equal(await runCli(["--path", root, "install"]), 0);
    const lockPath = join(root, "Prayfile.lock");
    const originalLock = readFileSync(lockPath);

    const metadataPath = join(distribution, "v1/packages/sample/base.json");
    const metadata = JSON.parse(readFileSync(metadataPath, "utf8"));
    assert.equal(
      await runCli([
        "--path",
        root,
        "yank",
        "sample/base",
        "1.0.0",
        "--root",
        distribution,
      ]),
      0,
    );
    metadata.versions[0].yanked = true;
    assert.deepEqual(JSON.parse(readFileSync(metadataPath, "utf8")), metadata);

    assert.equal(await runCli(["--path", root, "install", "--locked"]), 0);
    assert.deepEqual(readFileSync(lockPath), originalLock);
    assert.equal(await runCli(["--path", root, "install", "--strict"]), 3);
    assert.deepEqual(readFileSync(lockPath), originalLock);
    rmSync(lockPath);
    assert.equal(await runCli(["--path", root, "install"]), 3);
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
});
