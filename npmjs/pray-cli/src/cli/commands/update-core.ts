import { existsSync, readFileSync } from "node:fs";
import { PrayError } from "pray-core/errors.js";
import {
  buildLockfile,
  lockfilesEquivalent,
  readLockfile,
  serializeLockfile,
} from "pray-core/lockfile/index.js";
import type { Lockfile } from "pray-core/lockfile/types.js";
import { printlnStdout, quiet } from "pray-core/output.js";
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
import { updateDiff } from "pray-core/resolve/update-diff.js";
import {
  projectPlan,
  verifyUpdateInputs,
} from "pray-core/resolve/update-plan.js";
import { formatForkPaths } from "pray-core/resolve/upstream-merge.js";
import { replaceProjectFile } from "pray-core/transaction/hooks.js";
import { canonicalPlan, canonicalPlanId } from "pray-core/update-preview.js";
import {
  lockfilePath,
  manifestPath,
  resolveCurrentProject,
} from "../invocation.js";
import {
  printUpdateDestinations,
  updateDestinations,
} from "./update-outputs.js";
import {
  mergeSelectedPackageUpdate,
  printConstraintBlockedPackages,
  printUpdateJsonReport,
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
  remoteSummary(project, previous, updated, selectedPackage, checkAvailability);
}
function remoteSummary(
  project: ResolvedProject,
  previous: Lockfile | undefined,
  updated: Lockfile,
  selectedPackage: string | undefined,
  checkAvailability: boolean,
) {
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

export interface UpdateFlags {
  packageName?: string;
  major: boolean;
  latest: boolean;
  dryRun: boolean;
  json: boolean;
  diff: boolean;
  expect?: string;
}

export type UpdateInputs = UpdateFlags & {
  before: string;
  lock: Buffer | undefined;
};
function lockBytes() {
  return existsSync(lockfilePath()) ? readFileSync(lockfilePath()) : undefined;
}
export function updateInputs(flags: UpdateFlags): UpdateInputs {
  return {
    ...flags,
    before: readFileSync(manifestPath(), "utf8"),
    lock: lockBytes(),
  };
}

export async function updateWithManifestConstraints(
  inputs: UpdateInputs,
): Promise<void> {
  const options = updateResolveOptions(inputs.packageName);
  options.upstreamConstraints = new Map();
  const project = await resolveCurrentProject(options);
  await writeUpdate(project, inputs, [], inputs.before, []);
}

function printLineMerges(name: string, paths: readonly string[]): void {
  if (paths.length > 0)
    printlnStdout(`${name} line-merged: ${formatForkPaths(paths, "paths")}`);
}

export async function writeUpdate(
  project: ResolvedProject,
  inputs: UpdateInputs,
  manifestConstraintUpdates: Parameters<typeof printUpdateJsonReport>[0],
  manifestUpdate: string,
  upstreamConstraintUpdates: Parameters<typeof printUpdateJsonReport>[5],
): Promise<void> {
  const { packageName, json, dryRun, before, lock, expect, diff, latest } =
    inputs;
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
      ? mergeSelectedPackageUpdate(
          previous,
          updatedLockfile,
          packageName,
          project,
        )
      : updatedLockfile;
  const destinations = updateDestinations(project, laidOut, previous);
  const canonical = canonicalPlan(
    projectPlan(
      project,
      previous,
      merged,
      packageName,
      before,
      manifestUpdate,
      lock,
    ),
  );
  const id = canonicalPlanId(canonical);
  if (expect && expect !== id)
    throw PrayError.integrity(
      `update plan mismatch: expected ${expect}, computed ${id}`,
    );
  const current = lockBytes();
  if (
    !readFileSync(project.manifestPath).equals(Buffer.from(before)) ||
    (lock ? !current?.equals(lock) : current !== undefined)
  ) {
    throw PrayError.integrity(
      "project changed during update. Run the preview again.",
    );
  }
  verifyUpdateInputs(project, "before");
  if (dryRun) {
    if (json) {
      console.log(
        JSON.stringify({
          version: 1,
          plan_id: id,
          plan: JSON.parse(canonical),
          omitted_paths: 0,
          conflicts: false,
        }),
      );
      return;
    }
    if (!latest) remoteSummary(project, previous, merged, packageName, false);
    printUpdateDestinations(destinations);
    if (diff && !quiet()) process.stdout.write(updateDiff(project));
    process.stdout.write(`plan: ${id}\n`);
    return;
  }
  applyGitForkChanges(project);
  writeRenderedTargets(project, rendered, previous);
  if (manifestUpdate !== before)
    replaceProjectFile(
      project.manifestPath,
      Buffer.from(before),
      Buffer.from(manifestUpdate),
    );
  const serialized =
    lock && previous && lockfilesEquivalent(merged, previous)
      ? lock
      : Buffer.from(serializeLockfile(merged));
  if (!replaceProjectFile(lockfilePath(), lock, serialized)) {
    throw PrayError.render("update requires a project write transaction");
  }
  verifyUpdateInputs(project, "after");
  if (
    !readFileSync(project.manifestPath).equals(Buffer.from(manifestUpdate)) ||
    !lockBytes()?.equals(serialized)
  ) {
    throw PrayError.integrity(
      "project changed during update. Run the preview again.",
    );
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
  printUpdateDestinations(destinations);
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
