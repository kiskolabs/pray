import { existsSync } from "node:fs";
import { PrayError } from "pray-core/errors.js";
import {
  buildLockfile,
  readLockfile,
  writeLockfile,
  writeLockfileIfChanged,
} from "pray-core/lockfile/index.js";
import type { Lockfile } from "pray-core/lockfile/types.js";
import { printlnStdout } from "pray-core/output.js";
import { provisionedDestinationStatuses } from "pray-core/render/dest.js";
import {
  layoutRenderedTargets,
  renderProject,
  writeRenderedTargets,
} from "pray-core/render/project.js";
import {
  defaultResolveOptions,
  type ResolveOptions,
} from "pray-core/resolve/context.js";
import {
  applyGitForkChanges,
  remoteGitForkLines,
} from "pray-core/resolve/git-fork-project.js";
import type { ResolvedProject } from "pray-core/resolve/types.js";
import { formatForkPaths } from "pray-core/resolve/upstream-merge.js";
import { applyPathUpstreamRefreshes } from "pray-core/resolve/upstream-refresh.js";
import { writeProjectFile } from "pray-core/transaction/index.js";
import { lockfilePath, resolveCurrentProject } from "../invocation.js";
import {
  buildUpdateSummary,
  constraintBlockedPackagesJson,
  mergeSelectedPackageUpdate,
  printConstraintBlockedPackages,
  printUpdateSummary,
} from "./update-report.js";

export async function previewRemoteUpdates(
  selectedPackage: string | undefined,
  json: boolean,
  checkAvailability = false,
): Promise<void> {
  if (json) {
    throw PrayError.unsupported("--json is not supported with --dry-run");
  }
  const previous = existsSync(lockfilePath())
    ? readLockfile(lockfilePath())
    : undefined;
  const project = await resolveCurrentProject({
    ...updateResolveOptions(selectedPackage),
    refreshGitUpstreams: !checkAvailability,
  });
  const rendered = renderProject(project);
  const updated = buildLockfile({
    manifestHash: project.manifestHash,
    projectRoot: project.projectRoot,
    manifestSources: project.manifest.sources,
    manifestTargets: project.manifest.targets,
    rendered,
    packages: project.packages,
    sourceRevisions: project.sourceRevisions,
    sourceHostKeys: project.sourceHostKeys,
    project,
    previousLockfile: previous,
  });
  const gitLines = checkAvailability ? remoteGitForkLines(project) : [];
  for (const line of gitLines) printlnStdout(line);
  if (
    printUpdateSummary(
      previous,
      updated,
      selectedPackage,
      project,
      "Remote update preview",
    )
  ) {
    printConstraintBlockedPackages(project, "Remote update preview", false);
    return;
  }
  if (
    printConstraintBlockedPackages(project, "Outdated packages", true) ||
    gitLines.length > 0
  ) {
    return;
  }
  printlnStdout("Outdated packages");
  printlnStdout("All packages up to date");
}

export function updateResolveOptions(
  packageName: string | undefined,
): ResolveOptions {
  return {
    ...defaultResolveOptions(),
    refreshSourceRevisions: true,
    refreshGitUpstreams: true,
    ignoreLockedVersions: packageName === undefined,
    unlockedPackages: packageName ? new Set([packageName]) : new Set<string>(),
  };
}

export async function updateWithManifestConstraints(
  packageName: string | undefined,
  json: boolean,
  manifestConstraintUpdates: Array<{
    name: string;
    from_constraint: string;
    to_constraint: string;
    registry_latest_version: string;
  }>,
  upstreamConstraintUpdates: Array<{
    name: string;
    from_constraint: string;
    to_constraint: string;
    latest_version: string;
  }> = [],
): Promise<void> {
  const options = updateResolveOptions(packageName);
  let project = await resolveCurrentProject(options);
  const previous = existsSync(lockfilePath())
    ? readLockfile(lockfilePath())
    : undefined;
  const lineMerges = new Map<string, string[]>();
  if (
    await applyPathUpstreamRefreshes(
      project,
      previous,
      packageName,
      options,
      lineMerges,
    )
  ) {
    project = await resolveCurrentProject(options);
  }
  await writeUpdate(
    project,
    packageName,
    json,
    manifestConstraintUpdates,
    undefined,
    false,
    upstreamConstraintUpdates,
  );
  if (!json) printPackageLineMerges(lineMerges);
}

