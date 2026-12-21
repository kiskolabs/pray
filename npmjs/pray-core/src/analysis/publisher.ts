import { dirname, resolve } from "node:path";
import { PrayError } from "../errors.js";
import { scan, substitute } from "../input-render.js";
import { parseManifest } from "../manifest/index.js";
import type { Manifest } from "../manifest/types.js";
import { parsePackageSpec } from "../package-spec/index.js";
import type { PackageExport, PackageSpec } from "../package-spec/types.js";
import { expand } from "../substitute.js";
import { normalize, read } from "./corpus.js";
import { compare } from "./metrics.js";
import {
  type Budget,
  limit,
  maxBytes,
  type Scenario,
  type Settings,
} from "./options.js";
import { decode, Report } from "./report.js";

function includes(entry: PackageExport, path: string) {
  if (entry.kind !== "folder" && entry.kind !== "skill")
    return path === entry.path;
  const prefix = `${entry.path.replace(/\/+$/, "")}/`;
  const relative = path.slice(prefix.length);
  return (
    path.startsWith(prefix) &&
    (!entry.only?.length || entry.only.includes(relative)) &&
    !entry.except?.includes(relative)
  );
}
function filled(
  text: string,
  m: Manifest,
  spec: PackageSpec,
  name: string,
  path: string,
  remaining: number,
) {
  const values = new Map<string, string>();
  return expand(text, (key) => {
    let value = values.get(key);
    if (value === undefined) {
      value = substitute(`((pray:${key}))`, m, spec, name, path);
      values.set(key, value);
    }
    remaining -= Buffer.byteLength(value);
    if (remaining < 0) limit();
    return value;
  });
}
function runCase(
  spec: PackageSpec,
  files: Map<string, Buffer>,
  s: Settings,
  budget: Budget,
  item?: Scenario,
) {
  const report = new Report(item?.name ?? "source", s, budget);
  const m = parseManifest('prayfile "1"');
  m.symbols = item?.binds ?? {};
  if (
    spec.inputs &&
    Object.keys(m.symbols).some((k) => !Object.hasOwn(spec.inputs!, k))
  )
    throw PrayError.usage("unknown case input");
  for (const name of [...(item?.exports ?? spec.exports.keys())].sort(
    compare,
  )) {
    const entry = spec.exports.get(name);
    if (!entry) throw PrayError.usage("unknown case export");
    let found = false;
    for (const [path, bytes] of files) {
      if (!includes(entry, path)) continue;
      found = true;
      let text = decode(bytes);
      if (item && text !== undefined)
        text = filled(text, m, spec, name, path, budget.remaining);
      report.add(path, bytes, text, false, name);
    }
    if (!found && entry.kind !== "folder" && entry.kind !== "skill")
      throw PrayError.integrity(`missing export ${name}`);
  }
  return report.output();
}
export function publisher(
  root: string,
  path: string,
  s: Settings,
  budget: Budget,
  cases: Scenario[],
) {
  const source = decode(read(root, path, maxBytes));
  if (source === undefined)
    throw PrayError.integrity("invalid prayspec encoding");
  const spec = parsePackageSpec(source);
  if (spec.files.length > 512 || spec.exports.size > 512) limit();
  const base = dirname(resolve(root, normalize(path)));
  let remaining = maxBytes;
  const files = new Map<string, Buffer>();
  for (const file of [...spec.files].sort(compare)) {
    const bytes = read(base, file, remaining);
    remaining -= bytes.length;
    files.set(file, bytes);
  }
  scan(spec, files);
  const reports = (cases.length ? cases : [undefined]).map((item) =>
    runCase(spec, files, s, budget, item),
  );
  return { scope: "prayspec", package: spec.name, reports };
}
