import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { PrayError } from "./errors.js";
import { parseManifest } from "./manifest/index.js";
import { parsePackageSpec } from "./package-spec/index.js";

describe("parser", () => {
  it("rejects project paths that escape the repository", () => {
    assert.throws(
      () =>
        parseManifest(`
prayfile "1"
compose "../outside.md" do
end
`),
      (error: unknown) =>
        error instanceof PrayError &&
        error.kind === "manifest" &&
        error.message.includes("escapes repository root"),
    );
  });

  it("parses minimal manifest example", () => {
    const manifest = parseManifest(`
prayfile "1"
source "default", "https://agents.7c3e9a1b"
target :tool_a do
  output "INSTRUCTIONS.md"
  skills ".agents/skills"
end
agent "sample/base", "~> 1.4",
  exports: ["testing-basics", "security-basics"]
local ".agents/project.md"
render mode: :managed,
  conflict: :fail,
  churn: :minimal
`);

    assert.equal(manifest.prayfileVersion, "1");
    assert.equal(manifest.sources[0]?.name, "default");
    assert.equal(manifest.targets[0]?.name, "tool_a");
    assert.deepEqual(manifest.targets[0]?.outputs, ["INSTRUCTIONS.md"]);
    assert.equal(manifest.packages[0]?.name, "sample/base");
    assert.equal(manifest.local[0]?.path, ".agents/project.md");
    assert.equal(manifest.render.mode, "managed");
  });

  it("parses group blocks as render selectors", () => {
    const manifest = parseManifest(`
prayfile "1"
group :development, :test do
  agent "sample/dev", "*"
end
agent "sample/shared", "*"
`);

    assert.deepEqual(manifest.packages[0]?.groups, ["development", "test"]);
    assert.equal(manifest.packages[0]?.name, "sample/dev");
    assert.deepEqual(manifest.packages[1]?.groups, []);
    assert.equal(manifest.packages[1]?.name, "sample/shared");
  });

  it("rejects nested group blocks", () => {
    assert.throws(
      () =>
        parseManifest(`
prayfile "1"
group :development do
  group :test do
    agent "sample/dev", "*"
  end
end
`),
      (error: unknown) =>
        error instanceof PrayError &&
        error.kind === "parse" &&
        error.message.includes(
          "group blocks only support agent, package, or pray declarations",
        ),
    );
  });

  it("rejects non-package statements inside group blocks", () => {
    assert.throws(
      () =>
        parseManifest(`
prayfile "1"
group :development do
  source "default", "https://agents.7c3e9a1b"
end
`),
      (error: unknown) =>
        error instanceof PrayError &&
        error.kind === "parse" &&
        error.message.includes(
          "group blocks only support agent, package, or pray declarations",
        ),
    );
  });

  it("accepts pray declarations inside group blocks", () => {
    const manifest = parseManifest(`
prayfile "1"
group :development do
  pray "sample/dev", "*"
end
`);

    assert.deepEqual(manifest.packages[0]?.groups, ["development"]);
    assert.equal(manifest.packages[0]?.name, "sample/dev");
  });

  it("parses minimal package spec example", () => {
    const packageSpec = parsePackageSpec(`
Package::Specification.new do |spec|
  spec.name = "sample/base"
  spec.version = "1.4.3"
  spec.summary = "shared guidance"
  spec.files = ["README.md", "exports/testing-basics.md"]
  spec.exports = {
    "testing-basics" => {
      type: "fragment",
      path: "exports/testing-basics.md",
      summary: "Testing guidance"
    }
  }
  spec.add_dependency "sample/common", "~> 1.0"
end
`);

    assert.equal(packageSpec.name, "sample/base");
    assert.equal(packageSpec.version, "1.4.3");
    assert.deepEqual(packageSpec.files, [
      "README.md",
      "exports/testing-basics.md",
    ]);
    assert.equal(
      packageSpec.exports.get("testing-basics")?.path,
      "exports/testing-basics.md",
    );
    assert.equal(packageSpec.dependencies[0]?.name, "sample/common");
  });

  it("parses a package spec without version", () => {
    const packageSpec = parsePackageSpec(`
Package::Specification.new do |spec|
  spec.name = "project"
  spec.files = ["exports/project.md"]
end
`);
    assert.equal(packageSpec.name, "project");
    assert.equal(packageSpec.version, "");
  });

  it("parses package spec upstream", () => {
    const packageSpec = parsePackageSpec(`
Package::Specification.new do |spec|
  spec.name = "fork/base"
  spec.version = "1.0.0"
  spec.files = ["README.md"]
  spec.upstream "sample/base", "~> 1.4"
end
`);
    assert.equal(packageSpec.upstream?.name, "sample/base");
    assert.equal(packageSpec.upstream?.constraint, "~> 1.4");
  });

  it("rejects duplicate package spec upstream", () => {
    assert.throws(
      () =>
        parsePackageSpec(`
Package::Specification.new do |spec|
  spec.name = "fork/base"
  spec.version = "1.0.0"
  spec.files = ["README.md"]
  spec.upstream "sample/base", "~> 1.4"
  spec.upstream "sample/other", "~> 2.0"
end
`),
      /upstream may only be declared once/,
    );
  });

  it("parses compose blocks with pray and local entries", () => {
    const manifest = parseManifest(`
prayfile "1"
compose "AGENTS.md" do
  pray ".agents/project.md"
  pray "sample/rules", "~> 1.0", path: "packages/rules"
end
`);

    assert.equal(manifest.targets[0]?.mode, "compose");
    assert.equal(manifest.targets[0]?.scoped, true);
    assert.deepEqual(manifest.targets[0]?.outputs, ["AGENTS.md"]);
    assert.deepEqual(manifest.targets[0]?.entries, [
      { kind: "local", path: ".agents/project.md" },
      { kind: "package", name: "sample/rules" },
    ]);
    assert.equal(manifest.local[0]?.bound, true);
    assert.equal(manifest.packages[0]?.bound, true);
  });

  it("rejects a local path inside a tree block", () => {
    assert.throws(
      () =>
        parseManifest(`
prayfile "1"
tree ".agents/skills" do
  pray "sample/audit", "~> 2.0"
  pray ".agents/local-skills"
end
`),
      (error: unknown) =>
        error instanceof PrayError &&
        error.kind === "parse" &&
        error.message.includes("compose"),
    );
  });

  it("rejects a local exclusive file", () => {
    assert.throws(
      () =>
        parseManifest(`
prayfile "1"
pray ".agents/zshrc", file: ".zshrc"
`),
      (error: unknown) =>
        error instanceof PrayError &&
        error.kind === "parse" &&
        error.message.includes("file:"),
    );
  });

  it("rejects a file block with a local path", () => {
    assert.throws(
      () =>
        parseManifest(`
prayfile "1"
file ".gitignore" do
  pray ".agents/gitignore"
end
`),
      (error: unknown) =>
        error instanceof PrayError &&
        error.kind === "parse" &&
        error.message.includes("package"),
    );
  });

  it("rejects a bare local path outside compose", () => {
    assert.throws(
      () =>
        parseManifest(`
prayfile "1"
pray ".agents/project.md"
`),
      (error: unknown) =>
        error instanceof PrayError &&
        error.kind === "parse" &&
        error.message.includes("compose") &&
        !error.message.includes("tree"),
    );
  });

  it("treats an unqualified pray name as a package", () => {
    const manifest = parseManifest(`
prayfile "1"
source "local", path: "prayers"
compose "AGENTS.md" do
  pray "project"
  pray ".agents/project.md"
end
pray "notes"
`);
    assert.ok(manifest.packages.some((entry) => entry.name === "project"));
    assert.ok(manifest.packages.some((entry) => entry.name === "notes"));
    assert.ok(
      manifest.local.some((entry) => entry.path === ".agents/project.md"),
    );
  });

  it("parses tree blocks scoping packages to a provisioned folder", () => {
    const manifest = parseManifest(`
prayfile "1"
tree ".agents/skills" do
  pray "sample/audit", "~> 1.0", path: "packages/audit"
end
`);

    assert.equal(manifest.targets[0]?.mode, "tree");
    assert.equal(manifest.targets[0]?.scoped, true);
    assert.deepEqual(manifest.targets[0]?.skills, [".agents/skills"]);
    assert.equal(manifest.packages[0]?.bound, true);
  });

  it("parses file: on a pray declaration for exact bindings", () => {
    const manifest = parseManifest(`
prayfile "1"
pray "sample/security", "~> 1.0", path: "packages/security", file: "SECURITY.md"
`);

    assert.equal(manifest.packages[0]?.file, "SECURITY.md");
    assert.deepEqual(manifest.packages[0]?.roles, ["file"]);
  });

  it("parses a file block with a single pray declaration", () => {
    const manifest = parseManifest(`
prayfile "1"
file "SECURITY.md" do
  pray "sample/security", "~> 1.0", path: "packages/security"
end
`);

    assert.equal(manifest.packages[0]?.file, "SECURITY.md");
  });

  it("rejects a file block without a pray declaration", () => {
    assert.throws(
      () =>
        parseManifest(`
prayfile "1"
file "SECURITY.md" do
end
`),
      (error: unknown) =>
        error instanceof PrayError &&
        error.kind === "parse" &&
        error.message.includes("requires a pray package"),
    );
  });

  it("rejects manifest without prayfile version", () => {
    assert.throws(
      () =>
        parseManifest(`
target :tool_a do
  output "INSTRUCTIONS.md"
end
`),
      (error: unknown) =>
        error instanceof PrayError &&
        error.kind === "manifest" &&
        error.message.includes("missing prayfile version"),
    );
  });

  it("parses pray symbol block", () => {
    const manifest = parseManifest(`
prayfile "1"
pray do
  support_email "contact@pray-fixture.7c3e9a1b"
  security_email "security@pray-fixture.7c3e9a1b"
end
`);
    assert.equal(manifest.symbols.support_email, "contact@pray-fixture.7c3e9a1b");
    assert.equal(manifest.symbols.security_email, "security@pray-fixture.7c3e9a1b");
  });

  it("rejects duplicate pray symbols", () => {
    assert.throws(
      () =>
        parseManifest(`
prayfile "1"
pray do
  support_email "a@pray-fixture.7c3e9a1b"
  support_email "b@pray-fixture.7c3e9a1b"
end
`),
      (error: unknown) =>
        error instanceof PrayError &&
        error.kind === "parse" &&
        error.message.includes("duplicate"),
    );
  });

  it("parses ruby surface brace blocks and call parentheses", () => {
    const manifest = parseManifest(`
prayfile "1"
pray{support_email("contact@pray-fixture.7c3e9a1b");security_email("security@pray-fixture.7c3e9a1b")}
compose("AGENTS.md"){
  pray "sample/base", "~> 1.0"
}
`);
    assert.equal(manifest.symbols.support_email, "contact@pray-fixture.7c3e9a1b");
    assert.equal(manifest.symbols.security_email, "security@pray-fixture.7c3e9a1b");
    assert.equal(manifest.targets.length, 1);
    assert.equal(manifest.targets[0]?.name, "compose:AGENTS.md");
    assert.deepEqual(manifest.targets[0]?.outputs, ["AGENTS.md"]);
    assert.equal(manifest.packages[0]?.name, "sample/base");
  });

  it("rejects unimplemented render conflict policy", () => {
    assert.throws(
      () =>
        parseManifest(`
prayfile "1"
render conflict: :warn
target :tool_a do
  output "INSTRUCTIONS.md"
end
`),
      (error: unknown) =>
        error instanceof PrayError &&
        error.kind === "unsupported" &&
        error.message.includes("only :fail is supported"),
    );
  });

  it("parses ruby surface semicolon do/end one-liner", () => {
    const manifest = parseManifest(`
prayfile "1"
pray do; support_email("a@pray-fixture.7c3e9a1b"); security_email("b@pray-fixture.7c3e9a1b"); end
`);
    assert.equal(manifest.symbols.support_email, "a@pray-fixture.7c3e9a1b");
    assert.equal(manifest.symbols.security_email, "b@pray-fixture.7c3e9a1b");
  });

  it("rejects render section_markers and line_endings", () => {
    for (const field of ["section_markers: false", "line_endings: :lf"]) {
      assert.throws(
        () =>
          parseManifest(`
prayfile "1"
compose "AGENTS.md" do
end
render ${field}
`),
        (error: unknown) =>
          error instanceof PrayError &&
          error.message.includes("does not accept"),
        field,
      );
    }
  });

  it("parses compose header override", () => {
    const manifest = parseManifest(`
prayfile "1"
compose "CONTRIBUTING.md", header: false do
  pray "sample/community", "~> 1.0"
end
`);
    assert.equal(manifest.targets[0]?.header, false);
  });

  it("rejects unknown compose keyword", () => {
    assert.throws(
      () =>
        parseManifest(`
prayfile "1"
compose "AGENTS.md", markers: :html do
end
`),
      (error: unknown) =>
        error instanceof PrayError && error.message.includes("does not accept"),
    );
  });
});
