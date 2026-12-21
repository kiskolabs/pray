import { existsSync, lstatSync } from "node:fs";
import { posix, relative } from "node:path";
import { PrayError } from "../errors.js";
import { parseLockfile } from "../lockfile/index.js";
import { packageBoundToTree, parseManifest } from "../manifest/index.js";
import { validateDestinationPath } from "../manifest/validate.js";
import { readRegularBytes } from "../render/destination-io.js";
import { checkedDestination } from "../render/path-guard.js";
import { compare } from "./metrics.js";
import { type Budget, limit, maxBytes, type Settings } from "./options.js";
import { decode, Report } from "./report.js";

export function normalize(name: string) {
  return posix.normalize(validateDestinationPath(name)).replace(/\/$/, "");
}
export function read(root: string, name: string, remaining: number) {
  const file = checkedDestination(root, normalize(name));
  const stat = lstatSync(file);
  if (!stat.isFile())
    throw PrayError.integrity(`expected a regular file: ${name}`);
  if (stat.size > remaining) limit();
  const bytes = readRegularBytes(file, name);
  if (bytes.length > remaining) limit();
  return bytes;
}
export function workspace(
  root: string,
  manifestPath: string,
  lockPath: string,
  s: Settings,
  budget: Budget,
) {
  if (!existsSync(lockPath))
    throw PrayError.verify("run pray install before analyzing a workspace");
  function control(file: string) {
    const path = relative(root, file);
    const text = decode(read(root, path, maxBytes));
    if (text === undefined) throw PrayError.integrity(`${path} requires UTF-8`);
    return text;
  }
  const lock = parseLockfile(control(lockPath));
  const manifest = parseManifest(control(manifestPath));
  const outputs = new Set(
    manifest.targets.flatMap((t) => t.outputs.map(normalize)),
  );
  const trees = manifest.targets.flatMap((t) =>
    t.skills.map((p) => ({ target: t, prefix: `${normalize(p)}/` })),
  );
  const packages = new Map(manifest.packages.map((p) => [p.name, p]));
  const stale = () =>
    PrayError.verify(
      "locked destination outside Prayfile selection; run pray install",
    );
  const paths = new Map<string, boolean>();
  for (const name of lock.target.flatMap((t) => t.outputs)) {
    const path = normalize(name);
    if (!outputs.has(path)) throw stale();
    paths.set(path, true);
  }
  for (const file of lock.provisioned) {
    const path = normalize(file.path);
    const p = packages.get(file.package);
    if (
      !p ||
      (!(p.file && normalize(p.file) === path) &&
        !trees.some(
          ({ target, prefix }) =>
            path.startsWith(prefix) && packageBoundToTree(p, target),
        ))
    )
      throw stale();
    if (!paths.has(path)) paths.set(path, false);
  }
  const report = new Report("applied", s, budget);
  for (const path of [...paths.keys()].sort(compare)) {
    const bytes = read(root, path, budget.remaining);
    report.add(path, bytes, decode(bytes), paths.get(path));
  }
  return {
    scope: "workspace",
    environment: lock.environment ?? null,
    reports: [report.output()],
  };
}
