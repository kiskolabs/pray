import { extname } from "node:path";
import { PrayError } from "../errors.js";
import { mergeText } from "./upstream-text-merge.js";

export function isIdentityPath(path: string): boolean {
  return extname(path) === ".prayspec";
}

export function contentPaths(files: readonly string[]): string[] {
  return files.filter((path) => !isIdentityPath(path));
}

export function isCleanReplica(
  oldContent: Map<string, Buffer>,
  localContent: Map<string, Buffer>,
): boolean {
  if (oldContent.size !== localContent.size) {
    return false;
  }
  for (const [path, bytes] of oldContent.entries()) {
    const local = localContent.get(path);
    if (local === undefined || !local.equals(bytes)) {
      return false;
    }
  }
  return true;
}

interface ContentConflict {
  path: string;
  detail?: string;
}

export function describeContentConflict(conflict: ContentConflict): string {
  return conflict.detail
    ? `${conflict.path} (${conflict.detail})`
    : conflict.path;
}

export function tryMergeContentFiles(
  oldContent: Map<string, Buffer>,
  newContent: Map<string, Buffer>,
  localContent: Map<string, Buffer>,
): Map<string, Buffer> | string[] {
  const result = mergeFileTrees(oldContent, newContent, localContent);
  return Array.isArray(result) ? result.map(({ path }) => path) : result;
}

export function mergeFileTrees(
  oldContent: Map<string, Buffer>,
  newContent: Map<string, Buffer>,
  localContent: Map<string, Buffer>,
): Map<string, Buffer> | ContentConflict[] {
  if (isCleanReplica(oldContent, localContent)) {
    return new Map(newContent);
  }
  const paths = new Set([
    ...oldContent.keys(),
    ...newContent.keys(),
    ...localContent.keys(),
  ]);
  const merged = new Map<string, Buffer>();
  const conflicts: ContentConflict[] = [];
  for (const path of [...paths].sort()) {
    const old = oldContent.get(path);
    const upstream = newContent.get(path);
    const local = localContent.get(path);
    if (sameBytes(local, upstream) || sameBytes(local, old)) {
      if (upstream) merged.set(path, upstream);
    } else if (sameBytes(old, upstream)) {
      if (local) merged.set(path, local);
    } else {
      const result =
        old && upstream && local ? mergeText(old, upstream, local) : undefined;
      if (Buffer.isBuffer(result)) {
        merged.set(path, result);
      } else {
        conflicts.push(result ? { path, detail: result } : { path });
      }
    }
  }
  return conflicts.length === 0 ? merged : conflicts;
}

function sameBytes(
  first: Buffer | undefined,
  second: Buffer | undefined,
): boolean {
  return (
    first === second ||
    (first !== undefined && second !== undefined && first.equals(second))
  );
}

export function mergeContentFiles(
  oldContent: Map<string, Buffer>,
  newContent: Map<string, Buffer>,
  localContent: Map<string, Buffer>,
): Map<string, Buffer> {
  const merged = mergeFileTrees(oldContent, newContent, localContent);
  if (merged instanceof Map) {
    return merged;
  }
  throw PrayError.resolution(
    `upstream merge conflict in ${merged.map(describeContentConflict).join(", ")}`,
  );
}

export function upstreamMergeConflictMessage(
  fork: string,
  upstreamName: string,
  oldVersion: string,
  newVersion: string,
  paths: readonly string[],
): string {
  return `upstream merge conflict in ${fork} while refreshing ${upstreamName} ${oldVersion} to ${newVersion}: ${paths.join(", ")}. Reset those content files to the locked upstream tree, run \`pray update --latest\`, re-apply intentional overlays, then bump the fork version (upstream_merge_conflict).`;
}

export type OverlayFileChange = "changed" | "local_only" | "missing";

export function overlayFileChanges(
  localContent: Map<string, Buffer>,
  upstreamContent: Map<string, Buffer>,
): Array<[string, OverlayFileChange]> {
  const paths = new Set([...localContent.keys(), ...upstreamContent.keys()]);
  const changes: Array<[string, OverlayFileChange]> = [];
  for (const path of [...paths].sort()) {
    const local = localContent.get(path);
    const upstream = upstreamContent.get(path);
    if (
      local !== undefined &&
      upstream !== undefined &&
      !local.equals(upstream)
    ) {
      changes.push([path, "changed"]);
    } else if (local !== undefined && upstream === undefined) {
      changes.push([path, "local_only"]);
    } else if (local === undefined && upstream !== undefined) {
      changes.push([path, "missing"]);
    }
  }
  return changes;
}

export function overlayDriftLine(
  fork: string,
  upstreamName: string,
  upstreamVersion: string,
  path: string,
  change: OverlayFileChange,
): string {
  if (change === "changed") {
    return `${fork} ${path} differs from ${upstreamName} ${upstreamVersion}`;
  }
  if (change === "local_only") {
    return `${fork} ${path} local`;
  }
  return `${fork} ${path} missing from fork`;
}

export function nextUpstreamConstraint(
  current: string,
  newVersion: string,
): string {
  const trimmed = current.trim();
  if (
    trimmed === "*" ||
    trimmed.startsWith("~>") ||
    trimmed.startsWith("^") ||
    trimmed.startsWith(">=") ||
    trimmed.startsWith(">") ||
    trimmed.startsWith("<=") ||
    trimmed.startsWith("<")
  ) {
    return current;
  }
  return `= ${newVersion}`;
}
