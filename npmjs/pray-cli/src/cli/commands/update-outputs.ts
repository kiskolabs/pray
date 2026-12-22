import { resolve } from "node:path";
import type { Lockfile } from "pray-core/lockfile/types.js";
import { printlnStdout } from "pray-core/output.js";
import {
  droppedProvisionedFiles,
  provisionedDestinationStatuses,
} from "pray-core/render/dest.js";
import {
  destinationKind,
  readRegularBytes,
} from "pray-core/render/destination-io.js";
import type { RenderedTarget } from "pray-core/render/types.js";
import type { ResolvedProject } from "pray-core/resolve/types.js";
import { formatForkPaths } from "pray-core/resolve/upstream-merge.js";

export function updateDestinations(
  project: ResolvedProject,
  targets: RenderedTarget[],
  previous?: Lockfile,
) {
  const changes = new Map<string, string>();
  for (const target of targets) {
    const path = resolve(project.projectRoot, target.path);
    if (destinationKind(path) === "missing") changes.set(target.path, "write");
    else if (
      !readRegularBytes(path, target.path).equals(Buffer.from(target.content))
    )
      changes.set(target.path, "update");
  }
  const planned = new Set<string>();
  for (const [file, status] of provisionedDestinationStatuses(
    project,
    previous,
  )) {
    const path = file.path.replaceAll("\\", "/");
    planned.add(path);
    if (status !== "unchanged") changes.set(path, status);
  }
  if (previous) {
    for (const { path } of droppedProvisionedFiles(project, previous, planned))
      changes.set(path, "remove");
  }
  return changes;
}

export function printUpdateDestinations(changes: ReadonlyMap<string, string>) {
  const paths = [...changes.keys()].sort();
  for (const path of paths) printlnStdout(`${path}: ${changes.get(path)}`);
  printlnStdout(`rendered files affected: ${paths.join(", ") || "none"}`);
}

export function printLineMerges(name: string, paths: readonly string[]): void {
  if (paths.length > 0)
    printlnStdout(`${name} line-merged: ${formatForkPaths(paths, "paths")}`);
}
