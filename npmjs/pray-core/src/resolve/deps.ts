import { PrayError } from "../errors.js";
import {
  recordedPackageVersion,
  satisfyPackageConstraint,
} from "../package-spec/index.js";
import { findDependencyCycle } from "./dependency-graph.js";
import type { ResolvedPackage } from "./types.js";

export function rejectDependencyCycles(packages: ResolvedPackage[]): void {
  if (
    packages.every((packageEntry) =>
      packageEntry.spec.dependencies.every((dependency) => dependency.optional),
    )
  ) {
    return;
  }
  const edges = new Map<string, string[]>();
  for (const packageEntry of packages) {
    edges.set(
      packageEntry.declaration.name,
      packageEntry.spec.dependencies
        .filter((dependency) => !dependency.optional)
        .map((dependency) => dependency.name),
    );
  }
  const cycle = findDependencyCycle(edges);
  if (!cycle) {
    return;
  }
  throw PrayError.resolution(
    `dependency cycle detected: ${cycle.join(" -> ")}`,
  );
}

export function validateOptionalReferrals(packages: ResolvedPackage[]): void {
  if (
    packages.every((packageEntry) =>
      packageEntry.spec.dependencies.every(
        (dependency) => !dependency.optional,
      ),
    )
  ) {
    return;
  }
  const packagesByName = new Map(
    packages.map((packageEntry) => [
      packageEntry.declaration.name,
      packageEntry,
    ]),
  );
  for (const packageEntry of packages) {
    for (const dependency of packageEntry.spec.dependencies) {
      if (!dependency.optional) continue;
      const target = packagesByName.get(dependency.name);
      if (!target) continue;
      try {
        satisfyPackageConstraint(target.spec, dependency.constraint);
      } catch {
        throw PrayError.resolution(
          `optional referral ${packageEntry.declaration.name} -> ${dependency.name} requires ${dependency.constraint}, but selected version is ${recordedPackageVersion(target.spec)}`,
        );
      }
    }
  }
}

export function parentOrder(
  packages: ReadonlyMap<string, ResolvedPackage>,
): string[] {
  const incoming = new Map<string, number>();
  for (const entry of packages.values()) {
    for (const edge of entry.spec.dependencies) {
      if (!edge.optional)
        incoming.set(edge.name, (incoming.get(edge.name) ?? 0) + 1);
    }
  }
  const order = [...packages.keys()].filter((name) => !incoming.has(name));
  for (const name of order) {
    for (const edge of packages.get(name)?.spec.dependencies ?? []) {
      if (edge.optional) continue;
      const count = incoming.get(edge.name)! - 1;
      incoming.set(edge.name, count);
      if (!count) order.push(edge.name);
    }
  }
  return order;
}
