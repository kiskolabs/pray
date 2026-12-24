import { existsSync, readFileSync, writeFileSync } from "node:fs";
import {
  packageArchivePath,
  writePackageArchive,
} from "pray-core/archive/praypkg.js";
import { PrayError } from "pray-core/errors.js";
import { normalizeLineEndings } from "pray-core/hashing.js";
import { readLockfile } from "pray-core/lockfile/index.js";
import {
  defaultLockfilePath,
  defaultManifestPath,
} from "pray-core/lockfile/paths.js";
import {
  classifyFormatHints,
  formatRecommended,
  parseManifest,
  readManifestText,
} from "pray-core/manifest/index.js";
import {
  checkReleaseLicense,
  releaseMode,
} from "pray-core/package-spec/license.js";
import { pathOwnedPackageNames } from "pray-core/publish/remote.js";
import { defaultResolveOptions } from "pray-core/resolve/context.js";
import { resolveProject } from "pray-core/resolve/project.js";
import type { ResolvedProject } from "pray-core/resolve/types.js";

export async function runFormat(): Promise<void> {
  const manifestPath = defaultManifestPath();
  const original = readManifestText(manifestPath);
  const manifest = parseManifest(original);

  let project: ResolvedProject | undefined;
  try {
    project = await resolveProject(manifestPath, {
      ...defaultResolveOptions(),
      offline: true,
    });
  } catch {
    try {
      project = await resolveProject(manifestPath);
    } catch {
      project = undefined;
    }
  }

  if (project) {
    const hints = classifyFormatHints(project);
    const formatted = formatRecommended(manifest, hints);
    if (formatted !== original) {
      writeFileSync(manifestPath, formatted, "utf8");
    }
  }

  if (!existsSync(defaultLockfilePath(process.cwd()))) {
    return;
  }
  const lockfile = readLockfile(defaultLockfilePath(process.cwd()));
  for (const target of lockfile.target) {
    for (const output of target.outputs) {
      if (!existsSync(output)) {
        continue;
      }
      const originalOutput = readFileSync(output, "utf8");
      const formattedOutput = formatMarkerComments(
        normalizeLineEndings(originalOutput),
      );
      if (formattedOutput !== originalOutput) {
        writeFileSync(output, formattedOutput, "utf8");
      }
    }
  }
}

function formatMarkerComments(text: string): string {
  return text.replace(/<!--\s*pray:/g, "<!-- pray:");
}

export async function runPackage(args: string[] = []): Promise<void> {
  const mode = releaseMode(args);
  const project = await resolveProject(defaultManifestPath());
  const allowed = pathOwnedPackageNames(project.manifest);
  const packages = project.packages.filter((entry) =>
    allowed.includes(entry.declaration.name),
  );
  if (packages.length === 0) {
    throw PrayError.usage(
      "no path packages to package; remote dependencies are not packed",
    );
  }
  for (const entry of packages) checkReleaseLicense(entry, mode);
  for (const packageEntry of packages) {
    const outputPath = packageArchivePath(
      packageEntry.declaration.name,
      packageEntry.spec.version,
    );
    writePackageArchive(packageEntry, outputPath);
    process.stdout.write(`wrote ${outputPath}\n`);
  }
}
