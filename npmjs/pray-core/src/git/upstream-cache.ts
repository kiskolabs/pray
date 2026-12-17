import {
  existsSync,
  mkdtempSync,
  realpathSync,
  rmSync,
  statSync,
} from "node:fs";
import { dirname, join, resolve } from "node:path";
import { PrayError } from "../errors.js";
import type { LockedGitUpstream } from "../lockfile/types.js";
import {
  type GitUpstream,
  gitRevision,
  validateGitCommit,
} from "../package-spec/git-upstream.js";
import { treeHashFromFileBytes } from "../package-spec/tree-hash.js";
import { effectiveRule, normalizeKey } from "../trust/policy-helpers.js";
import { loadTrustPolicy } from "../trust/store.js";
import type { TrustRule } from "../trust/types.js";
import {
  globalGitCacheDirectory,
  globalGitCacheReady,
  markGitCacheReady,
} from "./store.js";
import { withGitCacheLock } from "./store-lock.js";
import {
  fetchForkObjects,
  forkGit,
  initForkCache,
  networkGitProtocols,
  readForkTree,
} from "./upstream-objects.js";

interface Snapshot {
  lock: LockedGitUpstream;
  files: Map<string, Buffer>;
}

export function checkGitMapping(
  lock: LockedGitUpstream,
  spec: GitUpstream,
): void {
  if (
    lock.url !== spec.url ||
    lock.path !== spec.path ||
    lock.into !== spec.into
  ) {
    throw PrayError.integrity(
      "Git upstream URL or mapping differs from the lock. Initialize a new fork for the new mapping.",
    );
  }
}

export function withGitUpstreamCache<T>(
  spec: GitUpstream,
  operation: (cache: GitUpstreamCache) => T,
): T {
  const directory = globalGitCacheDirectory(spec.url);
  if (!directory)
    throw PrayError.resolution("Git object cache is not configured");
  const cache = new GitUpstreamCache(spec, resolve(directory));
  return withGitCacheLock(cache.directory, () => operation(cache));
}

class GitUpstreamCache {
  readonly rule: TrustRule;

  constructor(
    readonly spec: GitUpstream,
    readonly directory: string,
  ) {
    this.rule = effectiveRule(loadTrustPolicy(), spec.url);
    if (this.rule.allow === false) {
      throw PrayError.integrity(
        "Git upstream source is blocked by trust policy",
      );
    }
  }

  locked(lock: LockedGitUpstream, offline: boolean): Snapshot {
    checkGitMapping(lock, this.spec);
    let snapshot: Snapshot;
    try {
      snapshot = this.read(this.directory, lock.commit);
    } catch (error) {
      if (offline) throw error;
      this.initialize(lock.commit);
      fetchForkObjects(this.directory, this.spec.url, lock.commit, {
        refetch: true,
      });
      snapshot = this.read(this.directory, lock.commit);
    }
    this.verify(lock, snapshot, this.directory);
    return snapshot;
  }

  selected(offline: boolean): Snapshot {
    const revision = gitRevision(this.spec);
    if (this.spec.pinKind === "commit") {
      let cached: Snapshot | undefined;
      try {
        cached = this.read(this.directory, revision);
      } catch {
        // A missing commit can still be fetched from the declared URL.
      }
      if (cached) {
        this.trust(this.directory, cached.lock.commit);
        return cached;
      }
    }
    if (offline)
      throw PrayError.resolution(
        "the selected Git upstream is unavailable offline",
      );
    if (!globalGitCacheReady(this.directory)) {
      this.initialize(
        this.spec.pinKind === "commit" ? revision : this.remoteObject(revision),
      );
    }
    fetchForkObjects(this.directory, this.spec.url, revision);
    const commit = forkGit(this.directory, [
      "rev-parse",
      "--verify",
      "FETCH_HEAD^{commit}",
    ])
      .toString()
      .trim();
    if (this.spec.pinKind === "commit" && revision !== commit) {
      throw PrayError.integrity("Git revision is not the selected commit");
    }
    let snapshot: Snapshot;
    try {
      snapshot = this.read(this.directory, commit);
    } catch (error) {
      if (!(error instanceof PrayError) || error.kind !== "resolution")
        throw error;
      fetchForkObjects(this.directory, this.spec.url, commit, {
        refetch: true,
      });
      snapshot = this.read(this.directory, commit);
    }
    this.trust(this.directory, commit);
    return snapshot;
  }

