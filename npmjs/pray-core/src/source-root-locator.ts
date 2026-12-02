import { spawnSync } from "node:child_process";
import { readFileSync, statSync } from "node:fs";
import { dirname, isAbsolute, join } from "node:path";
import { PrayError } from "./errors.js";
import {
  DEFAULT_HOST_PRAYERS_SUBDIR,
  type HostPackageLocation,
  validateHostPackageName,
  validateHostSubdir,
} from "./host-source-kinds.js";
import type { ResolveOptions } from "./resolve/context.js";
import { declaredSourceDirectory } from "./source-path.js";

export type {
  HostPackageLocation,
  HostSourceKind,
} from "./host-source-kinds.js";
export {
  DEFAULT_HOST_PRAYERS_SUBDIR,
  HOST_SOURCE_KINDS,
  hostManagerKeywords,
  isHostSourceKind,
  validateHostSubdir,
} from "./host-source-kinds.js";

export function locateHostPackage(
  projectRoot: string,
  kind: string,
  packageName: string,
  options: ResolveOptions,
  cargoPackages: CargoPackages,
): HostPackageLocation {
  validateHostPackageName(kind, packageName);
  const override = options.hostPackages?.get(`${kind}\0${packageName}`);
  if (override) {
    return override;
  }
  switch (kind) {
    case "gem":
      return probeGem(projectRoot, packageName);
    case "npm":
      return probeNpm(projectRoot, packageName);
    case "crate":
      return cargoPackages.locate(projectRoot, packageName);
    case "hex":
      return probeHex(projectRoot, packageName);
    case "pypi":
      return probePypi(projectRoot, packageName);
    default:
      throw PrayError.unsupported(
        `source kind ${kind} is not a host package locator`,
      );
  }
}

export function hostPrayersDirectory(
  location: HostPackageLocation,
  kind: string,
  packageName: string,
  subdir?: string,
): string {
  const relative = subdir ?? DEFAULT_HOST_PRAYERS_SUBDIR;
  validateHostSubdir(relative);
  const label = `${kind} package ${packageName} prayers directory`;
  const directory = declaredSourceDirectory(
    location.installRoot,
    relative,
    label,
  );
  if (!isDirectory(directory)) {
    throw PrayError.resolution(`${label} was not found: ${relative}`);
  }
  return directory;
}

function isDirectory(path: string): boolean {
  try {
    return statSync(path, { throwIfNoEntry: false })?.isDirectory() ?? false;
  } catch (error) {
    if (error instanceof Error && "code" in error && error.code === "ENOTDIR") {
      return false;
    }
    throw error;
  }
}

function missingHostPackage(kind: string, packageName: string): Error {
  return PrayError.resolution(
    `${kind} package ${packageName} was not found in the project install tree`,
  );
}

function metadataField(text: string, label: string): string | undefined {
  return (
    text
      .split(/\r?\n/)
      .map((line) => line.trimStart())
      .find((line) => line.startsWith(label))
      ?.slice(label.length)
      .trim() || undefined
  );
}

function findGemfile(directory: string): string | undefined {
  for (const name of ["Gemfile", "gems.rb"]) {
    const candidate = join(directory, name);
    if (statSync(candidate, { throwIfNoEntry: false })?.isFile())
      return candidate;
  }
  const parent = dirname(directory);
  return parent === directory ? undefined : findGemfile(parent);
}

