import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { PrayError } from "./errors.js";
import { parseManifest } from "./manifest/index.js";

describe("host package source syntax", () => {
  it("parses host package source keywords", () => {
    const manifest = parseManifest(`
prayfile "1"
source "kisko", gem: "kisko-guidance"
source "acme", npm: "@acme/agent-rules", subdir: "guidance"
source "ops", crate: "acme-pray-ops"
source "team", hex: "acme_guidance"
source "ml", pypi: "acme-agent-rules"
`);
    assert.deepEqual(
      manifest.sources.map((source) => source.kind),
      ["gem", "npm", "crate", "hex", "pypi"],
    );
    assert.equal(manifest.sources[0]?.url, "kisko-guidance");
    assert.equal(manifest.sources[1]?.subdir, "guidance");
  });

  it("rejects host source combined with path", () => {
    assert.throws(
      () =>
        parseManifest(`
prayfile "1"
source "kisko", gem: "kisko-guidance", path: "prayers"
`),
      (error: unknown) =>
        error instanceof PrayError && error.message.includes("cannot combine"),
    );
  });

  it("rejects invalid host sources", () => {
    for (const declaration of [
      'source "rules", "https://registry.7c3e9a1b", npm: "guidance"',
      'source "rules", npm: "guidance", subdir: ""',
      'source "rules", npm: "guidance", subdir: "C:guidance"',
      'source "rules", npm: "@acme"',
      'source "rules", pypi: ""',
      'source "rules", gem: :guidance',
    ]) {
      assert.throws(
        () =>
          parseManifest(`prayfile "1"
${declaration}`),
        PrayError,
      );
    }
  });
});