  recover(lock: LockedGitUpstream, backup: string | undefined): void {
    checkGitMapping(lock, this.spec);
    if (backup !== undefined) this.restoreBackup(lock, realpathSync(backup));
    else this.locked(lock, false);
    this.retain(lock.commit);
  }

  retain(commit: string): void {
    const reference = `refs/pray/fork-bases/${commit}`;
    let current: string | undefined;
    try {
      current = forkGit(this.directory, ["rev-parse", "--verify", reference])
        .toString()
        .trim();
    } catch {
      // The zero old value below requires the ref to be absent.
    }
    if (current === commit) return;
    if (current)
      throw PrayError.integrity(
        `retained Git base ${commit} has a different object ID`,
      );
    forkGit(this.directory, [
      "update-ref",
      reference,
      commit,
      "0".repeat(commit.length),
    ]);
  }

  ensureAncestor(base: string, selected: string): void {
    try {
      forkGit(this.directory, ["merge-base", "--is-ancestor", base, selected]);
    } catch {
      throw PrayError.integrity(
        `Git commit ${selected} does not descend from locked commit ${base}`,
      );
    }
  }

  private read(repository: string, commit: string): Snapshot {
    validateGitCommit(commit);
    if (
      !existsSync(join(repository, "HEAD")) ||
      forkGit(repository, ["rev-parse", "--verify", `${commit}^{commit}`])
        .toString()
        .trim() !== commit
    ) {
      throw PrayError.resolution(`exact Git commit ${commit} is unavailable`);
    }
    const { url, path, into } = this.spec;
    const files = readForkTree(repository, commit, path);
    return {
      lock: {
        url,
        path,
        into,
        commit,
        tree_hash: treeHashFromFileBytes(files),
      },
      files,
    };
  }

  private initialize(commit: string): void {
    if (globalGitCacheReady(this.directory)) return;
    validateGitCommit(commit);
    initForkCache(this.directory, commit);
    markGitCacheReady(this.directory);
  }

  private remoteObject(revision: string): string {
    const output = forkGit(
      dirname(this.directory),
      ["ls-remote", "--refs", "--", this.spec.url, revision],
      { protocol: networkGitProtocols() },
    );
    for (const line of output.toString().trim().split("\n")) {
      const [object, ref] = line.split("\t");
      if (object && ref === revision) return object;
    }
    throw PrayError.resolution(`Git upstream ref ${revision} was not found`);
  }

  private trust(repository: string, commit: string): void {
    const allowed = this.rule.allowed_signing_keys ?? [];
    if (!this.rule.require_signed_commit && allowed.length === 0) return;
    try {
      forkGit(repository, ["verify-commit", commit]);
    } catch {
      throw PrayError.integrity(
        `Git upstream commit ${commit} requires a valid signature`,
      );
    }
    if (allowed.length === 0) return;
    const keys = forkGit(repository, [
      "log",
      "-1",
      "--no-show-signature",
      "--format=%GF%n%GK",
      commit,
      "--",
    ])
      .toString()
      .split("\n")
      .map(normalizeKey)
      .filter(Boolean);
    if (!allowed.some((key) => keys.includes(normalizeKey(key)))) {
      throw PrayError.integrity(
        `Git upstream commit ${commit} is signed by an untrusted key`,
      );
    }
  }

  private verify(
    lock: LockedGitUpstream,
    snapshot: Snapshot,
    repository: string,
  ): void {
    if (lock.tree_hash !== snapshot.lock.tree_hash)
      throw PrayError.integrity("locked Git upstream tree hash mismatch");
    this.trust(repository, lock.commit);
  }

  private restoreBackup(lock: LockedGitUpstream, source: string): void {
    const staging = mkdtempSync(
      join(dirname(this.directory), ".fork-recovery-"),
    );
    try {
      initForkCache(staging, lock.commit);
      const status = statSync(source);
      if (status.isFile()) forkGit(staging, ["bundle", "unbundle", source]);
      else if (status.isDirectory())
        fetchForkObjects(staging, source, lock.commit, { local: true });
      else
        throw PrayError.integrity(
          "Git backup must be a local repository or bundle",
        );
      this.verify(lock, this.read(staging, lock.commit), staging);
      const reference = "refs/pray/recovery";
      forkGit(staging, ["update-ref", reference, lock.commit]);
      this.initialize(lock.commit);
      fetchForkObjects(this.directory, staging, reference, {
        local: true,
        refetch: true,
      });
      this.verify(lock, this.read(this.directory, lock.commit), this.directory);
    } finally {
      rmSync(staging, { recursive: true, force: true });
    }
  }
}
