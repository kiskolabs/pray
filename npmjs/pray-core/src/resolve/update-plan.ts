import { createHash } from "node:crypto";
import { basename } from "node:path";
import { PrayError } from "../errors.js";
import type { LockedPackage, Lockfile } from "../lockfile/types.js";
import { parseManifest } from "../manifest/index.js";
import { findPrayspecFile } from "../package-spec/discovery.js";
import { parsePackageSpecText } from "../package-spec/parser.js";
import { renderPackageSpec } from "../package-spec/render.js";
import { treeHashForRoot } from "../package-spec/tree-hash.js";
import { readSourceFile } from "../source-path.js";
import type {
  PathAction,
  Pin,
  PlanPackage,
  UpdatePlan,
} from "../update-preview.js";
import { type GitForkChanges, localFiles } from "./git-fork.js";
import type { ResolvedProject } from "./types.js";

function pin(entry: LockedPackage | undefined, constraint: string): Pin | null {
  if (!entry) return null;
  const git = entry.git_upstream;
  const selected = entry.upstream ?? entry;
  return {
    constraint: git ? null : constraint,
    version: git ? null : selected.version,
    commit: git?.commit ?? null,
    tree: (git ?? selected).tree_hash.replace(/^sha256:/, ""),
    artifact: git ? null : selected.artifact_hash.replace(/^sha256:/, ""),
  };
}

function paths(changes: GitForkChanges) {
  return new Set([
    ...changes.base.keys(),
    ...changes.upstream.keys(),
    ...changes.before.keys(),
  ]);
}

function sha256Hex(bytes: Buffer | string) {
  return createHash("sha256").update(bytes).digest("hex");
}

export function displayActions(
  changes: GitForkChanges,
): Pick<PathAction, "path" | "action">[] {
  const lines = new Set(changes.lineMerged);
  return [...paths(changes)]
    .sort((a, b) => Buffer.compare(Buffer.from(a), Buffer.from(b)))
    .map((path) => {
      const a = changes.before.get(path),
        b = changes.after.get(path);
      return {
        path,
        action:
          a === b || (a && b && a.equals(b))
            ? "kept"
            : !b
              ? "deleted"
              : lines.has(path)
                ? "line-merged"
                : "replaced",
      };
    });
}

export function actions(changes: GitForkChanges): PathAction[] {
  const hash = (value?: Buffer) => (value ? sha256Hex(value) : null);
  return displayActions(changes).map(({ path, action }) => {
    const local = changes.before.get(path),
      result = changes.after.get(path);
    const base = changes.base.get(path),
      upstream = changes.upstream.get(path);
    const before = hash(local),
      after = hash(result);
    return {
      path,
      action,
      before,
      after,
      base: base && local?.equals(base) ? before : hash(base),
      upstream: upstream && result?.equals(upstream) ? after : hash(upstream),
    };
  });
}

export function projectPlan(
  project: ResolvedProject,
  previous: Lockfile | undefined,
  updated: Lockfile,
  selected: string | undefined,
  before: string,
  after: string,
  lock?: Buffer,
): UpdatePlan {
  const original = parseManifest(before);
  const packages: PlanPackage[] = [];
  const oldEntries = new Map(previous?.package.map((row) => [row.name, row]));
  const newEntries = new Map(updated.package.map((row) => [row.name, row]));
  for (const entry of project.packages) {
    const { declaration, gitForkChanges: changes, specBefore } = entry;
    const { name, source } = declaration;
    if (!specBefore) throw PrayError.integrity("missing prayspec for update");
    const match = (row: LockedPackage | undefined) =>
      row?.source === source ? row : undefined;
    const old = match(oldEntries.get(name));
    const current = match(newEntries.get(name));
    if (
      selected &&
      name !== selected &&
      !changes &&
      old?.version === current?.version
    )
      continue;
    const oldConstraint =
      parsePackageSpecText(specBefore.toString("utf8")).upstream?.constraint ??
      original.packages.find((pkg) => pkg.name === name)?.constraint ??
      declaration.constraint;
    const next = changes
      ? (changes.specAfter ?? Buffer.from(renderPackageSpec(entry.spec)))
      : specBefore;
    packages.push({
      name,
      source: entry.upstream?.source ?? source ?? null,
      from: pin(old, oldConstraint),
      to: pin(
        current,
        entry.spec.upstream?.constraint ?? declaration.constraint,
      ),
      spec_before: sha256Hex(specBefore),
      spec_after: sha256Hex(next),
      paths: changes ? actions(changes) : [],
    });
  }
  return {
    version: 1,
    manifest_before: sha256Hex(before),
    manifest_after: sha256Hex(after),
    lock_before: lock ? sha256Hex(lock) : null,
    packages,
  };
}

export function verifyUpdateInputs(
  project: ResolvedProject,
  phase: "before" | "after",
) {
  for (const entry of project.packages) {
    if (!entry.declaration.path) continue;
    const { root, gitForkChanges: changes } = entry;
    const spec = readSourceFile(
      root,
      basename(findPrayspecFile(root)),
      "prayspec",
    );
    const stale = () =>
      PrayError.integrity(
        `${entry.declaration.name} changed. Run \`pray plan\` again.`,
      );
    const expected =
      phase === "after" && changes
        ? (changes.specAfter ?? Buffer.from(renderPackageSpec(entry.spec)))
        : entry.specBefore;
    if (!expected?.equals(spec)) throw stale();
    if (changes) {
      const files = localFiles(root, paths(changes));
      if (files.size !== changes[phase].size) throw stale();
      for (const [path, bytes] of files)
        if (!changes[phase].get(path)?.equals(bytes)) throw stale();
    } else if (treeHashForRoot(root, entry.spec) !== entry.treeHash)
      throw stale();
  }
}
