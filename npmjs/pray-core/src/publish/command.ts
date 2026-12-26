import { PrayError } from "../errors.js";
import {
  defaultManifestPath,
  projectRootFromManifest,
} from "../lockfile/paths.js";
import { parseManifest, readManifestText } from "../manifest/index.js";
import type { ManifestPublishRemote } from "../manifest/types.js";
import { printlnStdout } from "../output.js";
import { checkReleaseLicense, releaseMode } from "../package-spec/license.js";
import { loadPackageSigningKey } from "../registry/package-signing.js";
import { resolveProject } from "../resolve/project.js";
import type { ResolvedPackage, ResolvedProject } from "../resolve/types.js";
import { publishToRoot, publishToServer } from "./index.js";
import {
  allowedPublishNames,
  type PublishCliDest,
  type PublishDestination,
  resolvePathRemote,
  resolvePublishDestinations,
} from "./remote.js";
import {
  emptyPublishStats,
  mergePublishStats,
  printPublishFooter,
  redactPublishTarget,
} from "./report.js";

export function loadPublishRemotes(): {
  projectRoot: string;
  remotes: ManifestPublishRemote[];
} {
  const path = defaultManifestPath();
  const manifest = parseManifest(readManifestText(path));
  return {
    projectRoot: projectRootFromManifest(path),
    remotes: manifest.publishRemotes ?? [],
  };
}

export async function runPublish(argumentsList: string[]): Promise<void> {
  const mode = releaseMode(argumentsList);
  const cli = parsePublishCli(
    argumentsList.filter(
      (arg) => arg !== "--strict" && arg !== "--metadata-only",
    ),
  );
  const { projectRoot, remotes } = loadPublishRemotes();
  const dests = resolvePublishDestinations(remotes, cli, projectRoot);
  const project = await resolveProject(defaultManifestPath());
  const selections = dests.map((dest) => ({
    dest,
    packages: selectedPackages(project, dest.packages),
  }));
  // Each writer validates its selection. Check across destinations before the first write.
  if (cli.dryRun || selections.length > 1) {
    for (const entry of new Set(
      selections.flatMap((selection) => selection.packages),
    ))
      checkReleaseLicense(entry, mode, true);
  }
  const signingKey = loadPackageSigningKey(cli.signingKey);
  if (cli.resign) {
    if (!signingKey)
      throw PrayError.usage("publish --resign requires a signing key");
    if (dests.some((dest) => dest.server))
      throw PrayError.usage(
        "publish --resign requires a local root destination",
      );
    if (cli.dryRun)
      throw PrayError.usage(
        "publish --resign cannot be combined with --dry-run",
      );
  }
  if (cli.dryRun) {
    printPublishPlan(selections);
    return;
  }
  let stats = emptyPublishStats();
  for (const { dest, packages } of selections) {
    const filtered = { ...project, packages };
    const target = dest.root ?? dest.server ?? dest.name;
    if (dest.root) {
      stats = mergePublishStats(
        stats,
        await publishToRoot(
          filtered,
          dest.root,
          "local",
          undefined,
          dest.name,
          target,
          signingKey,
          mode,
          cli.resign,
        ),
      );
    }
    if (dest.server) {
      stats = mergePublishStats(
        stats,
        await publishToServer(
          filtered,
          dest.server,
          "local",
          undefined,
          dest.name,
          target,
          signingKey,
          mode,
        ),
      );
    }
  }
  printPublishFooter(stats);
}

export function optionalPathRemoteRoot(
  to: string | undefined,
  root: string,
): string {
  try {
    const { projectRoot, remotes } = loadPublishRemotes();
    if (remotes.length === 0 && !to) {
      return root;
    }
    const cliRoot = root === "." ? undefined : root;
    return resolvePathRemote(remotes, to, cliRoot, projectRoot);
  } catch (error) {
    if (
      to === undefined &&
      error instanceof PrayError &&
      error.kind === "manifest"
    ) {
      return root;
    }
    throw error;
  }
}

function parsePublishCli(
  argumentsList: string[],
): PublishCliDest & { dryRun: boolean; resign: boolean; signingKey?: string } {
  const roots: string[] = [];
  const servers: string[] = [];
  const to: string[] = [];
  let dryRun = false;
  let resign = false;
  let signingKey: string | undefined;
  for (let index = 0; index < argumentsList.length; index += 1) {
    const argument = argumentsList[index];
    if (argument === "--root") {
      const value = argumentsList[index + 1];
      if (!value || value.startsWith("--")) {
        throw PrayError.usage("publish requires a path after --root");
      }
      roots.push(value);
      index += 1;
    } else if (argument === "--server") {
      const value = argumentsList[index + 1];
      if (!value || value.startsWith("--")) {
        throw PrayError.usage("publish requires a URL after --server");
      }
      servers.push(value);
      index += 1;
    } else if (argument === "--to") {
      const value = argumentsList[index + 1];
      if (!value || value.startsWith("--")) {
        throw PrayError.usage("publish requires a name after --to");
      }
      to.push(value);
      index += 1;
    } else if (argument === "--dry-run") {
      dryRun = true;
    } else if (argument === "--resign") {
      resign = true;
    } else if (argument === "--signing-key") {
      signingKey = argumentsList[index + 1];
      if (!signingKey || signingKey.startsWith("--")) {
        throw PrayError.usage("publish requires a path after --signing-key");
      }
      index += 1;
    } else if (argument?.startsWith("--")) {
      throw PrayError.usage(`unknown publish flag: ${argument}`);
    } else if (argument) {
      throw PrayError.usage(`unexpected publish argument: ${argument}`);
    }
  }
  return { to, roots, servers, dryRun, signingKey, resign };
}

function selectedPackages(
  project: ResolvedProject,
  listed: string[],
): ResolvedPackage[] {
  const allowed = allowedPublishNames(project.manifest, listed);
  const selected = project.packages.filter((entry) =>
    allowed.includes(entry.declaration.name),
  );
  if (selected.length === 0) {
    throw PrayError.usage(
      "no path packages to publish; remote dependencies are not published",
    );
  }
  return selected;
}

function printPublishPlan(
  selections: { dest: PublishDestination; packages: ResolvedPackage[] }[],
): void {
  for (const { dest, packages } of selections) {
    const target = dest.root ?? dest.server ?? dest.name;
    for (const packageEntry of packages) {
      printlnStdout(
        `publish ${packageEntry.declaration.name} ${packageEntry.spec.version} -> ${redactPublishTarget(dest.name)} (${redactPublishTarget(target)})`,
      );
    }
  }
}
