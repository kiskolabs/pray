import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { localSummaryLines } from "./apply-report.js";
import { PrayError } from "./errors.js";
import {
  buildLockfile,
  lockfilesEquivalent,
  parseLockfile,
  serializeLockfile,
} from "./lockfile/index.js";
import {
  defaultLockfilePath,
  defaultManifestPath,
  projectRootFromManifest,
} from "./lockfile/paths.js";
import { parseManifest } from "./manifest/index.js";
import { manifestToJson } from "./manifest/types.js";
import {
  activeInvocationContext,
  type ProjectInvocationContext,
  projectInvocationContextFromCurrentDirectory,
} from "./project-context/index.js";
import { ensureRenderedTargetsCurrent } from "./render/check.js";
import { renderProject, writeRenderedTargets } from "./render/project.js";
import {
  defaultResolveOptions,
  type ResolveOptions,
} from "./resolve/context.js";
import {
  applyGitForkChanges,
  ensureGitForksImported,
} from "./resolve/git-fork-project.js";
import {
  resolveProject,
  resolveProjectWithGitRefreshFallback,
} from "./resolve/project.js";
import { verifyUpdateInputs } from "./resolve/update-plan.js";
import { applyPathUpstreamRefreshes } from "./resolve/upstream-refresh.js";
import { replaceProjectFile } from "./transaction/hooks.js";
import { checkProject, runTransaction } from "./transaction/index.js";
import { snapshot } from "./transaction/journal.js";
import { verifyProject } from "./verify/project.js";

/** Options for {@link materializeProject}: resolve, render, and write lockfile. */
export interface MaterializeOptions {
  repairLegacy?: boolean;
  beforeRender?: (
    project: import("./resolve/types.js").ResolvedProject,
  ) => void;
  /** Absolute or relative path to the Prayfile. */
  manifestPath?: string;
  /** Require an existing lockfile and fail when resolution would change it. */
  frozen?: boolean;
  /** Prefer locked versions without refreshing remote sources. */
  locked?: boolean;
  /** Confirm that each new Git fork was copied from its pinned commit. */
  adopt?: boolean;
  /** Resolve without network access. */
  offline?: boolean;
  /** Reject yanked releases that would otherwise be retained from the lock. */
  strict?: boolean;
  /** Refresh pinned git source revisions during resolve. */
  refreshSourceRevisions?: boolean;
  /** Require any path-owned Git forks to have been imported already. */
  requireImportedGitForks?: boolean;
}

function invocationContext(): ProjectInvocationContext {
  return (
    activeInvocationContext() ?? projectInvocationContextFromCurrentDirectory()
  );
}

/** Resolve the project, render destinations, and update `Prayfile.lock` when needed. */
export async function materializeProject(
  options: MaterializeOptions = {},
): Promise<void> {
  if (options.adopt && (options.locked || options.frozen)) {
    throw PrayError.usage(
      "--adopt cannot be combined with --locked or --frozen",
    );
  }
  // Keep the same path form as resolveProject.projectRoot so nested
  // writeRenderedTargets transactions join instead of failing on macOS /var vs /private/var.
  const transactionRoot = options.manifestPath
    ? projectRootFromManifest(resolve(options.manifestPath))
    : invocationContext().projectRoot;
  if (
    (options.locked || options.frozen) &&
    !existsSync(defaultLockfilePath(transactionRoot))
  ) {
    throw PrayError.verify(
      `Prayfile.lock is required under ${options.frozen ? "--frozen" : "--locked"}. Run pray install to create it.`,
    );
  }
  if (options.frozen) {
    try {
      return await checkProject(transactionRoot, () =>
        materializeWithOptions(options),
      );
    } catch (error) {
      if (error instanceof PrayError && error.detail === "managed_conflict")
        throw PrayError.verify(error.message);
      throw error;
    }
  }
  return runTransaction(transactionRoot, () => materializeWithOptions(options));
}

