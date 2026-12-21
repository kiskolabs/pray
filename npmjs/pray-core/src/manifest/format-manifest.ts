import { PrayError } from "../errors.js";
import type { ResolvedProject } from "../resolve/types.js";
import { exportKindMatchesRole, packageBound } from "./destination.js";
import {
  migrateLegacyManifest,
  type PackageFormatHint,
} from "./format-migrate.js";
import { serializeRecommended } from "./format-serialize.js";
import { parseManifestText } from "./parser.js";
import type { ExportRole, Manifest, ManifestTarget } from "./types.js";
import { canonicalManifest, manifestToJson } from "./types.js";

export type { PackageFormatHint } from "./format-migrate.js";
export function usesDestinationDsl(manifest: Manifest): boolean {
  return (
    manifest.targets.some(
      (target) =>
        (target.scoped ?? false) || (target.mode ?? "legacy") !== "legacy",
    ) ||
    manifest.packages.some((entry) => packageBound(entry) || entry.file) ||
    manifest.local.some((entry) => entry.bound ?? false)
  );
}

function hasMigratableLegacyTargets(manifest: Manifest): boolean {
  return manifest.targets.some(
    (target) =>
      !(target.scoped ?? false) &&
      (target.mode ?? "legacy") === "legacy" &&
      (target.outputs.length > 0 || target.skills.length > 0),
  );
}

export function classifyFormatHints(
  project: ResolvedProject,
): Map<string, PackageFormatHint> {
  const hints = new Map<string, PackageFormatHint>();
  for (const packageEntry of project.packages) {
    const roles: ExportRole[] = [];
    let filePath = packageEntry.declaration.file;
    for (const exportName of packageEntry.selectedExports) {
      const exportEntry = packageEntry.spec.exports.get(exportName);
      if (!exportEntry) {
        continue;
      }
      for (const role of ["fragment", "folder", "file"] as ExportRole[]) {
        if (
          exportKindMatchesRole(exportEntry.kind, role) &&
          !roles.includes(role)
        ) {
          roles.push(role);
        }
      }
      if (!filePath && exportEntry.kind === "file") {
        filePath = exportEntry.defaultPath ?? exportName;
      }
    }
    const ambiguous = roles.some(
      (role) =>
        [...packageEntry.spec.exports.values()].filter((entry) =>
          exportKindMatchesRole(entry.kind, role),
        ).length > 1,
    );
    const exports = ambiguous ? [...packageEntry.selectedExports] : [];
    hints.set(packageEntry.declaration.name, { roles, filePath, exports });
  }
  return hints;
}

export function recommendManifest(
  manifest: Manifest,
  hints: Map<string, PackageFormatHint>,
): Manifest {
  // Top-level file: bindings alone must not skip migration of legacy target blocks.
  const recommended = hasMigratableLegacyTargets(manifest)
    ? migrateLegacyManifest(manifest, hints)
    : {
        ...manifest,
        packages: manifest.packages.map((entry) => ({
          ...entry,
          exports: [...entry.exports],
          targets: [...entry.targets],
          features: [...entry.features],
          groups: [...entry.groups],
          roles: [...(entry.roles ?? [])],
        })),
        local: manifest.local.map((entry) => ({ ...entry })),
        targets: manifest.targets.map((target) => ({
          ...target,
          outputs: [...target.outputs],
          skills: [...target.skills],
          commands: [...target.commands],
          rules: [...target.rules],
          entries: [...(target.entries ?? [])],
        })),
      };
  omitContextResolvedExports(recommended, hints);
  omitDefaultSources(recommended);
  return recommended;
}

function omitContextResolvedExports(
  manifest: Manifest,
  hints: Map<string, PackageFormatHint>,
): void {
  for (const packageEntry of manifest.packages) {
    if (
      packageBound(packageEntry) &&
      packageEntry.exports.length <= 1 &&
      !hints.get(packageEntry.name)?.exports?.length
    ) {
      packageEntry.exports = [];
    }
  }
}

function packageNamespace(name: string): string | undefined {
  const separator = name.indexOf("/");
  return separator === -1 ? undefined : name.slice(0, separator);
}

function omitDefaultSources(manifest: Manifest): void {
  const soleSource =
    manifest.sources.length === 1 ? manifest.sources[0]?.name : undefined;
  const sourceNames = new Set(manifest.sources.map((source) => source.name));
  for (const packageEntry of manifest.packages) {
    const source = packageEntry.source;
    if (!source) {
      continue;
    }
    const matchesSole = soleSource === source;
    const matchesNamespace =
      packageNamespace(packageEntry.name) === source && sourceNames.has(source);
    if (matchesSole || matchesNamespace) {
      packageEntry.source = undefined;
    }
  }
}

export function formatRecommended(
  manifest: Manifest,
  hints: Map<string, PackageFormatHint>,
): string {
  const recommended = recommendManifest(manifest, hints);
  const text = serializeRecommended(recommended);
  const reparsed = parseManifestText(text);
  if (
    JSON.stringify(manifestToJson(reparsed)) !==
    JSON.stringify(manifestToJson(canonicalManifest(recommended)))
  ) {
    throw PrayError.manifest(
      "formatted Prayfile did not round-trip to an equivalent manifest",
    );
  }
  return text;
}

export type { ManifestTarget };
