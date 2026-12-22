import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { dirname, join, resolve } from "node:path";
import { analyze } from "../../../npmjs/pray-core/dist-test/analysis/index.js";
import { read, normalize } from "../../../npmjs/pray-core/dist-test/analysis/corpus.js";
import { Budget, settings } from "../../../npmjs/pray-core/dist-test/analysis/options.js";
import { Report, decode } from "../../../npmjs/pray-core/dist-test/analysis/report.js";
import { parseLockfile } from "../../../npmjs/pray-core/dist-test/lockfile/index.js";

function collect(root, specs) {
  const paths = new Set(),
    docs = [];
  const compose = new Set();
  if (!specs) {
    const lock = parseLockfile(decode(read(root, "Prayfile.lock", 8388608)));
    for (const target of lock.target) for (const path of target.outputs) compose.add(normalize(path));
  }
  for (const spec of specs ?? [undefined]) {
    const result = analyze(root, join(root, "Prayfile"), join(root, "Prayfile.lock"), spec);
    const report = result.reports[0];
    assert.deepEqual(report.skipped, []);
    for (const row of report.documents) {
      const path = normalize(spec ? join(dirname(spec), row.path) : row.path);
      if (paths.has(path)) continue;
      paths.add(path);
      const bytes = read(root, path, 8388608);
      const text = decode(bytes);
      assert.equal(bytes.length, row.bytes);
      assert.ok(text !== undefined);
      docs.push({ path, text, compose: compose.has(path) });
    }
  }
  assert.ok(docs.length);
  return docs.sort((a, b) => Buffer.compare(Buffer.from(a.path), Buffer.from(b.path)));
}

export function inventory(source, workspace) {
  const root = resolve(source);
  const specs = execFileSync("git", ["ls-files", "-z", "--", "packages/*/*.prayspec"], {
    cwd: root,
    encoding: "utf8",
  })
    .split("\0")
    .filter(Boolean);
  assert.ok(specs.length, "expected package sources");
  return {
    packages: specs.length,
    prayers: collect(root, specs),
    workspace: collect(resolve(workspace)),
  };
}

export function standard(docs, options = {}) {
  const report = new Report("study", settings(JSON.stringify(options)).options, new Budget());
  for (const { path, text, compose } of docs) report.add(path, Buffer.from(text), text, compose);
  return report.output();
}

// Child processes consume text over pipes. No payloads in the benchmark report.
export function input(source, workspace) {
  const data = inventory(source, workspace);
  const { prayers, workspace: installed } = data;
  const entry = installed.find((d) => d.path === "AGENTS.md");
  assert.ok(entry?.compose);
  const blocks = entry.text
    .split(/^<!-- pray:[^\n]+ -->\r?$/gm)
    .map((s) => s.trim())
    .filter(Boolean);
  const contexts = {};
  for (const name of [
    "branch-naming",
    "planned-release",
    "efficiency-priorities",
    "delivery-budgets",
    "durable-cache",
    "minimal-implementation",
    "dependency-policy",
    "finite-state-machines",
  ]) {
    const doc = prayers.find((d) => d.path === `packages/${name}/exports/${name}.md`);
    const title = doc.text.split("\n")[0];
    const matched = blocks.filter((s) => s.startsWith(`${title}\n`));
    assert.equal(matched.length, 1, name);
    contexts[name] = { prayers: doc.text.trim(), workspace: matched[0] };
  }
  return { ...data, contexts };
}
