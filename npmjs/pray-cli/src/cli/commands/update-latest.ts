import { existsSync } from "node:fs";
import {
  latestConstraintForPackage,
  versionSatisfies,
} from "pray-core/constraint.js";
import { PrayError } from "pray-core/errors.js";
import { readLockfile } from "pray-core/lockfile/index.js";
import { parseManifest } from "pray-core/manifest/index.js";
import { replacePackageDeclaration } from "pray-core/manifest/package-declaration.js";
import { printlnStdout } from "pray-core/output.js";
import { resolveProject } from "pray-core/resolve/project.js";
import {
  type PathUpstreamLatestConstraint,
  planPathUpstreamLatestConstraints,
} from "pray-core/resolve/upstream-latest.js";
import {
  lockfilePath,
  manifestPath,
  resolveCurrentProject,
} from "../invocation.js";
import { writeUpdate } from "./update-core.js";
import { type UpdateInputs, updateResolveOptions } from "./update-inputs.js";

export async function updateLatestCommand(inputs: UpdateInputs): Promise<void> {
  const { packageName, json, before: originalText } = inputs;
  const path = manifestPath();
  let manifestText = originalText;
  const options = updateResolveOptions(packageName);
  const project = await resolveCurrentProject(options);
  if (
    packageName &&
    !project.manifest.packages.some((entry) => entry.name === packageName)
  ) {
    throw PrayError.manifest(`package ${packageName} not found`);
  }

  const manifestUpdates: Array<{
    name: string;
    from_constraint: string;
    to_constraint: string;
    registry_latest_version: string;
  }> = [];

  for (const resolved of project.packages) {
    if (packageName && resolved.declaration.name !== packageName) {
      continue;
    }
    const registryLatest = resolved.registryLatestVersion;
    if (!registryLatest) {
      continue;
    }
    if (versionSatisfies(registryLatest, resolved.declaration.constraint)) {
      continue;
    }
    const newConstraint = latestConstraintForPackage(
      resolved.declaration.constraint,
      registryLatest,
    );
    if (!versionSatisfies(registryLatest, newConstraint)) {
      throw PrayError.resolution(
        `derived constraint ${newConstraint} does not admit registry latest ${registryLatest} for ${resolved.declaration.name}`,
      );
    }
    manifestUpdates.push({
      name: resolved.declaration.name,
      from_constraint: resolved.declaration.constraint,
      to_constraint: newConstraint,
      registry_latest_version: registryLatest,
    });
    manifestText = replacePackageDeclaration(manifestText, {
      ...resolved.declaration,
      constraint: newConstraint,
    });
  }

  const previous = existsSync(lockfilePath())
    ? readLockfile(lockfilePath())
    : undefined;
  const upstreamPlans = await planPathUpstreamLatestConstraints(
    project,
    previous,
    packageName,
    options,
  );
  const upstreamConstraintUpdates = upstreamPlans.map((plan) => ({
    name: plan.packageName,
    from_constraint: plan.currentConstraint,
    to_constraint: plan.newConstraint,
    latest_version: plan.latestVersion,
  }));

  if (!json)
    inputs.reports.push(() => {
      if (manifestUpdates.length === 0 && upstreamPlans.length === 0) {
        printlnStdout("All package constraints already allow latest versions");
      } else {
        for (const update of manifestUpdates) {
          printlnStdout(
            `Prayfile: ${update.name} constraint ${update.from_constraint} -> ${update.to_constraint} (registry latest ${update.registry_latest_version})`,
          );
        }
        printLatestUpstreamConstraints(upstreamPlans);
      }
    });

  options.upstreamConstraints = new Map(
    upstreamPlans.map((plan) => [plan.packageName, plan.newConstraint]),
  );
  const needsResolution =
    manifestUpdates.length > 0 ||
    project.packages.some((entry) => entry.upstream || entry.gitUpstream);
  const candidate = needsResolution
    ? await resolveProject(path, options, parseManifest(manifestText))
    : project;
  await writeUpdate(
    candidate,
    inputs,
    manifestUpdates,
    manifestText,
    upstreamConstraintUpdates,
  );
}

function printLatestUpstreamConstraints(
  plans: readonly PathUpstreamLatestConstraint[],
): void {
  for (const plan of plans) {
    printlnStdout(
      `${plan.packageName} upstream ${plan.currentConstraint} -> ${plan.newConstraint} (latest ${plan.latestVersion})`,
    );
  }
}
