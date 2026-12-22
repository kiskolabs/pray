import { existsSync, readFileSync } from "node:fs";
import {
  defaultResolveOptions,
  type ResolveOptions,
} from "pray-core/resolve/context.js";
import { lockfilePath, manifestPath } from "../invocation.js";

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
  reports: Array<() => void>;
  before: string;
  lock: Buffer | undefined;
};
export function lockBytes() {
  return existsSync(lockfilePath()) ? readFileSync(lockfilePath()) : undefined;
}
export function updateInputs(flags: UpdateFlags): UpdateInputs {
  return {
    ...flags,
    reports: [],
    before: readFileSync(manifestPath(), "utf8"),
    lock: lockBytes(),
  };
}
