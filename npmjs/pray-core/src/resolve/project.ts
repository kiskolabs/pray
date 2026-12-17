import { existsSync, readFileSync } from "node:fs";
import { basename, resolve } from "node:path";
import { validateEnvironment } from "../environment.js";
import { PrayError } from "../errors.js";
import { prepareGitSources } from "../git/sources.js";
import { readLockfile } from "../lockfile/index.js";
import { defaultLockfilePath } from "../lockfile/paths.js";
import type { Lockfile } from "../lockfile/types.js";
import { emitResolvedDeprecationWarnings } from "../manifest/deprecation.js";
import {
  manifestHash,
  parseManifest,
  readManifestText,
} from "../manifest/index.js";
import { localIsComposeEmbed } from "../manifest/local-pray.js";
import type {
  Manifest,
  ManifestPackage,
  ManifestSource,
} from "../manifest/types.js";
import {
  findPrayspecFile,
  parsePackageSpec,
  satisfyPackageConstraint,
  treeHashForRoot,
} from "../package-spec/index.js";
import { treeHashFromFileBytes } from "../package-spec/tree-hash.js";
import { activeInvocationContext } from "../project-context/runtime.js";
import { registryTrustRule } from "../registry/signature.js";
import { readSourceFile } from "../source-path.js";
import { defaultResolveOptions, type ResolveOptions } from "./context.js";
import { rejectDependencyCycles, validateOptionalReferrals } from "./deps.js";
import {
  buildSkillFileIndex,
  loadExportBodies,
  selectExports,
} from "./exports.js";
import { declaredGitFork, resolveGitFork } from "./git-fork.js";
import {
  annotateFailedGitRefresh,
  resolutionMayBenefitFromGitSourceRefresh,
} from "./git-refresh.js";
import { HostSourceSet } from "./host-sources.js";
import { resolveLocalFile } from "./local.js";
import {
  impliedSourceName,
  resolvePackageRoot,
  vendoredPackageRoot,
} from "./package-root.js";
import { resolveRequiredPackages } from "./required-dependencies.js";
import { sourceMap } from "./source-map.js";
import type {
  ResolvedLocalFile,
  ResolvedPackage,
  ResolvedProject,
} from "./types.js";
import { lockPathUpstream } from "./upstream.js";

/** Resolve packages, locals, and source pins for a Prayfile path. */
export async function resolveProject(
  manifestPath: string,
  options: ResolveOptions = defaultResolveOptions(),
  manifest: Manifest = parseManifest(readManifestText(manifestPath)),
): Promise<ResolvedProject> {
  const projectRoot = canonicalProjectRoot(manifestPath);
  const lockfilePath = defaultLockfilePath(projectRoot);
  const lockfile = existsSync(lockfilePath)
    ? readLockfile(lockfilePath)
    : undefined;
  const environment =
    options.environment ?? activeInvocationContext()?.environment;
  validateEnvironment(manifest, environment);
  const manifestHashValue = manifestHash(manifest);
  const sources = sourceMap(manifest.sources);
  const gitSources = prepareGitSources(
    projectRoot,
    manifest.sources,
    lockfile,
    options.refreshSourceRevisions,
    options.offline,
  );
  const hostSources = new HostSourceSet(projectRoot, options);

  const packages = await resolveRequiredPackages(
    manifest.packages,
    sources,
    (declaration) =>
      resolvePackage(
        projectRoot,
        sources,
        gitSources,
        hostSources,
        declaration,
        lockfile,
        options,
      ),
  );
  emitResolvedDeprecationWarnings(manifest.deprecatedKeywords, packages);

  const localFiles: ResolvedLocalFile[] = [];
  const localErrors: string[] = [];
  for (const local of manifest.local) {
    if (!localIsComposeEmbed(manifest, local)) {
      continue;
    }
    try {
      localFiles.push(resolveLocalFile(projectRoot, local));
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      localErrors.push(`local ${local.path}: ${message}`);
    }
  }
  if (localErrors.length > 0) {
    throw PrayError.resolution(localErrors.join("\n"));
  }
  rejectDependencyCycles(packages);
  validateOptionalReferrals(packages);
  const sourceRevisions = new Map<string, string>();
  for (const [name, checkout] of gitSources.entries()) {
    if (checkout.revision) {
      sourceRevisions.set(name, checkout.revision);
    }
  }
  for (const [name, version] of hostSources.versions()) {
    sourceRevisions.set(name, version);
  }
  return {
    manifestPath: resolve(manifestPath),
    projectRoot,
    manifest,
    manifestHash: manifestHashValue,
    packages,
    localFiles,
    sourceRevisions,
    sourceHostKeys: new Map(),
    ...(environment ? { environment } : {}),
  };
}

