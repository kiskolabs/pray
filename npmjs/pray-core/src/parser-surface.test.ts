import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { PrayError } from "./errors.js";
import { parseManifest } from "./manifest/index.js";

describe("parser surface", () => {
  it("parses pray symbol block", () => {
    const manifest = parseManifest(`
prayfile "1"
pray do
  support_email "contact@pray-fixture.7c3e9a1b"
  security_email "security@pray-fixture.7c3e9a1b"
end
`);
    assert.equal(
      manifest.symbols.support_email,
      "contact@pray-fixture.7c3e9a1b",
    );
    assert.equal(
      manifest.symbols.security_email,
      "security@pray-fixture.7c3e9a1b",
    );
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
    assert.equal(
      manifest.symbols.support_email,
      "contact@pray-fixture.7c3e9a1b",
    );
    assert.equal(
      manifest.symbols.security_email,
      "security@pray-fixture.7c3e9a1b",
    );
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
