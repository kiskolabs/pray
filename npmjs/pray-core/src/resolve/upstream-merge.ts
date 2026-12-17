import { extname } from "node:path";
import { PrayError } from "../errors.js";
import { escapeDisplayControls, mergeText } from "./upstream-text-merge.js";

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

const MAX_REPORT_ENTRIES = 20;
const MAX_REPORT_BYTES = 8 * 1024;

interface ContentConflict {
  path: string;
  detail?: string;
}

export function describeContentConflict(conflict: ContentConflict): string {
  const path = escapeDisplayControls(conflict.path);
  return conflict.detail ? `${path} (${conflict.detail})` : path;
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
  lineMerged?: string[],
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
        old && upstream && local
          ? mergeText(
              old,
              upstream,
              local,
              conflicts.length < MAX_REPORT_ENTRIES,
            )
          : undefined;
      if (Buffer.isBuffer(result)) {
        if (
          lineMerged &&
          !sameBytes(result, upstream) &&
          !sameBytes(result, local)
        ) {
          lineMerged.push(path);
        }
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
    `upstream merge conflict in ${formatForkEntries(merged, "conflicts", describeContentConflict)}`,
  );
}

export function formatForkPaths(
  paths: readonly string[],
  kind: string,
): string {
  return formatForkEntries(paths, kind, escapeDisplayControls);
}

export function formatForkEntries<Entry>(
  entries: readonly Entry[],
  kind: string,
  describe: (entry: Entry) => string,
): string {
  const shown: string[] = [];
  let bytes = 0;
  for (const entry of entries.slice(0, MAX_REPORT_ENTRIES)) {
    const text = describe(entry);
    bytes += Buffer.byteLength(text) + (shown.length === 0 ? 0 : 2);
    if (bytes > MAX_REPORT_BYTES) break;
    shown.push(text);
  }
  const omitted = entries.length - shown.length;
  if (omitted > 0) shown.push(`${omitted} additional ${kind} omitted`);
  return shown.join(", ");
}

export function upstreamMergeConflictMessage(
  fork: string,
  upstreamName: string,
  oldVersion: string,
  newVersion: string,
  paths: readonly string[],
): string {
  return `upstream merge conflict in ${fork} while refreshing ${upstreamName} ${oldVersion} to ${newVersion}: ${formatForkEntries(paths, "conflicts", (path) => path)}. Reset those content files to the locked upstream tree, run \`pray update --latest\`, re-apply intentional overlays, then bump the fork version (upstream_merge_conflict).`;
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
