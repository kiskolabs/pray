import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, it } from "node:test";
import type { ManifestPackage, ManifestSource } from "../manifest/types.js";
import { writePackage } from "../render-test-package.js";
import { impliedSourceName } from "./package-root.js";
import { resolveProject } from "./project.js";

function packageEntry(name: string, source?: string): ManifestPackage {
  return {
    name,
    constraint: "*",
    exports: [],
    targets: [],
    features: [],
    groups: [],
    optional: false,
    ...(source ? { source } : {}),
  };
}

function source(
  name: string,
  kind: ManifestSource["kind"],
  url: string,
): ManifestSource {
  return { name, kind, url };
}

describe("impliedSourceName", () => {
  it("uses the unique path source for an unqualified name", () => {
    const sources = new Map([
      [
        "amkisko",
        source(
          "amkisko",
          "git",
          "git+https://pray-fixture.7c3e9a1b/prayers.git",
        ),
      ],
      ["local", source("local", "path", "prayers")],
    ]);
    assert.equal(impliedSourceName(packageEntry("project"), sources), "local");
  });

  it("uses a namespaced name to pick a path source when several exist", () => {
    const sources = new Map([
      ["local", source("local", "path", "prayers")],
      ["vendor", source("vendor", "path", "vendor")],
    ]);
    assert.equal(
      impliedSourceName(packageEntry("local/project"), sources),
      "local",
    );
  });

  it("still matches a git namespace when a path source exists", () => {
    const sources = new Map([
      [
        "amkisko",
        source(
          "amkisko",
          "git",
          "git+https://pray-fixture.7c3e9a1b/prayers.git",
        ),
      ],
      ["local", source("local", "path", "prayers")],
    ]);
    assert.equal(
      impliedSourceName(packageEntry("amkisko/rules"), sources),
      "amkisko",
    );
  });
});

it("only composes files covered by the package tree hash", async () => {
  const root = mkdtempSync(join(tmpdir(), "pray-unlisted-"));
  writePackage(
    root,
    "rules",
    "sample/rules",
    "note",
    "fragment",
    "exports/note.md",
    "Unlisted",
  );
  const directory = join(root, "packages/rules");
  const spec = join(directory, "rules.prayspec");
  writeFileSync(join(directory, "exports/other.md"), "Listed");
  writeFileSync(
    spec,
    readFileSync(spec, "utf8").replace(
      '["exports/note.md"]',
      '["exports/other.md"]',
    ),
  );
  writeFileSync(
    join(root, "Prayfile"),
    `prayfile "1"
compose "GUIDE.md" do
  pray "sample/rules", path: "packages/rules"
end
`,
  );
  await assert.rejects(
    resolveProject(join(root, "Prayfile")),
    /package file missing for export note/,
  );
});
