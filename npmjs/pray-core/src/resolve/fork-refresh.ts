import { isDeepStrictEqual } from "node:util";
import { PrayError } from "../errors.js";
import { renderPackageSpec } from "../package-spec/render.js";
import { treeHashFromFileBytes } from "../package-spec/tree-hash.js";
import type { PackageSpec } from "../package-spec/types.js";
import { validateRelativePaths } from "../package-spec/validate-paths.js";
import { readSourceFile } from "../source-path.js";
import { type GitForkChanges, localFiles } from "./git-fork.js";
import type { ResolvedPackage } from "./types.js";
import {
  contentPaths,
  describeContentConflict,
  isCleanReplica,
  mergeFileTrees,
  nextUpstreamConstraint,
  upstreamMergeConflictMessage,
} from "./upstream-merge.js";

export function sameInputs(local: PackageSpec, base: PackageSpec) {
  if (
    !isDeepStrictEqual(local.inputs, base.inputs) ||
    !isDeepStrictEqual(local.types, base.types)
  )
    return false;
  if (!local.inputs && !local.types) return true;
  return (
    local.exports.size === base.exports.size &&
    [...local.exports].every(([key, entry]) =>
      isDeepStrictEqual(entry.inputs, base.exports.get(key)?.inputs),
    )
  );
}

export function forkSpecAfterRefresh(
  local: PackageSpec,
  newUpstream: PackageSpec,
  cleanReplica: boolean,
  mergedContentPaths: readonly string[],
): PackageSpec {
  return {
    ...local,
    files: [...mergedContentPaths],
    types: cleanReplica ? newUpstream.types : local.types,
    inputs: cleanReplica ? newUpstream.inputs : local.inputs,
    exports: cleanReplica ? new Map(newUpstream.exports) : local.exports,
    templates: cleanReplica ? new Map(newUpstream.templates) : local.templates,
    upstream: local.upstream
      ? {
          name: newUpstream.name,
          constraint: nextUpstreamConstraint(
            local.upstream.constraint,
            newUpstream.version,
          ),
        }
      : local.upstream,
  };
}

function verifiedContent(entry: ResolvedPackage) {
  const files = new Map(
    entry.spec.files.map((path) => [
      path,
      readSourceFile(entry.root, path, "package file"),
    ]),
  );
  if (treeHashFromFileBytes(files) !== entry.treeHash)
    throw PrayError.integrity("upstream tree hash mismatch");
  for (const path of files.keys())
    if (path.endsWith(".prayspec")) files.delete(path);
  return files;
}

export function planRefresh(
  local: { root: string; specPath: string; specBefore: Buffer },
  spec: PackageSpec,
  previous: ResolvedPackage | undefined,
  selected: ResolvedPackage,
  override: boolean,
): GitForkChanges {
  const paths = contentPaths(spec.files);
  const adopt = !previous && paths.length > 0;
  const upstream = adopt
    ? new Map<string, Buffer>()
    : verifiedContent(selected);
  const base =
    previous === selected
      ? upstream
      : previous
        ? verifiedContent(previous)
        : new Map<string, Buffer>();
  const before = localFiles(
    local.root,
    new Set([...paths, ...base.keys(), ...upstream.keys()]),
  );
  const lineMerged: string[] = [];
  const after = mergeFileTrees(base, upstream, before, lineMerged);
  if (Array.isArray(after))
    throw PrayError.resolution(
      upstreamMergeConflictMessage(
        spec.name,
        selected.spec.name,
        previous?.spec.version ?? "none",
        selected.spec.version,
        after.map(describeContentConflict),
      ),
    );
  const rewrite = !adopt && (previous !== selected || !paths.length);
  if (rewrite) {
    Object.assign(
      spec,
      forkSpecAfterRefresh(
        spec,
        selected.spec,
        isCleanReplica(base, before) &&
          (!previous || sameInputs(spec, previous.spec)),
        [...after.keys()].sort((a, b) =>
          Buffer.compare(Buffer.from(a), Buffer.from(b)),
        ),
      ),
    );
    validateRelativePaths(spec);
  }
  const specAfter =
    rewrite || override
      ? Buffer.from(renderPackageSpec(spec))
      : local.specBefore;
  return {
    specPath: local.specPath,
    specBefore: local.specBefore,
    specAfter,
    base,
    upstream,
    before,
    after,
    lineMerged,
  };
}
