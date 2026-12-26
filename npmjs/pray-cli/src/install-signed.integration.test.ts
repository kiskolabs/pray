import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { it } from "node:test";
import { writePackage } from "pray-core/render-test-package.js";
import { runCli } from "./cli/main.js";
import { addLicense } from "./license.support.js";

it("publishes Ed25519 signatures and enforces the registry trust rule even with a warm cache", async () => {
  const root = mkdtempSync(join(tmpdir(), "pray-signed-install-"));
  const previousHome = process.env.PRAY_HOME;
  try {
    const distribution = join(root, "distribution");
    const manifest = join(root, "Prayfile");
    const key = join(root, "seed");
    writeFileSync(key, randomBytes(32), { mode: 0o600 });
    const trustHome = join(root, "trust");
    mkdirSync(trustHome);
    process.env.PRAY_HOME = trustHome;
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
      manifest,
      'prayfile "1"\npray "sample/base", path: "packages/base"\n',
    );
    const publish = [
      "--path",
      root,
      "publish",
      "--root",
      distribution,
      "--signing-key",
      key,
    ];
    assert.equal(await runCli(publish), 0);
    const metadataPath = join(distribution, "v1/packages/sample/base.json");
    const original = readFileSync(metadataPath, "utf8");
    const first = JSON.parse(original).versions[0];
    assert.match(first.signature, /^ed25519:/);

    writeFileSync(key, randomBytes(31));
    assert.notEqual(await runCli([...publish, "--dry-run"]), 0);
    assert.equal(readFileSync(metadataPath, "utf8"), original);
    writeFileSync(key, randomBytes(32));
    assert.equal(await runCli([...publish, "--resign"]), 0);
    const metadata = JSON.parse(readFileSync(metadataPath, "utf8"));
    const version = metadata.versions[0];
    assert.match(version.signature, /^ed25519:/);
    assert.notEqual(version.signer_fingerprint, first.signer_fingerprint);
    assert.equal(version.published_at, first.published_at);
    writeFileSync(
      join(trustHome, "trust.toml"),
      `[default]
require_signed_packages = true
allowed_publishers = [${JSON.stringify(version.signer_fingerprint)}]
`,
    );
    writeFileSync(
      manifest,
      `prayfile "1"
source "dist", "${distribution}", kind: :registry
compose "AGENTS.md" do
  pray "sample/base", source: "dist"
end
`,
    );
    assert.equal(await runCli(["--path", root, "install"]), 0);
    const originalLock = readFileSync(join(root, "Prayfile.lock"));
    const savedSignature = version.signature;
    delete version.signature;
    writeFileSync(metadataPath, JSON.stringify(metadata));
    assert.equal(await runCli(["--path", root, "install", "--locked"]), 3);
    assert.deepEqual(readFileSync(join(root, "Prayfile.lock")), originalLock);

    version.signature = savedSignature;
    writeFileSync(metadataPath, JSON.stringify(metadata));
    assert.equal(await runCli(["--path", root, "vendor"]), 0);
    delete version.signature;
    writeFileSync(metadataPath, JSON.stringify(metadata));
    assert.equal(await runCli(["--path", root, "install"]), 3);
    assert.deepEqual(readFileSync(join(root, "Prayfile.lock")), originalLock);
  } finally {
    if (previousHome === undefined) delete process.env.PRAY_HOME;
    else process.env.PRAY_HOME = previousHome;
    rmSync(root, { recursive: true, force: true });
  }
});