export function printPackageLineMerges(
  reports: ReadonlyMap<string, string[]>,
): void {
  for (const [name, paths] of reports) printLineMerges(name, paths);
}

function printLineMerges(name: string, paths: readonly string[]): void {
  if (paths.length > 0)
    printlnStdout(`${name} line-merged: ${formatForkPaths(paths, "paths")}`);
}

export async function writeUpdate(
  project: ResolvedProject,
  packageName: string | undefined,
  json: boolean,
  manifestConstraintUpdates: Parameters<
    typeof updateWithManifestConstraints
  >[2],
  manifestUpdate?: string,
  dryRun = false,
  upstreamConstraintUpdates: Array<{
    name: string;
    from_constraint: string;
    to_constraint: string;
    latest_version: string;
  }> = [],
): Promise<void> {
  if (
    packageName &&
    !project.manifest.packages.some((entry) => entry.name === packageName)
  ) {
    throw PrayError.manifest(`package ${packageName} not found`);
  }
  const previous = existsSync(lockfilePath())
    ? readLockfile(lockfilePath())
    : undefined;
  const rendered = renderProject(project);
  const laidOut = layoutRenderedTargets(project, rendered, previous);
  const updatedLockfile = buildLockfile({
    manifestHash: project.manifestHash,
    projectRoot: project.projectRoot,
    manifestSources: project.manifest.sources,
    manifestTargets: project.manifest.targets,
    rendered: laidOut,
    packages: project.packages,
    sourceRevisions: project.sourceRevisions,
    sourceHostKeys: project.sourceHostKeys,
    project,
    previousLockfile: previous,
  });
  const merged =
    previous && packageName
      ? mergeSelectedPackageUpdate(previous, updatedLockfile, packageName)
      : updatedLockfile;
  const destinations = provisionedDestinationStatuses(project, previous);
  if (dryRun) {
    for (const target of laidOut)
      process.stdout.write(`would render ${target.path}\n`);
    for (const [file, status] of destinations)
      process.stdout.write(`${file.path}: ${status}\n`);
    return;
  }
  applyGitForkChanges(project);
  writeRenderedTargets(project, rendered, previous);
  if (manifestUpdate !== undefined)
    writeProjectFile(project.manifestPath, manifestUpdate);
  if (packageName) {
    writeLockfile(lockfilePath(), merged);
  } else {
    writeLockfileIfChanged(lockfilePath(), merged);
  }

  if (json) {
    printUpdateJsonReport(
      manifestConstraintUpdates,
      previous,
      merged,
      packageName,
      project,
      upstreamConstraintUpdates,
    );
    return;
  }
  const updateReported = printUpdateSummary(
    previous,
    merged,
    packageName,
    project,
    "Update summary",
  );
  printConstraintBlockedPackages(project, "Update summary", !updateReported);
  for (const entry of project.packages) {
    if (entry.gitForkChanges) {
      printLineMerges(entry.declaration.name, entry.gitForkChanges.lineMerged);
    }
  }
}

export function printUpdateJsonReport(
  manifestConstraintUpdates: Array<{
    name: string;
    from_constraint: string;
    to_constraint: string;
    registry_latest_version: string;
  }>,
  previous: Lockfile | undefined,
  updated: Lockfile | undefined,
  selectedPackage: string | undefined,
  project: ResolvedProject,
  upstreamConstraintUpdates: Array<{
    name: string;
    from_constraint: string;
    to_constraint: string;
    latest_version: string;
  }> = [],
): void {
  const summary = buildUpdateSummary(
    previous,
    updated ?? {
      prayfile_lock: "1",
      spec: "prayfile-1",
      generated_by: "",
      manifest_hash: "",
      source: [],
      package: [],
      target: [],
      managed_span: [],
      provisioned: [],
    },
    selectedPackage,
    project,
  );
  const constraintBlocked = constraintBlockedPackagesJson(project);
  const status =
    manifestConstraintUpdates.length === 0 &&
    upstreamConstraintUpdates.length === 0 &&
    summary.updatedPackages.length === 0 &&
    constraintBlocked.length === 0
      ? "up_to_date"
      : "updated";
  process.stdout.write(
    `${JSON.stringify(
      {
        status,
        manifest_constraint_updates: manifestConstraintUpdates,
        upstream_constraint_updates: upstreamConstraintUpdates,
        updated_packages: summary.updatedPackages,
        constraint_blocked_packages: constraintBlocked,
      },
      null,
      2,
    )}\n`,
  );
}
