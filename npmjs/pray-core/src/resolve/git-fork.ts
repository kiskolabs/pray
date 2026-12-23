import { existsSync } from "node:fs";
import { basename, join, resolve } from "node:path";
import { PrayError } from "../errors.js";
import {
  checkGitMapping,
  withGitUpstreamCache,
} from "../git/upstream-cache.js";
import type { LockedGitUpstream, LockedPackage } from "../lockfile/types.js";
import type { ManifestPackage } from "../manifest/types.js";
import { findPrayspecFile } from "../package-spec/discovery.js";
import type { GitUpstream } from "../package-spec/git-upstream.js";
import { parsePackageSpecText } from "../package-spec/parser.js";
import type { PackageSpec } from "../package-spec/types.js";
import { validateRelativePaths } from "../package-spec/validate-paths.js";
import { destinationKind, readRegularBytes } from "../render/destination-io.js";
import { MAX_ARCHIVE_TOTAL_BYTES } from "../resource-limits.js";
import {
  declaredSourceDirectory,
  readSourceFile,
  rejectSourceSymlinks,
} from "../source-path.js";
import type { ResolveOptions } from "./context.js";
import {
  describeContentConflict,
  formatForkEntries,
  mergeFileTrees,
} from "./upstream-merge.js";

export interface GitForkChanges {
  specPath: string;
  specBefore: Buffer;
  specAfter?: Buffer;
  base: Map<string, Buffer>;
  upstream: Map<string, Buffer>;
  before: Map<string, Buffer>;
  after: Map<string, Buffer>;
  lineMerged: string[];
}

interface GitForkResolution {
  lock: LockedGitUpstream;
  files?: Map<string, Buffer>;
  changes?: GitForkChanges;
}

export function resolveGitFork(
  declaration: ManifestPackage,
  spec: PackageSpec,
  specPath: string,
  specBefore: Buffer,
  root: string,
  previous: LockedPackage | undefined,
  options: ResolveOptions,
): GitForkResolution | undefined {
  const upstream = spec.gitUpstream;
  if (!declaration.path || !upstream) return undefined;
  rejectSourceSymlinks(root, basename(specPath), "prayspec");
  if (previous?.upstream) {
    throw PrayError.integrity(
      "the existing lock names a package upstream. Initialize a new fork for the Git source.",
    );
  }
  const lock = previous?.git_upstream;
  if (lock) checkGitMapping(lock, upstream);
  const refresh =
    options.refreshGitUpstreams &&
    (options.ignoreLockedVersions ||
      options.unlockedPackages.has(declaration.name));
  const { base, selected: next } = withGitUpstreamCache(upstream, (cache) => {
    let base: ReturnType<typeof cache.locked> | undefined;
    if (lock) {
      try {
        base = cache.locked(lock, options.offline);
      } catch (error) {
        throw PrayError.integrity(
          `could not verify locked Git base ${lock.commit} for ${declaration.name}: ${(error as Error).message}. Run \`pray upstream recover ${declaration.name}\` to restore the locked base.`,
        );
      }
      cache.retain(lock.commit);
      if (
        !refresh ||
        (upstream.pinKind === "commit" && upstream.pin === lock.commit)
      ) {
        return { base };
      }
    }
    const selected = cache.selected(options.offline);
    if (base?.lock.tree_hash === selected.lock.tree_hash) return { base };
    if (base && upstream.pinKind !== "commit")
      cache.ensureAncestor(base.lock.commit, selected.lock.commit);
    cache.retain(selected.lock.commit);
    return { base, selected };
  });

  const selected =
    next ?? (refresh && options.upstreamConstraints ? base : undefined);
  if (base && !selected) return { lock: base.lock };
  if (!selected) return undefined;
  let before = mapped(upstream, base?.files ?? new Map());
  const after = mapped(upstream, selected.files);
  const paths = new Set([...before.keys(), ...after.keys()]);
  const local = localFiles(root, paths);
  if (!base && options.adoptGitForks && local.size > 0) {
    if (upstream.pinKind !== "commit") {
      throw PrayError.resolution(
        `\`--adopt\` needs a \`commit:\` pin for ${declaration.name}: pin the revision the copy came from`,
      );
    }
    // The pin is the copy's source, so a difference is a local edit and an absence a deletion.
    before = after;
  }
  const lineMerged: string[] = [];
  const merged = mergeFileTrees(before, after, local, lineMerged);
  if (Array.isArray(merged)) {
    const details = formatForkEntries(
      merged,
      "conflicts",
      describeContentConflict,
    );
    const transition = base
      ? `refreshing ${base.lock.commit} to ${selected.lock.commit}`
      : `importing ${selected.lock.commit}`;
    const hint = base ? "" : ADOPTION_HINT;
    throw PrayError.resolution(
      `upstream merge conflict for ${declaration.name} while ${transition} in ${details}${hint}`,
    );
  }

  const files = new Map(merged);
  for (const path of spec.files) {
    if (!paths.has(path)) {
      const bytes = readSourceFile(root, path, "package file");
      files.set(path, bytes);
      local.set(path, bytes);
    }
  }
  const rewrite = next || spec.files.some((path) => !files.has(path));
  if (rewrite)
    spec.files = [...files.keys()].sort((a, b) =>
      Buffer.compare(Buffer.from(a), Buffer.from(b)),
    );
  validateRelativePaths(spec);
  return {
    lock: selected.lock,
    files,
    changes: {
      specPath,
      specBefore,
      specAfter: rewrite ? undefined : specBefore,
      base: before,
      upstream: after,
      before: local,
      after: files,
      lineMerged,
    },
  };
}

function mapped(
  upstream: GitUpstream,
  files: Map<string, Buffer>,
): Map<string, Buffer> {
  return new Map(
    [...files].map(([path, bytes]) => [`${upstream.into}/${path}`, bytes]),
  );
}

export function localFiles(
  root: string,
  paths: Set<string>,
): Map<string, Buffer> {
  const files = new Map<string, Buffer>();
  let total = 0;
  for (const path of [...paths].sort()) {
    rejectSourceSymlinks(root, path, "Git fork file");
    const filename = join(root, path);
    const kind = destinationKind(filename);
    if (kind === "missing") continue;
    if (kind !== "regular")
      throw PrayError.integrity(`Git fork entry ${path} is not a regular file`);
    const bytes = readRegularBytes(filename, path);
    total += bytes.length;
    if (total > MAX_ARCHIVE_TOTAL_BYTES)
      throw PrayError.integrity(`Git fork file ${path} exceeds package limits`);
    files.set(path, bytes);
  }
  return files;
}

export function declaredGitFork(projectRoot: string, path: string): boolean {
  const root = resolve(projectRoot, path);
  if (!existsSync(root)) return false;
  const directory = declaredSourceDirectory(
    projectRoot,
    path,
    "package directory",
  );
  const spec = findPrayspecFile(directory);
  return Boolean(
    parsePackageSpecText(
      readSourceFile(
        directory,
        basename(spec),
        "package specification",
      ).toString("utf8"),
    ).gitUpstream,
  );
}

const ADOPTION_HINT =
  ". To adopt an edited copy, pin `commit:` to the revision it came from and run `pray install --adopt`";
