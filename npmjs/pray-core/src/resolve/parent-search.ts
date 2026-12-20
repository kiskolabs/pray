import { isDeepStrictEqual } from "node:util";
import { versionSatisfies } from "../constraint.js";
import type { ManifestPackage } from "../manifest/types.js";
import { NoRegistryVersion } from "../registry/selection.js";
import { exact, type Observed } from "./choices.js";
import type { ResolvedPackage } from "./types.js";

export type ParentChange = [ManifestPackage, string, string];

export async function repairParents(
  roots: ManifestPackage[],
  packages: Map<string, ResolvedPackage>,
  unavailable: string[],
  tried: Map<string, (string | undefined)[]>,
  history: ParentChange[],
  observed: Observed,
  resolveOne: (declaration: ManifestPackage) => Promise<ResolvedPackage>,
): Promise<boolean> {
  const parents = new Map<string, Set<string>>();
  for (const [name, entry] of packages) {
    for (const edge of entry.spec.dependencies) {
      if (edge.optional) continue;
      const names = parents.get(edge.name) ?? new Set<string>();
      names.add(name);
      parents.set(edge.name, names);
    }
  }
  if (unavailable.some((name) => !parents.has(name))) return false;
  const pins = new Map<string, string>();
  for (const root of roots) {
    const pin = exact(root.constraint);
    if (pin) pins.set(root.name, pin);
  }
  const fixed = new Map<string, string>();
  for (const name of pins.keys()) {
    for (const edge of packages.get(name)?.spec.dependencies ?? []) {
      if (edge.optional) continue;
      const pin = exact(edge.constraint);
      if (!pin) continue;
      if (fixed.has(edge.name) && fixed.get(edge.name) !== pin) return false;
      fixed.set(edge.name, pin);
    }
  }
  const targets = unavailable.sort();
  for (const target of targets) {
    const names = parents.get(target);
    if (!names) continue;
    parents.delete(target);
    const pin = pins.get(target);
    let changed = false;
    const ordered = [...names].sort();
    const branch = ordered.find((name) =>
      changedParent(packages.get(name)!, history),
    );
    for (const name of ordered) {
      const parent = packages.get(name)!;
      if (pin && acceptsDependency(parent, target, pin)) continue;
      targets.push(name);
      const replacement = await alternativeParent(
        parent,
        target,
        pins,
        tried,
        history,
        branch,
        resolveOne,
      );
      if (!replacement) continue;
      if (!pin) {
        observed.remember(parent, replacement);
        history.push([
          parent.declaration,
          parent.spec.version,
          replacement.spec.version,
        ]);
      }
      replacement.declaration = parent.declaration;
      packages.set(name, replacement);
      if (!pin || !parent.explicit) return true;
      changed = true;
    }
    if (changed) return true;
  }
  for (let index = history.length - 1; index >= 0; index--) {
    const [declaration, previous, chosen] = history[index]!;
    if (!targets.includes(declaration.name)) continue;
    history.splice(index, 1);
    const current = packages.get(declaration.name);
    if (
      !current ||
      current.spec.version !== chosen ||
      !isDeepStrictEqual(current.declaration, declaration)
    )
      continue;
    await restore(declaration, previous);
    return true;
  }
  return observed.combine(roots, packages, restore);

  async function restore(declaration: ManifestPackage, version: string) {
    const constraint = combinedConstraint(
      declaration.constraint,
      `=${version}`,
    );
    const restored = await resolveOne({ ...declaration, constraint });
    restored.declaration = declaration;
    packages.set(declaration.name, restored);
  }
}

function changedParent(parent: ResolvedPackage, history: ParentChange[]) {
  return history.some(
    ([entry, , chosen]) =>
      chosen === parent.spec.version &&
      isDeepStrictEqual(entry, parent.declaration),
  );
}

async function alternativeParent(
  parent: ResolvedPackage,
  target: string,
  pins: ReadonlyMap<string, string>,
  tried: Map<string, (string | undefined)[]>,
  history: ParentChange[],
  branch: string | undefined,
  resolveOne: (declaration: ManifestPackage) => Promise<ResolvedPackage>,
): Promise<ResolvedPackage | undefined> {
  const { declaration, spec } = parent;
  if (
    !parent.registryLatestVersion ||
    declaration.constraint
      .split(",")
      .some((rule) => rule.trim().replace(/^=/, "").trim() === spec.version)
  )
    return;
  const changed = changedParent(parent, history);
  const key = JSON.stringify([target, declaration.name, spec.version]);
  const attempts = tried.get(key) ?? [];
  const peer = changed ? undefined : branch;
  if (attempts.includes(peer) || (peer && attempts.filter(Boolean).length >= 2))
    return;
  attempts.push(peer);
  tried.set(key, attempts);
  for (const higher of [true, false]) {
    if (higher && (parent.registryLatestVersion === spec.version || changed))
      continue;
    const base = higher
      ? combinedConstraint(declaration.constraint, `>${spec.version}`)
      : declaration.constraint;
    let upper = higher ? undefined : spec.version;
    for (;;) {
      const constraint = upper ? combinedConstraint(base, `<${upper}`) : base;
      let candidate: ResolvedPackage;
      try {
        candidate = await resolveOne({ ...declaration, constraint });
      } catch (error) {
        if (error instanceof NoRegistryVersion) break;
        throw error;
      }
      upper = candidate.spec.version;
      if (
        history.some(
          ([entry, old]) => entry.name === declaration.name && old === upper,
        )
      )
        continue;
      if (
        !candidate.spec.dependencies.every((edge) => {
          const pin = pins.get(edge.name);
          return (
            edge.optional || !pin || versionSatisfies(pin, edge.constraint)
          );
        })
      )
        continue;
      if (pins.has(target) || relaxesDependency(parent, candidate, target))
        return candidate;
    }
  }
  return undefined;
}

function acceptsDependency(
  entry: ResolvedPackage,
  target: string,
  pin: string,
): boolean {
  return entry.spec.dependencies.every(
    (edge) =>
      edge.optional ||
      edge.name !== target ||
      versionSatisfies(pin, edge.constraint),
  );
}

function relaxesDependency(
  old: ResolvedPackage,
  replacement: ResolvedPackage,
  target: string,
): boolean {
  const rules = (entry: ResolvedPackage) =>
    entry.spec.dependencies
      .filter((edge) => !edge.optional && edge.name === target)
      .map((edge) => edge.constraint);
  const before = rules(old);
  const after = rules(replacement);
  if (isDeepStrictEqual(before, after)) return false;
  return !after.some((clause) => {
    const version = clause.replace(/^=/, "").trim();
    return (
      /^\d+\.\d+\.\d+$/.test(version) &&
      before.every((rule) => versionSatisfies(version, rule))
    );
  });
}

export function combinedConstraint(existing: string, incoming: string): string {
  if (!existing || existing === "*") return incoming;
  if (!incoming || incoming === "*" || incoming === existing) return existing;
  return `${existing},${incoming}`;
}
