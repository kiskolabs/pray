import { basename, join } from "node:path";
import { PrayError } from "../errors.js";
import { withGitUpstreamCache } from "../git/upstream-cache.js";
import type { Lockfile } from "../lockfile/types.js";
import type { Manifest } from "../manifest/types.js";
import { findPrayspecFile } from "../package-spec/discovery.js";
import { parsePackageSpecText } from "../package-spec/parser.js";
import { renderPackageSpec } from "../package-spec/render.js";
import { declaredSourceDirectory, readSourceFile } from "../source-path.js";
import { replaceProjectFile } from "../transaction/hooks.js";
import type { ResolvedProject } from "./types.js";

export function applyGitForkChanges(project: ResolvedProject): void {
  for (const entry of project.packages) {
    const changes = entry.gitForkChanges;
    if (!changes) continue;
    const paths = new Set([...changes.before.keys(), ...changes.after.keys()]);
    for (const path of [...paths].sort()) {
      if (
        !replaceProjectFile(
          join(entry.root, path),
          changes.before.get(path),
          changes.after.get(path),
        )
      ) {
        throw PrayError.render(
          "Git fork changes require a project write transaction",
        );
      }
    }
    replaceProjectFile(
      changes.specPath,
      changes.specBefore,
      changes.specAfter ?? Buffer.from(renderPackageSpec(entry.spec)),
    );
  }
}

export function ensureGitForksImported(project: ResolvedProject): void {
  const pending = project.packages.find((entry) => entry.gitForkChanges);
  if (pending) {
    throw PrayError.resolution(
      `Run \`pray install\` to import the Git upstream for ${pending.declaration.name} first.`,
    );
  }
}

export function remoteGitForkLines(project: ResolvedProject): string[] {
  return project.packages.flatMap((entry) => {
    const base = entry.gitUpstream;
    const upstream = entry.spec.gitUpstream;
    if (
      !base ||
      !upstream ||
      (upstream.pinKind === "commit" && upstream.pin === base.commit)
    )
      return [];
    const selected = withGitUpstreamCache(upstream, (cache) =>
      cache.selected(false),
    );
    return base.tree_hash === selected.lock.tree_hash
      ? []
      : [
          `${entry.declaration.name} Git upstream ${base.commit} -> ${selected.lock.commit}`,
        ];
  });
}

export function recoverGitFork(
  projectRoot: string,
  manifest: Manifest,
  lockfile: Lockfile,
  name: string,
  backup: string | undefined,
): void {
  const path = manifest.packages.find((entry) => entry.name === name)?.path;
  if (!path) throw PrayError.resolution(`${name} is not a path-owned package`);
  const root = declaredSourceDirectory(projectRoot, path, "package directory");
  const specPath = findPrayspecFile(root);
  const spec = parsePackageSpecText(
    readSourceFile(root, basename(specPath), "prayspec").toString("utf8"),
  );
  const upstream = spec.gitUpstream;
  if (spec.name !== name || !upstream)
    throw PrayError.resolution(`${name} has no Git upstream declaration`);
  const lock = lockfile.package.find(
    (entry) => entry.name === name,
  )?.git_upstream;
  if (!lock) throw PrayError.resolution(`${name} has no locked Git upstream`);

  try {
    withGitUpstreamCache(upstream, (cache) => cache.recover(lock, backup));
  } catch (error) {
    throw PrayError.integrity(
      `could not recover locked Git base ${lock.commit} for ${name}: ${(error as Error).message}`,
    );
  }
}
