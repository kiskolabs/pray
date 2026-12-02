import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, it } from "node:test";
import { defaultResolveOptions } from "./context.js";
import { resolveProject } from "./project.js";

function writeHostPrayer(
  installRoot: string,
  sourceHandle: string,
  prayerName: string,
): void {
  const prayerDir = join(installRoot, "prayers", prayerName);
  mkdirSync(join(prayerDir, "exports"), { recursive: true });
  writeFileSync(
    join(prayerDir, `${prayerName}.prayspec`),
    `Package::Specification.new do |spec|
  spec.name = "${sourceHandle}/${prayerName}"
  spec.files = ["README.md", "exports/${prayerName}.md"]
  spec.exports = {
    "${prayerName}" => {
      type: "fragment",
      path: "exports/${prayerName}.md"
    }
  }
end
`,
  );
  writeFileSync(join(prayerDir, "README.md"), "readme\n");
  writeFileSync(
    join(prayerDir, "exports", `${prayerName}.md`),
    `# ${prayerName}\n`,
  );
}

describe("host package sources", () => {
  it("resolves host package sources via locator overrides", async (test) => {
    const root = mkdtempSync(join(tmpdir(), "pray-host-"));
    test.after(() => rmSync(root, { recursive: true, force: true }));
    const project = join(root, "project");
    mkdirSync(project, { recursive: true });
    const hostPackages = new Map();
    for (const [kind, packageName, handle, prayer] of [
      ["gem", "kisko-guidance", "kisko", "working-rules"],
      ["npm", "@acme/agent-rules", "acme", "security-basics"],
    ] as const) {
      const installRoot = join(root, `host-${kind}`);
      writeHostPrayer(installRoot, handle, prayer);
      hostPackages.set(`${kind}\0${packageName}`, {
        installRoot,
        version: `1.0.0-${kind}`,
      });
    }
    writeFileSync(
      join(project, "Prayfile"),
      `prayfile "1"
source "kisko", gem: "kisko-guidance"
source "acme", npm: "@acme/agent-rules"
compose "AGENTS.md" do
  pray "kisko/working-rules"
  pray "acme/security-basics"
end
`,
    );
    const resolved = await resolveProject(join(project, "Prayfile"), {
      ...defaultResolveOptions(),
      hostPackages,
    });
    assert.equal(resolved.packages.length, 2);
    assert.equal(resolved.sourceRevisions.get("kisko"), "1.0.0-gem");
    assert.equal(resolved.sourceRevisions.get("acme"), "1.0.0-npm");
  });
  it("only locates the host packages used by the manifest", async (test) => {
    const project = mkdtempSync(join(tmpdir(), "pray-host-"));
    test.after(() => rmSync(project, { recursive: true, force: true }));
    const manifest = join(project, "Prayfile");
    const installRoot = join(project, "node_modules", "guidance");
    mkdirSync(installRoot, { recursive: true });
    writeFileSync(
      manifest,
      `prayfile "1"
source "unused", npm: "missing-guidance"
source "rules", npm: "guidance"
pray "rules/notes"
`,
    );
    await assert.rejects(
      () => resolveProject(manifest),
      /npm package guidance/,
    );
    writeHostPrayer(installRoot, "rules", "notes");
    const resolved = await resolveProject(manifest);
    assert.equal(resolved.packages.length, 1);
    assert.equal(resolved.sourceRevisions.has("unused"), false);
  });
});
