import { existsSync } from "node:fs";
import { join } from "node:path";
import { PrayError } from "../errors.js";
import {
  discoverDistributionRoot,
  type GitSourceSet,
  localGitSourceRoot,
  resolveDistributionRoot,
} from "../git/sources.js";
import {
  DEFAULT_HOST_PRAYERS_SUBDIR,
  isHostRelativePath,
  isHostSourceKind,
} from "../host-source-kinds.js";
import { isLocalSourceUrl } from "../http/client.js";
import { pathSourcePackageDirectory } from "../local-prayer.js";
import type { Lockfile } from "../lockfile/types.js";
import type { ManifestPackage, ManifestSource } from "../manifest/types.js";
import {
  resolveLocalRegistryPackageRoot,
  resolveRegistryPackageRoot,
} from "../registry/index.js";
import { localRegistryRoot } from "../registry/local-root.js";
import { registryTrustRule } from "../registry/signature.js";
import { declaredSourceDirectory } from "../source-path.js";
import { lockfilePreferredVersion, type ResolveOptions } from "./context.js";
import { annotateMissingGitCatalog } from "./git-refresh.js";
import type { HostSourceSet } from "./host-sources.js";
import { impliedSourceName } from "./implied-source.js";
import { resolveTarballPackageRoot } from "./tarball.js";

export { impliedSourceName } from "./implied-source.js";

export interface PackageRootResolution {
  root: string;
  artifact?: string;
  signerFingerprint?: string;
  registryLatestVersion?: string;
}

export async function resolvePackageRoot(
  projectRoot: string,
  sources: Map<string, ManifestSource>,
  gitSources: GitSourceSet,
  hostSources: HostSourceSet,
  declaration: ManifestPackage,
  lockfile: Lockfile | undefined,
  options: ResolveOptions,
): Promise<PackageRootResolution> {
  if (declaration.path) {
    return {
      root: declaredSourceDirectory(
        projectRoot,
        declaration.path,
        "package directory",
      ),
    };
  }

  if (declaration.tarball) {
    return {
      root: await resolveTarballPackageRoot(
        projectRoot,
        declaration.tarball,
        options,
      ),
    };
  }

  const sourceName = impliedSourceName(declaration, sources);

  if (sourceName) {
    const source = sources.get(sourceName);
    if (!source) {
      throw PrayError.resolution(`unknown source: ${sourceName}`);
    }

    const registryOptions = {
      preferredVersion: lockfilePreferredVersion(
        lockfile,
        declaration.name,
        options,
      ),
      offline: options.offline,
      strict: options.strict,
    };

    if (source.kind === "path") {
      const directory = pathSourcePackageDirectory(
        sourceName,
        declaration.name,
      );
      return {
        root: declaredSourceDirectory(
          projectRoot,
          join(source.url, directory),
          "package directory",
        ),
      };
    }

    if (isHostSourceKind(source.kind)) {
      const prayersRoot = hostSources.prayersRoot(source);
      const directory = pathSourcePackageDirectory(
        sourceName,
        declaration.name,
      );
      if (directory === "." || !isHostRelativePath(directory)) {
        throw PrayError.resolution("invalid host prayer package name");
      }
      const subdir = source.subdir ?? DEFAULT_HOST_PRAYERS_SUBDIR;
      return {
        artifact: `host:${source.kind}:${source.url}/${subdir}/${directory}`,
        root: declaredSourceDirectory(
          prayersRoot,
          directory,
          "package directory",
        ),
      };
    }

    if (source.kind === "registry" || source.kind === "static index") {
      const resolved = isLocalSourceUrl(source.url)
        ? await resolveLocalRegistryPackageRoot(
            projectRoot,
            source.url,
            localRegistryRoot(projectRoot, source.url),
            declaration,
            registryOptions,
          )
        : await resolveRegistryPackageRoot(
            projectRoot,
            source.url,
            declaration,
            registryOptions,
          );
      return {
        root: resolved.root,
        signerFingerprint: resolved.signerFingerprint,
        registryLatestVersion: resolved.registryLatestVersion,
      };
    }

    if (source.kind === "pray_ssh") {
      throw PrayError.unsupported(
        "pray_ssh sources require SSH RPC support; use registry or git sources for now",
      );
    }

    if (source.kind === "git") {
      const checkout = gitSources.get(source.name);
      if (!checkout) {
        throw PrayError.resolution(
          `git source ${source.name} was not prepared`,
        );
      }
      const cloneUrl = source.url.replace(/^git\+/, "");
      const distributionRoot = resolveDistributionRoot(
        checkout.cacheDirectory,
        checkout.subdir,
      );
      const sourceKey = checkout.revision
        ? `${cloneUrl}@${checkout.revision}`
        : cloneUrl;
      try {
        const resolved = await resolveLocalRegistryPackageRoot(
          projectRoot,
          sourceKey,
          distributionRoot,
          declaration,
          registryOptions,
        );
        return {
          root: resolved.root,
          signerFingerprint: resolved.signerFingerprint,
          registryLatestVersion: resolved.registryLatestVersion,
        };
      } catch (error) {
        throw annotateMissingGitCatalog(
          error,
          declaration.name,
          source.name,
          checkout.revision,
        ) as Error;
      }
    }

    throw PrayError.unsupported(
      `source kind ${source.kind} not implemented yet`,
    );
  }

  if (declaration.git || declaration.oci) {
    throw PrayError.unsupported(
      "remote package sources are not implemented yet",
    );
  }

  const slug = declaration.name.replaceAll("/", "-");
  return {
    root: declaredSourceDirectory(projectRoot, slug, "package directory"),
  };
}

export function vendoredPackageRoot(
  projectRoot: string,
  packageName: string,
  version: string,
): string | undefined {
  const path = join(
    projectRoot,
    ".pray",
    "vendor",
    packageName.replaceAll("/", "-"),
    version,
  );
  return existsSync(path) ? path : undefined;
}

export { discoverDistributionRoot, localGitSourceRoot };

export function permitsUnverifiedVendor(
  declaration: ManifestPackage,
  sources: Map<string, ManifestSource>,
): boolean {
  if (declaration.path || declaration.tarball) return true;
  const sourceName = impliedSourceName(declaration, sources);
  const source = sourceName && sources.get(sourceName);
  if (
    !source ||
    !["registry", "static index", "git", "pray_ssh"].includes(source.kind)
  )
    return true;
  const rule = registryTrustRule(source.url.replace(/^git\+/, ""));
  return !rule.require_signed_packages && !rule.allowed_publishers?.length;
}
