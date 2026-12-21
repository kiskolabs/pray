import { dirname, join } from "node:path";
import { isDeepStrictEqual } from "node:util";
import { PrayError } from "../errors.js";
import type { ManifestPackage, ManifestSource } from "../manifest/types.js";
import {
  recordedPackageVersion,
  satisfyPackageConstraint,
} from "../package-spec/index.js";
import type { PackageDependency } from "../package-spec/types.js";
import { NoRegistryVersion } from "../registry/selection.js";
import { validatePackageName } from "../sync/path-safety.js";
import { Observed } from "./choices.js";
import { parentOrder } from "./deps.js";
import { impliedSourceName } from "./implied-source.js";
import {
  combinedConstraint,
  type ParentChange,
  repairParents,
} from "./parent-search.js";
import type { ResolvedPackage } from "./types.js";

export async function resolveRequiredPackages(
  roots: ManifestPackage[],
  sources: ReadonlyMap<string, ManifestSource>,
  resolveOne: (declaration: ManifestPackage) => Promise<ResolvedPackage>,
): Promise<ResolvedPackage[]> {
  let previous: Map<string, ResolvedPackage> | undefined;
  const reordered = new Set<string>();
  const tried = new Map<string, (string | undefined)[]>();
  const observed = new Observed();
  const history: ParentChange[] = [];
  const misses = new Map<string, [ManifestPackage, string]>();
  for (;;) {
    const {
      packages: selected,
      conflict,
      failures,
      unavailable,
    } = await resolvePass(
      roots,
      sources,
      resolveOne,
      reordered,
      misses,
      previous,
    );
    if (failures.size) {
      if (
        failures.size !== unavailable.length ||
        !(await repairParents(
          roots,
          selected,
          unavailable,
          tried,
          history,
          observed,
          resolveOne,
        ))
      ) {
        throw PrayError.resolution([...failures.values()].join("\n"));
      }
      reordered.clear();
    } else if (!conflict) {
      if (!previous) return [...selected.values()];
      const explicit = roots.map(({ name }) => selected.get(name)!);
      return [
        ...explicit,
        ...[...selected.values()].filter((entry) => !entry.explicit),
      ];
    }
    previous = selected;
  }
}

async function resolvePass(
  roots: ManifestPackage[],
  sources: ReadonlyMap<string, ManifestSource>,
  resolveOne: (declaration: ManifestPackage) => Promise<ResolvedPackage>,
  reordered: Set<string>,
  misses: Map<string, [ManifestPackage, string]>,
  previous?: Map<string, ResolvedPackage>,
) {
  const declarations = new Map<string, ManifestPackage>();
  const queue = previous ? parentOrder(previous) : [];
  const explicit = new Set(roots.map((root) => root.name));
  let conflict = false;
  const unavailable: string[] = [];
  for (const root of roots) {
    if (declarations.has(root.name)) {
      throw PrayError.resolution(`duplicate package declaration: ${root.name}`);
    }
    declarations.set(root.name, { ...root });
    queue.push(root.name);
  }
  const packages = new Map<string, ResolvedPackage>();
  const failures = new Map<string, string>();
  for (const name of queue) {
    const declaration = declarations.get(name);
    if (!declaration || packages.has(name) || failures.has(name)) continue;
    if (declaration.constraint.includes(",")) {
      declaration.constraint = [
        ...new Set(declaration.constraint.split(",")),
      ].join(",");
    }
    const miss = misses.get(name);
    if (miss && isDeepStrictEqual(miss[0], declaration)) {
      unavailable.push(name);
      failures.set(name, miss[1]);
      continue;
    }
    try {
      const cached = previous?.get(name);
      const selected =
        cached && isDeepStrictEqual(cached.declaration, declaration)
          ? cached
          : await resolveOne(declaration);
      selected.explicit = explicit.has(name);
      packages.set(name, selected);
      for (const dependency of selected.spec.dependencies) {
        if (dependency.optional || packages.has(dependency.name)) continue;
        const existing = declarations.get(dependency.name);
        if (existing) {
          existing.constraint = combinedConstraint(
            existing.constraint,
            dependency.constraint,
          );
        } else {
          const generated = dependencyDeclaration(
            declaration,
            dependency,
            sources,
          );
          declarations.set(generated.name, generated);
          queue.push(generated.name);
        }
      }
    } catch (error) {
      if (
        error instanceof PrayError &&
        (error.kind === "parse" || error.kind === "render")
      )
        throw error;
      const message = `${name}: ${error instanceof Error ? error.message : String(error)}`;
      if (error instanceof NoRegistryVersion) {
        unavailable.push(name);
        misses.set(name, [{ ...declaration }, message]);
      }
      failures.set(name, message);
    }
  }
  if (failures.size) return { packages, conflict, failures, unavailable };

  for (const selected of packages.values()) {
    for (const dependency of selected.spec.dependencies) {
      if (dependency.optional) continue;
      const target = packages.get(dependency.name)!;
      try {
        satisfyPackageConstraint(target.spec, dependency.constraint);
      } catch {
        if (target.registryLatestVersion) {
          if (conflict) continue;
          const key = JSON.stringify([
            selected.declaration.name,
            selected.spec.version,
            dependency.name,
            target.spec.version,
          ]);
          if (!reordered.has(key)) {
            reordered.add(key);
            conflict = true;
            continue;
          }
        }
        throw PrayError.resolution(
          `dependency ${selected.declaration.name} -> ${dependency.name} requires ${dependency.constraint}, but selected version is ${recordedPackageVersion(target.spec)}`,
        );
      }
    }
  }
  return { packages, conflict, failures, unavailable };
}

function dependencyDeclaration(
  parent: ManifestPackage,
  dependency: PackageDependency,
  sources: ReadonlyMap<string, ManifestSource>,
): ManifestPackage {
  validatePackageName(dependency.name);
  const declaration: ManifestPackage = {
    name: dependency.name,
    constraint: dependency.constraint,
    exports: [],
    targets: [],
    features: [],
    groups: [],
    optional: false,
  };
  if (parent.source) return { ...declaration, source: parent.source };
  if (parent.path) {
    return {
      ...declaration,
      path: join(dirname(parent.path), dependency.name.split("/").at(-1)!),
    };
  }
  const source = impliedSourceName(parent, sources);
  if (source) return { ...declaration, source };
  throw PrayError.resolution(
    `cannot resolve transitive dependency ${dependency.name} of ${parent.name}; declare a source or path for the parent`,
  );
}
