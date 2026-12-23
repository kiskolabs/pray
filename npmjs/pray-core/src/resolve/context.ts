import type { HostPackageLocation } from "../host-source-kinds.js";
import type { Lockfile } from "../lockfile/types.js";

export interface ResolveOptions {
  offline: boolean;
  strict?: boolean;
  refreshSourceRevisions: boolean;
  refreshGitUpstreams?: boolean;
  adoptGitForks?: boolean;
  upstreamConstraints?: Map<string, string>;
  ignoreLockedVersions: boolean;
  unlockedPackages: Set<string>;
  environment?: string;
  /** Host package install roots keyed by `${kind}\0${packageName}`. */
  hostPackages?: Map<string, HostPackageLocation>;
}

/** Default {@link ResolveOptions} for online, lockfile-respecting resolve. */
export const defaultResolveOptions = (): ResolveOptions => ({
  offline: false,
  refreshSourceRevisions: false,
  ignoreLockedVersions: false,
  unlockedPackages: new Set(),
  hostPackages: new Map(),
});

export function lockfilePreferredVersion(
  lockfile: Lockfile | undefined,
  packageName: string,
  options: ResolveOptions,
): string | undefined {
  if (!lockfile || options.ignoreLockedVersions) {
    return undefined;
  }
  if (options.unlockedPackages.has(packageName)) {
    return undefined;
  }
  return lockfile.package.find((entry) => entry.name === packageName)?.version;
}
