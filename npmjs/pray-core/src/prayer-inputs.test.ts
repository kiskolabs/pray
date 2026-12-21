import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { it } from "node:test";
import { parseManifest } from "./manifest/index.js";
import { parsePackageSpec } from "./package-spec/index.js";

const read = (path: string) =>
  readFileSync(new URL(`../../../${path}`, import.meta.url), "utf8");
const manifest = read("fixtures/render/inputs/Prayfile");
const spec = read("fixtures/render/inputs/packages/base/base.prayspec");

it("accepts typed project and export values", () => {
  const parsed = JSON.parse(JSON.stringify(parseManifest(manifest)));
  assert.equal(parsed.symbols.enabled, false);
  assert.equal(parsed.export_binds["sample/base"].note.name, "winner");
  const packageSpec = parsePackageSpec(spec);
  assert.deepEqual(
    JSON.parse(
      JSON.stringify({
        types: packageSpec.types,
        inputs: packageSpec.inputs,
        exports: Object.fromEntries(
          [...packageSpec.exports].map(([key, value]) => [key, value.inputs]),
        ),
      }),
    ),
    JSON.parse(read("testdata/shared/inputs/contract.json")),
  );
});

import { fileURLToPath } from "node:url";
import { renderProject } from "./render/project.js";
import { resolveProject } from "./resolve/project.js";

it("checks exclusive files in a full render", async () => {
  const project = await resolveProject(
    fileURLToPath(
      new URL("../../../fixtures/render/inputs/Prayfile", import.meta.url),
    ),
  );
  delete project.manifest.symbols.count;
  assert.throws(() => renderProject(project), /count/);
});
it("rejects malformed schemas and binds", () => {
  for (const [from, to] of JSON.parse(
    read("testdata/shared/inputs/invalid.json"),
  )) {
    assert.throws(() => parsePackageSpec(spec.replace(from, to)));
  }
  for (const value of ["nil", "{}", "[[]]"])
    assert.throws(() => parseManifest(manifest.replace("false", value)));
  assert.throws(() => parseManifest(manifest.replace(":declared", ":other")));
});

import { substitute } from "./input-render.js";
import { formatRecommended } from "./manifest/format-manifest.js";
import { renderPackageSpec } from "./package-spec/render.js";

it("preserves input precedence and literal values after format, seed 127", () => {
  let seed = 127;
  const definition = parsePackageSpec(
    spec.replace('"name" => {}', '"name" => {default: "fallback"}'),
  );
  assert.deepEqual(parsePackageSpec(renderPackageSpec(definition)), definition);
  for (let index = 0; index < 48; index++) {
    seed = (Math.imul(seed, 1664525) + 1013904223) | 0;
    const value = String(seed);
    const m = parseManifest(
      formatRecommended(
        parseManifest(manifest.replace("winner", value).replace("-7", value)),
        new Map(),
      ),
    );
    const render = (text: string) =>
      substitute(text, m, definition, "note", "out");
    assert.equal(render("((pray:name))"), value);
    delete m.export_binds;
    assert.equal(render("((pray:name))"), "prayer");
    delete m.prayer_binds;
    assert.equal(render("((pray:name))"), "project");
    delete m.symbols.name;
    assert.equal(render("((pray:name))"), "fallback");
    const result = render("((pray:count)) ((pray:items)) ((pray:level))");
    assert.equal(result, value + " [1,2] low");
    assert.equal(render(result), result);
    assert.equal(render("((literal:pray:name))"), "((pray:name))");
    m.symbols.count = value;
    for (const policy of ["strict", "legacy", "declared"]) {
      m.symbols_policy = policy;
      assert.throws(() => render("((pray:count))"));
    }
  }
});
