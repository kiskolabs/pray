import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, it } from "node:test";
import { parse } from "smol-toml";
import { PrayError } from "./errors.js";
import {
  buildLockfile,
  lockfilesEquivalent,
  parseLockfile,
  readLockfile,
  serializeLockfile,
} from "./lockfile/index.js";
import { parseLockfileValue } from "./lockfile/parse.js";
import { canonicalLockfile, type Lockfile } from "./lockfile/types.js";
import { manifestHash, parseManifest } from "./manifest/index.js";

describe("lockfile", () => {
  it("parses lockfile text without reading from disk", () => {
    const lockfile = parseLockfile(`
prayfile_lock = "1"
spec = "0.1"
generated_by = "pray test"
manifest_hash = "sha256:abc"
source = []
package = []
target = []
managed_span = []
`);
    assert.equal(lockfile.manifest_hash, "sha256:abc");
  });

  it("serializes fixture lockfile in canonical pretty format", () => {
    const fixturePath = resolve(
      import.meta.dirname,
      "../../../examples/simple-project/Prayfile.lock",
    );
    const expected = readFileSync(fixturePath, "utf8");
    const lockfile = parseLockfile(expected);
    assert.equal(serializeLockfile(lockfile), expected);
  });

  it("parses a valid fixture lockfile", () => {
    const fixturePath = resolve(
      import.meta.dirname,
      "../../../examples/simple-project/Prayfile.lock",
    );
    const lockfile = readLockfile(fixturePath);
    assert.equal(lockfile.prayfile_lock, "1");
    assert.equal(lockfile.package[0]?.name, "sample/base");
    const text = readFileSync(resolve(fixturePath, "../Prayfile"), "utf8");
    assert.equal(manifestHash(parseManifest(text)), lockfile.manifest_hash);
    assert.deepEqual(
      lockfile.managed_span.map((span) => span.package),
      ["local", "sample/base", "sample/base"],
    );
  });

  it("rejects malformed lockfile values", () => {
    assert.throws(
      () => parseLockfileValue({ prayfile_lock: "1" }),
      (error: unknown) =>
        error instanceof PrayError &&
        error.kind === "parse" &&
        error.message.includes("lockfile"),
    );
  });

  it("compares lockfiles by canonical serialization", () => {
    const fixturePath = resolve(
      import.meta.dirname,
      "../../../examples/simple-project/Prayfile.lock",
    );
    const parsed = parseLockfileValue(parse(readFileSync(fixturePath, "utf8")));
    const reordered: Lockfile = {
      ...parsed,
      package: [...parsed.package].reverse(),
      source: [...parsed.source].reverse(),
    };
    assert.equal(lockfilesEquivalent(parsed, reordered), true);
    assert.equal(
      serializeLockfile(canonicalLockfile(parsed)),
      serializeLockfile(reordered),
    );
  });

  it("serializes optional environment field", () => {
    const lockfile = buildLockfile({
      manifestHash: "sha256:abc",
      environment: "development",
      projectRoot: "/tmp/project",
      manifestSources: [],
      manifestTargets: [],
      rendered: [],
      packages: [],
    });
    assert.match(serializeLockfile(lockfile), /environment = "development"/);
  });

  it("detects lockfile changes", () => {
    const left = buildLockfile({
      manifestHash: "sha256:abc",
      projectRoot: "/tmp/project",
      manifestSources: [],
      manifestTargets: [],
      rendered: [],
      packages: [],
    });
    const right = {
      ...left,
      manifest_hash: "sha256:def",
    };
    assert.equal(lockfilesEquivalent(left, right), false);
  });

  it("round-trips provisioned lock records", () => {
    const lockfile = parseLockfile(`
prayfile_lock = "1"
spec = "0.1"
generated_by = "pray test"
manifest_hash = "sha256:abc"
source = []
package = []
target = []
managed_span = []

[[provisioned]]
path = ".zshrc"
content_hash = "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
package = "sample/shell"
export = "zshrc"
`);
    assert.equal(lockfile.provisioned[0]?.path, ".zshrc");
    assert.match(serializeLockfile(lockfile), /\[\[provisioned\]\]/);
  });
});

describe("canonical lock records", () => {
  const original = readLockfile(
    resolve(
      import.meta.dirname,
      "../../../examples/simple-project/Prayfile.lock",
    ),
  );

  it("orders records by Unicode scalar value across locales", () => {
    const names = ["😀", "a", "Z", "\ue000", "é", "e\u0301"];
    const target = names.map((name) => ({ name, outputs: [] }));
    const sorted = canonicalLockfile({ ...original, target });
    assert.deepEqual(
      sorted.target.map((entry) => entry.name),
      ["Z", "a", "e\u0301", "é", "\ue000", "😀"],
    );
    assert.ok(
      lockfilesEquivalent(sorted, { ...original, target: target.reverse() }),
    );
  });

  it("round-trips control characters in TOML strings", () => {
    const environment =
      'é"\\' +
      String.fromCharCode(...Array.from({ length: 32 }, (_, i) => i), 127);
    const text = serializeLockfile({ ...original, environment });
    assert.equal(parseLockfile(text).environment, environment);
  });

  it("requires a producer on both sides of an equivalence check", () => {
    const missing = { ...original, generated_by: "" };
    assert.equal(lockfilesEquivalent(missing, original), false);
    assert.equal(lockfilesEquivalent(original, missing), false);
  });

  it("rejects fractional, negative and imprecise line numbers", () => {
    for (const line of [1.5, -1, Number.MAX_SAFE_INTEGER + 1]) {
      const span = { ...original.managed_span[0], open_line: line };
      assert.throws(
        () => parseLockfileValue({ ...original, managed_span: [span] }),
        PrayError,
      );
    }
  });

  it("requires ordered one-based marker lines", () => {
    for (const [open_line, close_line] of [
      [0, 1],
      [2, 1],
      [2, 2],
    ]) {
      const span = { ...original.managed_span[0], open_line, close_line };
      assert.throws(
        () => parseLockfileValue({ ...original, managed_span: [span] }),
        PrayError,
      );
    }
  });
});
