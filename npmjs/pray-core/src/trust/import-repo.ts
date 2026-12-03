import { spawnSync } from "node:child_process";
import { devNull } from "node:os";
import { PrayError } from "../errors.js";
import { gitEnvironment } from "../git/environment.js";
import { gitSourceCachedRepository } from "../git/lookup.js";
import {
  appendMissingKeys,
  mutableRuleForMatchPrefix,
} from "./policy-helpers.js";
import { loadTrustPolicy, saveTrustPolicy } from "./store.js";

export function importSigningKeysFromRepository(
  projectRoot: string,
  sourceUrl: string,
  matchPrefix: string | undefined,
): number {
  const cloneUrl = sourceUrl.replace(/^git\+/, "");
  const repository = gitSourceCachedRepository(projectRoot, cloneUrl);
  if (!repository) {
    throw PrayError.resolution(`no cached git repository for ${cloneUrl}`);
  }
  const keys = repositorySigningKeys(repository);
  if (keys.length === 0) {
    throw PrayError.unsupported(
      `no commit signing key/fingerprint found for HEAD in ${repository}`,
    );
  }
  const policy = loadTrustPolicy();
  const rule = mutableRuleForMatchPrefix(policy, matchPrefix ?? cloneUrl);
  const result = appendMissingKeys(rule.allowed_signing_keys, keys);
  rule.allowed_signing_keys = result.list;
  saveTrustPolicy(policy);
  return result.added;
}

export function repositorySigningKeys(
  repository: string,
  revision = "HEAD",
): string[] {
  const result = spawnSync(
    "git",
    [
      "--no-replace-objects",
      "-c",
      `gpg.ssh.allowedSignersFile=${devNull}`,
      "log",
      "-1",
      "--no-show-signature",
      "--format=%G?%n%GF%n%GK",
      "--end-of-options",
      revision,
      "--",
    ],
    {
      cwd: repository,
      encoding: "utf8",
      env: gitEnvironment(),
      stdio: ["ignore", "pipe", "ignore"],
    },
  );
  if (result.status !== 0) {
    return [];
  }
  const [signature, ...keys] = result.stdout.trim().split("\n");
  if (signature !== "G" && signature !== "U") {
    return [];
  }
  return [...new Set(keys.map((key) => key.trim()).filter(Boolean))];
}
