import { existsSync } from "node:fs";
import { PrayError } from "pray-core/errors.js";
import {
  buildLockfile,
  readLockfile,
  writeLockfile,
} from "pray-core/lockfile/index.js";
import {
  defaultLockfilePath,
  defaultManifestPath,
} from "pray-core/lockfile/paths.js";
import {
  addPackageToManifest,
  removePackageFromManifest,
} from "pray-core/manifest/edit.js";
import { materializeProject } from "pray-core/materialize.js";
import {
  renderProject,
  writeRenderedTargets,
} from "pray-core/render/project.js";
import { ensureGitForksImported } from "pray-core/resolve/git-fork-project.js";
import { resolveProject } from "pray-core/resolve/project.js";

export async function runAdd(argumentsList: string[]): Promise<void> {
  const name = argumentsList[0];
  if (!name) {
    throw PrayError.usage("add requires a package name");
  }
  let constraint: string | undefined;
  let path: string | undefined;
  for (let index = 1; index < argumentsList.length; index += 1) {
    const argument = argumentsList[index];
    if (argument === undefined) {
      continue;
    }
    if (argument === "--path") {
      path = argumentsList[index + 1];
      index += 1;
    } else if (!constraint) {
      constraint = argument;
    }
  }
  addPackageToManifest(defaultManifestPath(), name, { constraint, path });
}

export async function runRemove(name: string | undefined): Promise<void> {
  if (!name) {
    throw PrayError.usage("remove requires a package name");
  }
  removePackageFromManifest(defaultManifestPath(), name);
  await materializeProject();
}

export async function runUnlock(name: string | undefined): Promise<void> {
  if (!name) {
    throw PrayError.usage("unlock requires a package name");
  }
  const manifestPath = defaultManifestPath();
  const project = await resolveProject(manifestPath);
  ensureGitForksImported(project);
  if (!project.manifest.packages.some((entry) => entry.name === name)) {
    throw PrayError.manifest(`package ${name} not found`);
  }
  const lockfilePath = defaultLockfilePath(project.projectRoot);
  const previous = existsSync(lockfilePath)
    ? readLockfile(lockfilePath)
    : undefined;
  const rendered = renderProject(project);
  const updatedLockfile = buildLockfile({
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
  writeRenderedTargets(project, rendered, previous);
  writeLockfile(lockfilePath, updatedLockfile);
  process.stdout.write(`Unlocked ${name}\n`);
}
