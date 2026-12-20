import { type GitSourceSet, prepareGitSources } from "../git/sources.js";
import type { Lockfile } from "../lockfile/types.js";
import type {
  Manifest,
  ManifestPackage,
  ManifestSource,
} from "../manifest/types.js";
import type { ResolveOptions } from "./context.js";
import { resolutionMayBenefitFromGitSourceRefresh } from "./git-refresh.js";
import { impliedSourceName } from "./implied-source.js";
import { resolveRequiredPackages } from "./required-dependencies.js";
import type { ResolvedPackage } from "./types.js";

export async function resolveCatalogs(
  projectRoot: string,
  manifest: Manifest,
  sources: ReadonlyMap<string, ManifestSource>,
  lockfile: Lockfile | undefined,
  options: ResolveOptions,
  resolveOne: (
    entry: ManifestPackage,
    gitSources: GitSourceSet,
  ) => Promise<ResolvedPackage>,
) {
  let refresh: boolean | Set<string> = options.refreshSourceRevisions;
  if (refresh && options.unlockedPackages.size) {
    refresh = new Set<string>();
    for (const entry of manifest.packages) {
      if (!options.unlockedPackages.has(entry.name) || entry.tarball) continue;
      const name = entry.path
        ? lockfile?.package.find((p) => p.name === entry.name)?.upstream?.source
        : impliedSourceName(entry, sources);
      if (name) refresh.add(name);
    }
  }
  for (;;) {
    const gitSources = prepareGitSources(
      projectRoot,
      manifest.sources,
      lockfile,
      refresh,
      options.offline,
    );

    let restart = false;
    try {
      const packages = await resolveRequiredPackages(
        manifest.packages,
        sources,
        async (entry) => {
          try {
            return await resolveOne(entry, gitSources);
          } catch (error) {
            if (
              resolutionMayBenefitFromGitSourceRefresh(error) &&
              typeof refresh !== "boolean" &&
              !manifest.packages.some(
                (root) =>
                  root.name === entry.name &&
                  root.constraint === entry.constraint,
              )
            ) {
              const name = impliedSourceName(entry, sources);
              if (
                name &&
                sources.get(name)?.kind === "git" &&
                !refresh.has(name)
              ) {
                refresh.add(name);
                restart = true;
              }
            }
            throw error;
          }
        },
      );
      if (!restart) return { packages, gitSources };
    } catch (error) {
      if (!restart) throw error;
    }
  }
}