async function materializeWithOptions(
  options: MaterializeOptions,
): Promise<void> {
  const context = invocationContext();
  const manifestPath = resolve(options.manifestPath ?? context.manifestPath);
  if (!existsSync(manifestPath)) {
    throw PrayError.manifest(
      `missing ${manifestPath}; run pray init to create one`,
    );
  }

  const manifest = readFileSync(manifestPath);
  const lockfilePath = defaultLockfilePath(
    projectRootFromManifest(manifestPath),
  );
  let lock = snapshot(lockfilePath);
  const repairing =
    options.repairLegacy &&
    !options.locked &&
    !options.frozen &&
    !options.adopt &&
    lock &&
    restoreSource(lock, manifest);
  if (repairing) {
    if (!replaceProjectFile(lockfilePath, lock, repairing))
      throw PrayError.render("repair requires a project write transaction");
    lock = repairing;
  }
  const resolveOptions: ResolveOptions = {
    ...defaultResolveOptions(),
    offline: options.offline ?? false,
    strict: options.strict,
    adopt: options.adopt,
    refreshSourceRevisions: options.refreshSourceRevisions ?? false,
    environment: context.environment,
  };
  let project = await resolveProjectWithGitRefreshFallback(
    manifestPath,
    resolveOptions,
    !options.locked && !options.frozen,
  );
  if (
    options.adopt &&
    !project.packages.some((entry) => entry.gitUpstream && entry.gitForkChanges)
  ) {
    throw PrayError.resolution(
      "--adopt requires a first Git fork import with a commit pin",
    );
  }
  if (options.requireImportedGitForks) ensureGitForksImported(project);
  const previousLockfile = lock
    ? parseLockfile(lock.toString("utf8"))
    : undefined;
  if (!options.locked && !options.frozen) {
    if (
      await applyPathUpstreamRefreshes(
        project,
        previousLockfile,
        undefined,
        resolveOptions,
      )
    ) {
      project = await resolveProjectWithGitRefreshFallback(
        manifestPath,
        resolveOptions,
        true,
      );
    }
  }
  options.beforeRender?.(project);
  const rendered = renderProject(project);
  const nextLockfile = buildLockfile({
    manifestHash: project.manifestHash,
    ...(project.environment ? { environment: project.environment } : {}),
    projectRoot: project.projectRoot,
    manifestSources: project.manifest.sources,
    manifestTargets: project.manifest.targets,
    rendered,
    packages: project.packages,
    sourceRevisions: project.sourceRevisions,
    sourceHostKeys: project.sourceHostKeys,
    project,
    previousLockfile,
  });

  if (
    repairing &&
    (!previousLockfile ||
      !lockfilesEquivalent(nextLockfile, {
        ...nextLockfile,
        package: previousLockfile.package,
      }))
  )
    throw PrayError.verify("legacy repair would change package pins");
  const unchanged =
    previousLockfile && lockfilesEquivalent(previousLockfile, nextLockfile);
  if (options.locked || options.frozen) {
    const flag = options.frozen ? "--frozen" : "--locked";
    if (
      options.frozen &&
      previousLockfile &&
      previousLockfile.manifest_hash !== project.manifestHash
    ) {
      ensureRenderedTargetsCurrent(project, rendered, previousLockfile);
    }
    if (!unchanged || !previousLockfile) {
      throw PrayError.resolution(
        `Prayfile.lock would change under ${flag}. Run pray install to update it.`,
      );
    }
    if (options.frozen) {
      verifyProject(project, previousLockfile, options.strict);
      ensureRenderedTargetsCurrent(project, rendered, previousLockfile);
      return;
    }
  }

  if (!options.locked) applyGitForkChanges(project);
  writeRenderedTargets(project, rendered, previousLockfile);
  verifyUpdateInputs(project, options.locked ? "before" : "after");
  const current = snapshot(lockfilePath);
  if (
    !readFileSync(manifestPath).equals(manifest) ||
    (lock ? !current?.equals(lock) : current !== undefined)
  )
    throw PrayError.integrity(
      "project changed during install. Run `pray plan` again.",
    );
  if (!options.locked) {
    if (
      (repairing || !unchanged) &&
      !replaceProjectFile(
        lockfilePath,
        lock,
        Buffer.from(serializeLockfile(nextLockfile)),
      )
    )
      throw PrayError.render("install requires a project write transaction");
    for (const line of localSummaryLines(previousLockfile, project)) {
      process.stdout.write(`${line}\n`);
    }
  }
}

function restoreSource(lock: Buffer, manifest: Buffer): Buffer | undefined {
  if (!lock.includes("pray 1.27.0")) return;
  const candidate = Buffer.concat([Buffer.from("source = []\n"), lock]);
  let old: ReturnType<typeof parseLockfile>;
  try {
    old = parseLockfile(candidate.toString("utf8"));
  } catch (error) {
    if (error instanceof PrayError) return;
    throw error;
  }
  if (
    old.generated_by !== "pray 1.27.0" ||
    old.prayfile_lock !== "1" ||
    old.spec !== "0.1"
  )
    return;
  const recipe = parseManifest(manifest.toString("utf8"));
  if (
    recipe.sources.length ||
    !recipe.packages.length ||
    recipe.packages.some((p) => !p.path || p.git || p.source) ||
    !old.package.length ||
    old.package.some(
      (p) =>
        p.source ||
        p.upstream ||
        p.git_upstream ||
        p.artifact !== `path:${p.path}`,
    )
  )
    return;
  return candidate;
}

export async function printManifest(
  manifestPath: string = defaultManifestPath(),
): Promise<void> {
  const project = await resolveProject(manifestPath, defaultResolveOptions());
  process.stdout.write(
    `${JSON.stringify(manifestToJson(project.manifest), null, 2)}\n`,
  );
}
