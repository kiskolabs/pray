import { dirname, join } from "node:path";
import { PrayError } from "../errors.js";
import type { ManifestPackage, ManifestSource } from "../manifest/types.js";
import {
  recordedPackageVersion,
  satisfyPackageConstraint,
} from "../package-spec/index.js";
import type { PackageDependency } from "../package-spec/types.js";
import { validatePackageName } from "../sync/path-safety.js";
import type { ResolvedPackage } from "./types.js";

export async function resolveRequiredPackages(
  roots: ManifestPackage[],
  sources: ReadonlyMap<string, ManifestSource>,
  resolveOne: (declaration: ManifestPackage) => Promise<ResolvedPackage>,
): Promise<ResolvedPackage[]> {
  const declarations = new Map<string, ManifestPackage>();
  const queue: string[] = [];
  for (const root of roots) {
    if (declarations.has(root.name)) {
      throw PrayError.resolution(`duplicate package declaration: ${root.name}`);
    }
    declarations.set(root.name, { ...root });
    queue.push(root.name);
  }
  const packages = new Map<string, ResolvedPackage>();
  const failures: string[] = [];
  for (const [index, name] of queue.entries()) {
    const declaration = declarations.get(name)!;
    try {
      const selected = await resolveOne(declaration);
      selected.explicit = index < roots.length;
      packages.set(name, selected);
      for (const dependency of selected.spec.dependencies) {
        if (dependency.optional) continue;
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
      failures.push(
        `${name}: ${error instanceof Error ? error.message : String(error)}`,
      );
    }
  }
  if (failures.length > 0) throw PrayError.resolution(failures.join("\n"));

  for (const selected of packages.values()) {
    for (const dependency of selected.spec.dependencies) {
      if (dependency.optional) continue;
      const target = packages.get(dependency.name)!;
      try {
        satisfyPackageConstraint(target.spec, dependency.constraint);
      } catch {
        throw PrayError.resolution(
          `dependency ${selected.declaration.name} -> ${dependency.name} requires ${dependency.constraint}, but selected version is ${recordedPackageVersion(target.spec)}`,
        );
      }
    }
  }
  return [...packages.values()];
}

function combinedConstraint(existing: string, incoming: string): string {
  if (!existing || existing === "*") return incoming;
  if (!incoming || incoming === "*" || incoming === existing) return existing;
  return `${existing},${incoming}`;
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
  if (sources.size === 1)
    return { ...declaration, source: sources.keys().next().value! };
  throw PrayError.resolution(
    `cannot resolve transitive dependency ${dependency.name} of ${parent.name}; declare a source or path for the parent`,
  );
}