function probeGem(
  projectRoot: string,
  packageName: string,
): HostPackageLocation {
  const gemfile = findGemfile(projectRoot);
  if (!gemfile) throw missingHostPackage("gem", packageName);
  const result = spawnSync("bundle", ["info", packageName], {
    cwd: projectRoot,
    encoding: "utf8",
    env: { ...process.env, BUNDLE_FROZEN: "true", BUNDLE_GEMFILE: gemfile },
  });
  if (result.status !== 0) throw missingHostPackage("gem", packageName);
  const pathLine = result.stdout
    .split(/\r?\n/)
    .reverse()
    .find((line) => line.startsWith("\tPath: "));
  const installRoot = pathLine?.slice("\tPath: ".length);
  if (!installRoot || !isAbsolute(installRoot) || !isDirectory(installRoot)) {
    throw missingHostPackage("gem", packageName);
  }
  const heading = `* ${packageName} (`;
  const version = result.stdout
    .split(/\r?\n/)
    .map((line) => line.trim())
    .find((line) => line.startsWith(heading) && line.endsWith(")"))
    ?.slice(heading.length, -1)
    .split(/\s+/, 1)[0];
  return { installRoot, version };
}

function probeNpm(
  projectRoot: string,
  packageName: string,
): HostPackageLocation {
  const candidate = join(projectRoot, "node_modules", packageName);
  if (!isDirectory(candidate)) {
    throw missingHostPackage("npm", packageName);
  }
  let version: string | undefined;
  try {
    const raw = readFileSync(join(candidate, "package.json"), "utf8");
    const parsed: unknown = JSON.parse(raw)?.version;
    version = typeof parsed === "string" ? parsed : undefined;
  } catch {
    version = undefined;
  }
  return { installRoot: candidate, version };
}

export class CargoPackages {
  private packages: Map<string, HostPackageLocation | undefined> | undefined;

  locate(projectRoot: string, packageName: string): HostPackageLocation {
    this.packages ??= readCargoPackages(projectRoot);
    const location = this.packages.get(packageName);
    if (location) return location;
    if (this.packages.has(packageName)) {
      throw PrayError.resolution(
        `crate package ${packageName} has multiple entries in the project install tree`,
      );
    }
    throw missingHostPackage("crate", packageName);
  }
}

function readCargoPackages(
  projectRoot: string,
): Map<string, HostPackageLocation | undefined> {
  const result = spawnSync(
    "cargo",
    ["metadata", "--format-version", "1", "--frozen"],
    { cwd: projectRoot, encoding: "utf8", maxBuffer: 16 * 1024 * 1024 },
  );
  const packages = new Map<string, HostPackageLocation | undefined>();
  if (result.status !== 0) return packages;
  let entries: Array<{ name: string; version: string; manifest_path: string }>;
  try {
    entries = JSON.parse(result.stdout).packages;
    if (!Array.isArray(entries)) return packages;
  } catch {
    return packages;
  }
  for (const entry of entries) {
    if (
      typeof entry?.name !== "string" ||
      typeof entry.manifest_path !== "string" ||
      !isAbsolute(entry.manifest_path)
    ) {
      continue;
    }
    const version =
      typeof entry.version === "string" ? entry.version : undefined;
    packages.set(
      entry.name,
      packages.has(entry.name)
        ? undefined
        : {
            installRoot: dirname(entry.manifest_path),
            version,
          },
    );
  }
  return packages;
}

function probeHex(
  projectRoot: string,
  packageName: string,
): HostPackageLocation {
  const candidate = join(projectRoot, "deps", packageName);
  if (!isDirectory(candidate)) {
    throw missingHostPackage("hex", packageName);
  }
  return { installRoot: candidate };
}

function probePypi(
  projectRoot: string,
  packageName: string,
): HostPackageLocation {
  const result = spawnSync("pip", ["show", packageName], {
    cwd: projectRoot,
    encoding: "utf8",
  });
  if (result.status !== 0) {
    throw missingHostPackage("pypi", packageName);
  }
  const location = metadataField(result.stdout, "Location:");
  if (!location || !isAbsolute(location)) {
    throw missingHostPackage("pypi", packageName);
  }
  const moduleName = packageName
    .toLowerCase()
    .split(/[-_.]+/)
    .filter(Boolean)
    .join("_");
  const installRoot = join(location, moduleName);
  if (!isDirectory(installRoot)) {
    throw missingHostPackage("pypi", packageName);
  }
  return { installRoot, version: metadataField(result.stdout, "Version:") };
}
