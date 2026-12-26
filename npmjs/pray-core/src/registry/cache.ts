import { existsSync } from "node:fs";
import { join } from "node:path";
import { PrayError } from "../errors.js";
import { sha256Hex, sha256Prefixed } from "../hashing.js";
import { parseLockfile } from "../lockfile/text.js";
import { readSourceFile } from "../source-path.js";
import {
  resolveDistributionPath,
  validateRegistryCacheIdentity,
} from "../sync/path-safety.js";

export function registryCacheDirectory(
  projectRoot: string,
  sourceKey: string,
  packageName: string,
  version: string,
): string {
  const [namespace, name] = validateRegistryCacheIdentity(packageName, version);
  const sourceHash = sha256Hex(sourceKey).slice(0, 16);
  return resolveDistributionPath(
    projectRoot,
    join(".pray", "cache", "registry", namespace, name, version, sourceHash),
  );
}

export function offlinePackageError(
  packageName: string,
  version: string,
): string {
  return `package ${packageName} ${version} is not cached and offline mode is enabled`;
}

export function localSnapshot(
  root: string,
  key: string,
  name: string,
  version?: string,
) {
  if (!version) return;
  validateRegistryCacheIdentity(name, version);
  const base = join(
    ".pray/vendor",
    name.replaceAll("/", "-"),
    version,
    `.pray-${sha256Hex(key)}`,
  );
  if (!existsSync(join(root, `${base}.json`))) return;
  const text = readSourceFile(root, `${base}.json`, "vendor metadata").toString(
    "utf8",
  );
  const archive = readSourceFile(root, `${base}.praypkg`, "vendor archive");
  const lock = parseLockfile(
    readSourceFile(root, "Prayfile.lock", "lock").toString("utf8"),
  );
  const row = lock.package.find((p) => p.name === name);
  const data = JSON.parse(text);
  const entry = data?.versions?.[0];
  if (
    !row ||
    row.version !== version ||
    data?.name !== name ||
    data.versions?.length !== 1 ||
    entry?.version !== version ||
    entry.tree_hash !== row.tree_hash ||
    entry.artifact_hash !== row.artifact_hash ||
    sha256Prefixed(archive) !== row.artifact_hash
  )
    throw PrayError.integrity("invalid registry snapshot");
  return { text, archive };
}
