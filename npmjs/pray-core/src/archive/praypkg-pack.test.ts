import assert from "node:assert/strict";
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  renameSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, it } from "node:test";
import { PrayError } from "../errors.js";
import { parsePackageSpec, treeHashForRoot } from "../package-spec/index.js";
import { writePackage } from "../render-test-package.js";
import { resolveProject } from "../resolve/project.js";
import type { ResolvedPackage } from "../resolve/types.js";
import {
  buildPackageArchiveBytes,
  unpackPraypkg,
  writePackageArchive,
} from "./praypkg.js";

function packageEntry(root: string, specText: string): ResolvedPackage {
  const spec = parsePackageSpec(specText);
  return {
    declaration: {
      name: spec.name,
      constraint: spec.version,
      exports: [],
      targets: [],
      features: [],
      groups: [],
      optional: false,
    },
    root,
    spec,
    treeHash: treeHashForRoot(root, spec),
    artifactHash: "sha256:tree",
    artifact: `path:${root}`,
    selectedExports: [],
    sourceChecksum: "sha256:tree",
    exportBodies: new Map(),
    skillFiles: new Map(),
  };
}

describe("praypkg packing", () => {
  it("round trips a package whose payload is named archive.tar", () => {
    const root = mkdtempSync(join(tmpdir(), "pray-pack-"));
    try {
      const spec = `Package::Specification.new do |spec|
  spec.name = "demo"
  spec.version = "1.0.0"
  spec.files = ["archive.tar"]
end
`;
      writeFileSync(join(root, "demo.prayspec"), spec);
      writeFileSync(join(root, "archive.tar"), "original");
      const output = join(root, "output");
      mkdirSync(output);
      unpackPraypkg(buildPackageArchiveBytes(packageEntry(root, spec)), output);
      assert.equal(
        readFileSync(join(output, "archive.tar"), "utf8"),
        "original",
      );
    } finally {
      rmSync(root, { recursive: true, force: true });
    }
  });

  for (const [action, name] of [
    ["edit", "exports/a.md"],
    ["edit", "base.prayspec"],
    ["link", "exports/a.md"],
    ["link", "exports"],
    ["link", "."],
    ["add", "extra.prayspec"],
  ] as const) {
    it(`refuses to overwrite an archive after ${action} at ${name}`, async (context) => {
      if (process.platform === "win32" && action !== "edit") {
        return context.skip("Requires permission to create symbolic links");
      }
      const root = mkdtempSync(join(tmpdir(), "pray-repack-"));
      try {
        writePackage(
          root,
          "base",
          "sample/base",
          "a",
          "fragment",
          "exports/a.md",
          "original",
        );
        const manifest = join(root, "Prayfile");
        writeFileSync(
          manifest,
          `prayfile "1"
compose "A.md" do
  pray "sample/base", path: "packages/base"
end
`,
        );
        const [entry] = (await resolveProject(manifest)).packages;
        assert.ok(entry);
        const path = join(entry.root, name);
        const output = join(root, "saved.praypkg");
        writeFileSync(output, "saved");
        if (action === "edit") writeFileSync(path, "changed");
        else if (action === "link") {
          const moved = join(root, "moved");
          renameSync(path, moved);
          symlinkSync(moved, path);
        } else symlinkSync("missing", path);
        assert.throws(
          () => writePackageArchive(entry, output),
          (error: unknown) =>
            error instanceof PrayError && error.kind === "integrity",
        );
        assert.equal(readFileSync(output, "utf8"), "saved");
      } finally {
        rmSync(root, { recursive: true, force: true });
      }
    });
  }

  it("packs when spec.files lists the package spec", () => {
    const root = mkdtempSync(join(tmpdir(), "pray-pack-listed-"));
    try {
      writeFileSync(
        join(root, "demo.prayspec"),
        `Package::Specification.new do |spec|
  spec.name = "demo"
  spec.version = "1.0.0"
  spec.files = ["demo.prayspec", "rules.md"]
end
`,
      );
      writeFileSync(join(root, "rules.md"), "# demo\n");
      const bytes = buildPackageArchiveBytes(
        packageEntry(
          root,
          `Package::Specification.new do |spec|
  spec.name = "demo"
  spec.version = "1.0.0"
  spec.files = ["demo.prayspec", "rules.md"]
end
`,
        ),
      );
      assert.ok(bytes.byteLength > 0);
    } finally {
      rmSync(root, { recursive: true, force: true });
    }
  });

  it("rejects duplicate spec.files paths", () => {
    const root = mkdtempSync(join(tmpdir(), "pray-pack-duplicate-"));
    try {
      mkdirSync(root, { recursive: true });
      writeFileSync(
        join(root, "demo.prayspec"),
        `Package::Specification.new do |spec|
  spec.name = "demo"
  spec.version = "1.0.0"
  spec.files = ["rules.md", "rules.md"]
end
`,
      );
      writeFileSync(join(root, "rules.md"), "# demo\n");
      assert.throws(
        () =>
          buildPackageArchiveBytes(
            packageEntry(
              root,
              `Package::Specification.new do |spec|
  spec.name = "demo"
  spec.version = "1.0.0"
  spec.files = ["rules.md", "rules.md"]
end
`,
            ),
          ),
        (error: unknown) =>
          error instanceof PrayError &&
          error.message.includes("duplicate package archive path"),
      );
    } finally {
      rmSync(root, { recursive: true, force: true });
    }
  });

  it("rejects aliased spec.files paths", () => {
    const root = mkdtempSync(join(tmpdir(), "pray-pack-alias-"));
    try {
      writeFileSync(
        join(root, "demo.prayspec"),
        `Package::Specification.new do |spec|
  spec.name = "demo"
  spec.version = "1.0.0"
  spec.files = ["./rules.md", "rules.md"]
end
`,
      );
      writeFileSync(join(root, "rules.md"), "# demo\n");
      assert.throws(
        () =>
          buildPackageArchiveBytes(
            packageEntry(
              root,
              `Package::Specification.new do |spec|
  spec.name = "demo"
  spec.version = "1.0.0"
  spec.files = ["./rules.md", "rules.md"]
end
`,
            ),
          ),
        (error: unknown) =>
          error instanceof PrayError &&
          error.message.includes("duplicate package archive path"),
      );
    } finally {
      rmSync(root, { recursive: true, force: true });
    }
  });
});
