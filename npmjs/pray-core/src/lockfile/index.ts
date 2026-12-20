import { existsSync, readFileSync } from "node:fs";
import { PrayError } from "../errors.js";
import type { ManifestSource, ManifestTarget } from "../manifest/types.js";
import { recordedPackageVersion } from "../package-spec/index.js";
import { provisionedLockRecords } from "../render/dest.js";
import { layoutRenderedTargets } from "../render/project.js";
import type { RenderedTarget } from "../render/types.js";
import type { ResolvedPackage, ResolvedProject } from "../resolve/types.js";
import { writeProjectFile } from "../transaction/index.js";
import { normalizeLockfileArtifact, relativeLockfilePath } from "./paths.js";
import { sameLockedPackage } from "./serialize.js";
import { parseLockfile, serializeLockfile } from "./text.js";
import {
  canonicalLockfile,
  GENERATED_BY,
  type Lockfile,
  type LockSource,
} from "./types.js";

export {
  lockfileHash,
  lockfilesEquivalent,
  parseLockfile,
  serializeLockfile,
} from "./text.js";

/** Read and parse a lockfile from disk. */
export function readLockfile(path: string): Lockfile {
  try {
    const text = readFileSync(path, "utf8");
    return parseLockfile(text);
  } catch (error) {
    if (error instanceof PrayError) {
      throw error;
    }
    const message = error instanceof Error ? error.message : String(error);
    throw PrayError.parse("lockfile", message);
  }
}

/** Write a lockfile to disk, always overwriting. */
export function writeLockfile(path: string, lockfile: Lockfile): void {
  writeProjectFile(path, serializeLockfile(lockfile));
}

/** Write a lockfile only when the on-disk contents would change. */
export function writeLockfileIfChanged(path: string, lockfile: Lockfile): void {
  const serialized = serializeLockfile(lockfile);
  if (existsSync(path)) {
    const existing = readFileSync(path, "utf8");
    if (existing === serialized) {
      return;
    }
  }
  writeProjectFile(path, serialized);
}

/** Build a lockfile from a resolved project and rendered destinations. */
export function buildLockfile(input: {
  manifestHash: string;
  environment?: string;
  projectRoot: string;
  manifestSources: ManifestSource[];
  manifestTargets: ManifestTarget[];
  rendered: RenderedTarget[];
  packages: ResolvedPackage[];
  sourceRevisions?: Map<string, string>;
  sourceHostKeys?: Map<string, string>;
  project?: ResolvedProject;
  previousLockfile?: Lockfile;
}): Lockfile {
  const sourceRevisions = input.sourceRevisions ?? new Map();
  const sourceHostKeys = input.sourceHostKeys ?? new Map();
  const rendered = input.project
    ? layoutRenderedTargets(
        input.project,
        input.rendered,
        input.previousLockfile,
      )
    : input.rendered;
  const result = canonicalLockfile({
    prayfile_lock: "1",
    spec: "0.1",
    generated_by: GENERATED_BY,
    manifest_hash: input.manifestHash,
    ...(input.environment ? { environment: input.environment } : {}),
    source: input.manifestSources.map(
      (source): LockSource => ({
        name: source.name,
        kind: source.kind,
        url: source.url,
        ...(sourceRevisions.has(source.name)
          ? { revision: sourceRevisions.get(source.name) }
          : {}),
        ...(sourceHostKeys.has(source.name)
          ? { host_key_fingerprint: sourceHostKeys.get(source.name) }
          : {}),
      }),
    ),
    package: input.packages.map((packageEntry) => ({
      name: packageEntry.declaration.name,
      version: recordedPackageVersion(packageEntry.spec),
      ...(packageEntry.declaration.source
        ? { source: packageEntry.declaration.source }
        : {}),
      path: relativeLockfilePath(input.projectRoot, packageEntry.root),
      tree_hash: packageEntry.treeHash,
      artifact_hash: packageEntry.artifactHash,
      artifact: normalizeLockfileArtifact(
        input.projectRoot,
        packageEntry.artifact,
        packageEntry.root,
      ),
      exports: packageEntry.selectedExports,
      dependencies: packageEntry.spec.dependencies.map(
        (dependency) => dependency.name,
      ),
      ...(packageEntry.signerFingerprint
        ? { signer_fingerprint: packageEntry.signerFingerprint }
        : {}),
      ...(packageEntry.upstream ? { upstream: packageEntry.upstream } : {}),
      ...(packageEntry.gitUpstream
        ? { git_upstream: packageEntry.gitUpstream }
        : {}),
    })),
    target: input.manifestTargets.map((target) => ({
      name: target.name,
      outputs: target.outputs,
    })),
    managed_span: rendered.flatMap((target) => target.managedSpans),
    provisioned: input.project ? provisionedLockRecords(input.project) : [],
  });
  // A Git catalog revision changes the cache suffix even for identical releases.
  const prior = new Map(
    input.previousLockfile?.package.map((p) => [p.name, p]),
  );
  const sources = new Map(
    input.previousLockfile?.source.map((source) => [source.name, source]),
  );
  const catalogs = new Set(
    result.source
      .filter((source) => {
        const before = sources.get(source.name);
        return (
          source.kind === "git" &&
          source.revision &&
          before?.kind === source.kind &&
          before.url === source.url
        );
      })
      .map((source) => source.name),
  );
  result.package = result.package.map((entry) => {
    const old = prior.get(entry.name);
    const source =
      entry.source ??
      (result.source.length === 1
        ? result.source[0]?.name
        : entry.name.split("/")[0]);
    if (
      !source ||
      !catalogs.has(source) ||
      !old ||
      old.path === entry.path ||
      !old.path.startsWith("./.pray/cache/registry/") ||
      !/\/[a-f0-9]{16}$/.test(old.path) ||
      old.path.slice(0, -16) !== entry.path.slice(0, -16) ||
      old.artifact !== `path:${old.path}` ||
      entry.artifact !== `path:${entry.path}`
    )
      return entry;
    const candidate = { ...entry, path: old.path, artifact: old.artifact };
    return sameLockedPackage(candidate, old) ? old : entry;
  });
  return result;
}

export { canonicalLockfile, type Lockfile } from "./types.js";
