import {
  bindLocalEntry,
  bindPackageEntry,
  newDestinationTarget,
  packageRoles,
} from "./destination.js";
export interface PackageFormatHint {
  roles: ExportRole[];
  filePath?: string;
  /** Export names that must stay explicit after migration when a role is ambiguous. */
  exports?: string[];
}

import { targetHasExtras } from "./format-serialize.js";
import type {
  ExportRole,
  Manifest,
  ManifestLocal,
  ManifestPackage,
} from "./types.js";

export function migrateLegacyManifest(
  manifest: Manifest,
  hints: Map<string, PackageFormatHint>,
): Manifest {
  const next: Manifest = {
    ...manifest,
    targets: [],
    packages: manifest.packages.map((entry) => ({
      ...entry,
      exports: [...entry.exports],
      targets: [...entry.targets],
      features: [...entry.features],
      groups: [...entry.groups],
      roles: [...(entry.roles ?? [])],
    })),
    local: manifest.local.map((entry) => ({ ...entry })),
    symbols: { ...(manifest.symbols ?? {}) },
  };

  applyFormatHints(next.packages, hints);

  const composePaths = uniquePaths(
    manifest.targets.flatMap((target) =>
      target.outputs.map((path) => [path, target.name] as [string, string]),
    ),
  );
  const treePaths = uniquePaths(
    manifest.targets.flatMap((target) =>
      target.skills.map((path) => [path, target.name] as [string, string]),
    ),
  );

  for (const [path, targetNames] of composePaths) {
    const target = newDestinationTarget("compose", path);
    for (const local of localsForCompose(next.local)) {
      bindLocalEntry(target, local.path);
      const entry = next.local.find(
        (candidate) => candidate.path === local.path,
      );
      if (entry) {
        entry.bound = true;
      }
    }
    for (const packageEntry of packagesForRole(
      next.packages,
      "fragment",
      targetNames,
    )) {
      bindPackageEntry(target, packageEntry.name);
      markPackageBound(next.packages, packageEntry.name, "fragment");
    }
    next.targets.push(target);
  }

  for (const [path, targetNames] of treePaths) {
    const target = newDestinationTarget("tree", path);
    for (const packageEntry of packagesForRole(
      next.packages,
      "folder",
      targetNames,
    )) {
      bindPackageEntry(target, packageEntry.name);
      markPackageBound(next.packages, packageEntry.name, "folder");
    }
    next.targets.push(target);
  }

  for (const packageEntry of next.packages) {
    if (packageEntry.file) {
      packageEntry.bound = true;
      const roles = packageRoles(packageEntry);
      if (!roles.includes("file")) {
        roles.push("file");
      }
      packageEntry.roles = roles;
    }
  }
  for (const local of next.local) {
    if (local.bound) {
      local.position = "after";
    }
  }

  for (const target of manifest.targets) {
    if (targetHasExtras(target)) {
      next.targets.push({
        name: target.name,
        outputs: [],
        skills: [],
        commands: target.commands,
        rules: target.rules,
        maxBytes: target.maxBytes,
        mode: "legacy",
        scoped: false,
        entries: [],
      });
    }
  }

  return next;
}

function applyFormatHints(
  packages: ManifestPackage[],
  hints: Map<string, PackageFormatHint>,
): void {
  for (const packageEntry of packages) {
    const hint = hints.get(packageEntry.name);
    if (hint) {
      const roles = packageRoles(packageEntry);
      for (const role of hint.roles) {
        if (!roles.includes(role)) {
          roles.push(role);
        }
      }
      packageEntry.roles = roles;
      if (!packageEntry.file) {
        packageEntry.file = hint.filePath;
      }
      if (
        packageEntry.exports.length === 0 &&
        hint.exports &&
        hint.exports.length > 0
      ) {
        packageEntry.exports = [...hint.exports];
      }
    }
    if (packageEntry.file && !packageRoles(packageEntry).includes("file")) {
      const roles = packageRoles(packageEntry);
      roles.push("file");
      packageEntry.roles = roles;
    }
  }
}

function uniquePaths(
  items: Array<[string, string]>,
): Array<[string, Set<string>]> {
  const map = new Map<string, Set<string>>();
  for (const [path, targetName] of items) {
    const set = map.get(path) ?? new Set<string>();
    set.add(targetName);
    map.set(path, set);
  }
  return [...map.entries()].sort(([left], [right]) =>
    left.localeCompare(right),
  );
}

function localsForCompose(locals: ManifestLocal[]): ManifestLocal[] {
  const before: ManifestLocal[] = [];
  const after: ManifestLocal[] = [];
  for (const local of locals) {
    if (local.bound) {
      continue;
    }
    if (local.position === "before") {
      before.push(local);
    } else {
      after.push(local);
    }
  }
  return [...before, ...after];
}

function packagesForRole(
  packages: ManifestPackage[],
  role: ExportRole,
  targetNames: Set<string>,
): ManifestPackage[] {
  return packages.filter((packageEntry) => {
    if (packageEntry.file) {
      return false;
    }
    if (
      packageEntry.targets.length > 0 &&
      !packageEntry.targets.some((name) => targetNames.has(name))
    ) {
      return false;
    }
    return packageRoles(packageEntry).includes(role);
  });
}

function markPackageBound(
  packages: ManifestPackage[],
  name: string,
  role: ExportRole,
): void {
  const packageEntry = packages.find((entry) => entry.name === name);
  if (!packageEntry) {
    return;
  }
  packageEntry.bound = true;
  const roles = packageRoles(packageEntry);
  if (!roles.includes(role)) {
    roles.push(role);
  }
  packageEntry.roles = roles;
}