export async function resolveProjectWithGitRefreshFallback(
  manifestPath: string,
  options: ResolveOptions = defaultResolveOptions(),
  allowGitRefreshFallback = false,
): Promise<ResolvedProject> {
  try {
    return await resolveProject(manifestPath, options);
  } catch (error) {
    if (
      allowGitRefreshFallback &&
      !options.offline &&
      !options.refreshSourceRevisions &&
      resolutionMayBenefitFromGitSourceRefresh(error)
    ) {
      try {
        return await resolveProject(manifestPath, {
          ...options,
          refreshSourceRevisions: true,
        });
      } catch (retryError) {
        throw annotateFailedGitRefresh(
          defaultLockfilePath(canonicalProjectRoot(manifestPath)),
          retryError,
        ) as Error;
      }
    }
    throw error;
  }
}

function canonicalProjectRoot(manifestPath: string): string {
  const root = resolve(manifestPath, "..");
  return root.length === 0 ? process.cwd() : root;
}

export async function resolvePackage(
  projectRoot: string,
  sources: Map<string, ManifestSource>,
  gitSources: ReturnType<typeof prepareGitSources>,
  hostSources: HostSourceSet,
  declaration: ManifestPackage,
  lockfile: Lockfile | undefined,
  options: ResolveOptions,
): Promise<ResolvedPackage> {
  const previous = lockfile?.package.find(
    (entry) => entry.name === declaration.name,
  );
  const vendoredVersion = previous?.version;
  const vendoredRoot = vendoredVersion
    ? vendoredPackageRoot(projectRoot, declaration.name, vendoredVersion)
    : undefined;

  const declarationIsGitFork =
    previous?.git_upstream ||
    (vendoredRoot &&
      declaration.path &&
      !options.strict &&
      declaredGitFork(projectRoot, declaration.path));
  const resolution =
    vendoredRoot &&
    !declarationIsGitFork &&
    !options.strict &&
    permitsUnverifiedVendor(declaration, sources)
      ? { root: vendoredRoot }
      : await resolvePackageRoot(
          projectRoot,
          sources,
          gitSources,
          hostSources,
          declaration,
          lockfile,
          options,
        );

  const root = resolution.root;
  const specPath = findPrayspecFile(root);
  const specBytes = declaration.path
    ? readSourceFile(root, basename(specPath), "package specification")
    : readFileSync(specPath);
  const spec = parsePackageSpec(specBytes.toString("utf8"));
  if (spec.name !== declaration.name) {
    throw PrayError.resolution(
      `package path ${root} declares ${spec.name}, expected ${declaration.name}`,
    );
  }
  satisfyPackageConstraint(spec, declaration.constraint);
  const fork = resolveGitFork(
    declaration,
    spec,
    specPath,
    specBytes,
    root,
    previous,
    options,
  );
  const selectedExports = selectExports(declaration, spec);
  const treeHash = fork?.files
    ? treeHashFromFileBytes(fork.files)
    : treeHashForRoot(root, spec);
  const exportBodies = loadExportBodies(
    root,
    spec,
    selectedExports,
    fork?.files,
  );
  const skillFiles = buildSkillFileIndex(spec);
  const resolved: ResolvedPackage = {
    declaration,
    root,
    spec,
    treeHash,
    artifactHash: treeHash,
    artifact: resolution.artifact ?? `path:${resolve(root)}`,
    selectedExports,
    sourceChecksum: treeHash,
    exportBodies,
    skillFiles,
    signerFingerprint: resolution.signerFingerprint,
    registryLatestVersion: resolution.registryLatestVersion,
    gitUpstream: fork?.lock,
    gitForkChanges: fork?.changes,
  };
  resolved.upstream = await lockPathUpstream(
    declaration,
    spec,
    sources,
    lockfile,
    options,
    (named) =>
      resolvePackage(
        projectRoot,
        sources,
        gitSources,
        hostSources,
        named,
        lockfile,
        options,
      ),
  );
  return resolved;
}

function permitsUnverifiedVendor(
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

export { defaultResolveOptions, type ResolveOptions } from "./context.js";
export type { ResolvedProject } from "./types.js";
