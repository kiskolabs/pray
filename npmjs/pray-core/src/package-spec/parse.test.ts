import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { parsePackageSpec } from "./index.js";

describe("package spec parse", () => {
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
});
