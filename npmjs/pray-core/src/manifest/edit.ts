import { PrayError } from "../errors.js";
import { stripLineComment } from "../literal/lines.js";
import { expandStatementSurface } from "../literal/statement-surface.js";
import {
  formatPackageDeclaration,
  parseManifest,
  readManifestText,
} from "../manifest/index.js";
import type { ManifestPackage } from "../manifest/types.js";
import { writeProjectFile } from "../transaction/index.js";

export function insertManifestStatement(
  manifestText: string,
  statement: string,
): string {
  const lines = manifestText.split(/\r?\n/);
  const versionIndex = lines.findIndex((line) =>
    line.trim().startsWith("prayfile "),
  );
  const insertAt = versionIndex >= 0 ? versionIndex + 1 : 0;
  lines.splice(insertAt, 0, statement);
  return `${lines.join("\n").replace(/\n*$/, "")}\n`;
}

export function removeManifestStatement(
  manifestText: string,
  packageName: string,
): string {
  const prefixes = [
    `pray "${packageName}"`,
    `pray '${packageName}'`,
    `use "${packageName}"`,
    `include "${packageName}"`,
    `agent "${packageName}"`,
    `agent '${packageName}'`,
    `package "${packageName}"`,
    `package '${packageName}'`,
  ];
  let depth = 0;
  const lines = manifestText.split(/\r?\n/).flatMap((line) => {
    const statements = expandStatementSurface(stripLineComment(line));
    const matches = (s: string) =>
      prefixes.some((prefix) => s.startsWith(prefix));
    if (!depth && !statements.some(matches)) return [line];
    return statements.filter((statement) => {
      if (!depth && !matches(statement)) return true;
      if (statement.endsWith(" do")) depth++;
      if (statement === "end") depth--;
      return false;
    });
  });
  return `${lines.join("\n").replace(/\n*$/, "")}\n`;
}

/** Insert a package declaration into the Prayfile on disk. */
export function addPackageToManifest(
  manifestPath: string,
  name: string,
  options: { constraint?: string; path?: string; source?: string } = {},
): void {
  const manifestText = readManifestText(manifestPath);
  const manifest = parseManifest(manifestText);
  if (manifest.packages.some((packageEntry) => packageEntry.name === name)) {
    throw PrayError.manifest(`package ${name} already exists`);
  }
  const declaration: ManifestPackage = {
    name,
    constraint: options.constraint ?? "*",
    exports: [],
    targets: [],
    features: [],
    groups: [],
    optional: false,
    ...(options.path ? { path: options.path } : {}),
    ...(options.source ? { source: options.source } : {}),
  };
  const updated = insertManifestStatement(
    manifestText,
    formatPackageDeclaration(declaration),
  );
  writeProjectFile(manifestPath, updated);
}

/** Remove a package declaration from the Prayfile on disk. */
export function removePackageFromManifest(
  manifestPath: string,
  name: string,
): void {
  const manifestText = readManifestText(manifestPath);
  const manifest = parseManifest(manifestText);
  if (!manifest.packages.some((packageEntry) => packageEntry.name === name)) {
    throw PrayError.manifest(`package ${name} not found`);
  }
  const updated = removeManifestStatement(manifestText, name);
  if (
    JSON.stringify(parseManifest(updated).packages) !==
    JSON.stringify(manifest.packages.filter((p) => p.name !== name))
  )
    throw PrayError.manifest("could not isolate package declaration");
  writeProjectFile(manifestPath, updated);
}
