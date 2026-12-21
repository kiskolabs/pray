import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { inventory, standard } from "./inventory.mjs";

const patterns = {
  number: /\p{N}+(?:[.,]\p{N}+)*%?/gu,
  flag: /(?<![\p{L}\p{N}_-])--?[a-zA-Z][\w-]*/gu,
  operator: /!==?|===?|<=?|>=?|[≤≥≠]|&&|\|\|/gu,
};

function totals(installed) {
  const empty = () => ({ number: 0, flag: 0, operator: 0 });
  return {
    ...(installed ? { coLoaded: 0 } : {}),
    groups: 0,
    locations: 0,
    different: 0,
    crossDocument: 0,
    changes: empty(),
    lineChanges: empty(),
  };
}

function compare(counts, forms) {
  if (forms.size < 2) return;
  for (const [name, pattern] of Object.entries(patterns)) {
    const signatures = new Set(Array.from(forms, (text) => JSON.stringify(text.match(pattern))));
    if (signatures.size > 1) counts[name]++;
  }
}

function repeated(docs) {
  const frequency = {
    units: ["sentences", "phrases"],
    ngrams: [2, 3, 4, 5],
    min_count: 2,
    limit: null,
    originals: true,
    locations: true,
  };
  return standard(docs, { frequency }).frequency.rows();
}

const key = (row) => `${row.ngram}/${row.normalized}`;

export function variants(docs) {
  const groups = new Map();
  for (const row of repeated(docs)) {
    if (!row.literal_equal) groups.set(key(row), new Set(row.originals.map(([text]) => text)));
  }
  return groups;
}

export function review(docs, installed) {
  const lines = new Map(docs.map(({ path, text }) => [path, text.split("\n").map((s) => Array.from(s))]));
  assert.equal(lines.size, docs.length);
  const result = { sentences: totals(installed), phrases: totals(installed) };
  for (const row of repeated(docs)) {
    const counts = result[row.unit];
    counts.groups++;
    counts.locations += row.count;
    counts.different += Number(!row.literal_equal);
    counts.crossDocument += Number(row.document_count > 1);
    const contexts = new Set();
    const seen = row.originals.map(() => 0);
    for (const [doc, line, column, index] of row.locations) {
      const chars = lines.get(row.documents[doc].path)[line - 1];
      const raw = row.originals[index][0];
      assert.ok(chars.slice(column - 1, column - 1 + Array.from(raw).length).join("") === raw);
      seen[index]++;
      contexts.add(chars.join(""));
    }
    assert.equal(row.locations.length, row.count);
    assert.deepEqual(
      seen,
      row.originals.map(([, count]) => count),
    );
    const forms = row.originals.map(([text]) => text);
    if (installed) {
      const known = installed.get(key(row));
      if (known && forms.filter((text) => known.has(text)).length >= 2) counts.coLoaded++;
    }
    compare(counts.changes, new Set(forms));
    compare(counts.lineChanges, contexts);
  }
  return result;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const script = [
    "import json, sys",
    "sys.path.insert(0, 'usr/scripts/prayer-corpus')",
    "from request_study import arms",
    "print(json.dumps(list(arms())))",
  ].join("\n");
  const requests = spawnSync(process.env.PY ?? "python3.12", ["-B", "-c", script], {
    maxBuffer: 8 * 1024 * 1024,
  });
  if (requests.status !== 0) throw new Error("Cannot reconstruct requests. Set PY to Python 3.12.");
  const data = inventory(process.argv[2], ".");
  const emit = (scope, docs, baseline) => console.log(JSON.stringify({ scope, ...review(docs, baseline) }));
  for (const scope of ["prayers", "workspace"]) emit(scope, data[scope]);
  const installed = variants(data.workspace);
  for (const [task, contexts] of JSON.parse(requests.stdout)) {
    for (const [arm, messages] of Object.entries(contexts)) {
      emit(
        `${task}/${arm}`,
        messages.map(({ role, content }) => ({ path: role, text: content })),
        installed,
      );
    }
  }
}
