import { existsSync } from "node:fs";
import { localSummaryLines } from "pray-core/apply-report.js";
import { PrayError } from "pray-core/errors.js";
import { inputPlan } from "pray-core/input-plan.js";
import { buildLockfile, readLockfile } from "pray-core/lockfile/index.js";
import {
  provisionedDestinationStatus,
  provisionedDestinationStatuses,
} from "pray-core/render/dest.js";
import { renderProject } from "pray-core/render/project.js";
import { defaultResolveOptions } from "pray-core/resolve/context.js";
import type { ResolvedProject } from "pray-core/resolve/types.js";
import {
  lockfilePath,
  resolveCurrentProject,
  resolveCurrentProjectWithGitRefreshFallback,
} from "../invocation.js";
import { previewLicenses } from "./licenses.js";

export async function runPlanCommand(argumentsList: string[]): Promise<void> {
  const remote = parsePlanArguments(argumentsList);
  const project = remote
    ? await resolveCurrentProject({
        ...defaultResolveOptions(),
        refreshSourceRevisions: true,
        refreshGitUpstreams: true,
        ignoreLockedVersions: true,
      })
    : await resolveCurrentProjectWithGitRefreshFallback(
        defaultResolveOptions(),
        true,
      );
  previewLicenses(project);
  const rendered = renderProject(project);
  const previous = existsSync(lockfilePath())
    ? readLockfile(lockfilePath())
    : undefined;
  const nextLockfile = buildLockfile({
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
  const destinations = provisionedDestinationStatuses(project, previous);
  process.stdout.write("Plan\n");
  for (const line of inputPlan(project, rendered))
    process.stdout.write(line + "\n");
  for (const line of localSummaryLines(previous, project)) {
    process.stdout.write(`${line}\n`);
  }
  for (const target of rendered) {
    process.stdout.write(`would render ${target.path}\n`);
  }
  for (const [file, status] of destinations) {
    process.stdout.write(`Provisioned ${file.path}: ${status}\n`);
  }
  if (!previous) {
    return;
  }
  for (const packageEntry of nextLockfile.package) {
    const previousPackage = previous.package.find(
      (entry) => entry.name === packageEntry.name,
    );
    if (
      packageEntry.git_upstream &&
      packageEntry.git_upstream.commit !== previousPackage?.git_upstream?.commit
    ) {
      process.stdout.write(
        `would update Git upstream for ${packageEntry.name} ${previousPackage?.git_upstream?.commit ?? "none"} -> ${packageEntry.git_upstream.commit}\n`,
      );
    }
    if (previousPackage && previousPackage.version !== packageEntry.version) {
      process.stdout.write(
        `would update ${packageEntry.name} ${previousPackage.version} -> ${packageEntry.version}\n`,
      );
    }
  }
}

export function provisionedChange(
  project: ResolvedProject,
  file: Parameters<typeof provisionedDestinationStatus>[1],
  previous: Parameters<typeof provisionedDestinationStatus>[2],
): string {
  return provisionedDestinationStatus(project, file, previous);
}

function parsePlanArguments(argumentsList: string[]): boolean {
  let remote = false;
  for (const argument of argumentsList) {
    if (argument === "--remote") {
      remote = true;
      continue;
    }
    throw PrayError.usage(`unknown plan flag: ${argument}`);
  }
  return remote;
}
