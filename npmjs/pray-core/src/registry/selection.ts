import semver from "semver";
import { versionSatisfies } from "../constraint.js";
import { PrayError } from "../errors.js";
import type {
  RegistryPackageMetadata,
  RegistryPackageVersion,
} from "./types.js";

export class NoRegistryVersion extends PrayError {}

export function selectPackageVersion(
  metadata: RegistryPackageMetadata,
  constraint: string,
  preferredVersion?: string,
): RegistryPackageVersion {
  if (preferredVersion) {
    const preferred = metadata.versions.find(
      (entry) => entry.version === preferredVersion,
    );
    if (preferred && versionSatisfies(preferred.version, constraint)) {
      return preferred;
    }
  }

  let selected: RegistryPackageVersion | undefined;
  for (const version of metadata.versions) {
    if (version.yanked) {
      continue;
    }
    if (!versionSatisfies(version.version, constraint)) {
      continue;
    }
    if (!selected || semver.gt(version.version, selected.version)) {
      selected = version;
    }
  }

  if (!selected) {
    throw new NoRegistryVersion(
      "resolution",
      `no registry version for ${metadata.name} satisfies ${constraint}`,
    );
  }

  return selected;
}

export function registryLatestVersionLabel(
  metadata: RegistryPackageMetadata,
): string | undefined {
  let highest: RegistryPackageVersion | undefined;
  for (const version of metadata.versions) {
    if (version.yanked || semver.prerelease(version.version)) {
      continue;
    }
    if (!highest || semver.gt(version.version, highest.version)) {
      highest = version;
    }
  }
  return highest?.version;
}

export function applyYankPolicy(
  packageName: string,
  selected: RegistryPackageVersion,
  strict = false,
): void {
  if (!selected.yanked) return;
  const message = `package ${packageName} ${selected.version} is yanked`;
  if (strict) throw PrayError.resolution(message);
  process.stderr.write(
    `[pray] warning: ${message}. Keeping the locked version. Run pray update to select another version.\n`,
  );
}
