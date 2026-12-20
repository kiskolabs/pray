import { isDeepStrictEqual } from "node:util";
import type { ManifestPackage } from "../manifest/types.js";
import type { ResolvedPackage } from "./types.js";

export const exact = (rule: string) =>
  rule.trim().match(/^=?\s*(\d+\.\d+\.\d+)$/)?.[1];

type Pins = [string, string][];
function pins(parent: ResolvedPackage) {
  const values: Pins = [];
  for (const edge of parent.spec.dependencies) {
    const version = exact(edge.constraint);
    if (!edge.optional && version) values.push([edge.name, version]);
  }
  return values;
}

export class Observed {
  private pairs = new Map<string, [ManifestPackage, Map<string, Pins>]>();
  private used = false;

  remember(parent: ResolvedPackage, other: ResolvedPackage) {
    const { declaration, spec } = parent;
    if (this.used || !parent.explicit || this.pairs.has(declaration.name))
      return;
    this.pairs.set(declaration.name, [
      declaration,
      new Map([
        [spec.version, pins(parent)],
        [other.spec.version, pins(other)],
      ]),
    ]);
  }

  async combine(
    roots: ManifestPackage[],
    packages: Map<string, ResolvedPackage>,
    restore: (declaration: ManifestPackage, version: string) => Promise<void>,
  ) {
    if (this.used || !this.pairs.size) return false;
    this.used = true;
    const options: Pins[] = [];
    const variable = new Map<number, [ResolvedPackage, string[]]>();
    for (const { name } of roots) {
      const current = packages.get(name);
      if (!current) continue;
      const pair = this.pairs.get(name);
      if (
        pair &&
        isDeepStrictEqual(current.declaration, pair[0]) &&
        pair[1].has(current.spec.version)
      ) {
        variable.set(options.length, [current, [...pair[1].keys()]]);
        options.push(...pair[1].values());
      } else {
        const fixed = pins(current);
        options.push(fixed, fixed);
      }
    }
    const chosen = compatible(options);
    if (!chosen) return false;
    let changed = false;
    for (const [index, [current, versions]] of variable) {
      const version = versions[chosen.has(index) ? 0 : 1]!;
      if (version === current.spec.version) continue;
      await restore(current.declaration, version);
      changed = true;
    }
    return changed;
  }
}

// Consecutive choices are alternatives. A conflicting pin forces the other choice.
function compatible(options: Pins[]) {
  const claims = new Map<string, [number, string][]>();
  for (const [index, pins] of options.entries()) {
    for (const [name, version] of pins) {
      const entries = claims.get(name) ?? [];
      entries.push([index, version]);
      claims.set(name, entries);
    }
  }
  const chosen = new Set<number>();
  function force(start: number) {
    const forced = new Set<number>();
    const pending = [start];
    const expanded = new Map<string, string>();
    while (pending.length) {
      const choice = pending.pop()!;
      if (forced.has(choice) || chosen.has(choice)) continue;
      if (forced.has(choice ^ 1) || chosen.has(choice ^ 1)) return false;
      forced.add(choice);
      for (const [name, version] of options[choice]!) {
        if (expanded.get(name) === version) continue;
        if (expanded.has(name)) return false;
        expanded.set(name, version);
        for (const [other, pin] of claims.get(name)!) {
          if (pin !== version) pending.push(other ^ 1);
        }
      }
    }
    for (const choice of forced) chosen.add(choice);
    return true;
  }
  for (let index = 0; index < options.length; index += 2) {
    if (chosen.has(index) || chosen.has(index + 1)) continue;
    if (!force(index) && !force(index + 1)) return;
  }
  return chosen;
}
