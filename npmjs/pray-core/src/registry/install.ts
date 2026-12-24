import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  renameSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { basename, dirname, join } from "node:path";
import { unpackPraypkg } from "../archive/praypkg.js";
import { PrayError } from "../errors.js";
import { sha256Prefixed } from "../hashing.js";
import type { ManifestPackage } from "../manifest/types.js";
import {
  findPrayspecFile,
  parsePackageSpec,
  treeHashForRoot,
} from "../package-spec/index.js";
import { readSourceFile } from "../source-path.js";
import { verifyRegistrySignature } from "./signature.js";
import type { RegistryPackageVersion } from "./types.js";

const receipt = ".pray-artifact-hash";

export function installArtifactToCache(
  cacheDirectory: string,
  declaration: ManifestPackage,
  selected: RegistryPackageVersion,
  artifactBytes: Buffer,
): void {
  requireIntegrityFields(declaration.name, selected);
  replaceCacheDirectory(cacheDirectory, (candidate) => {
    validateAndUnpack(candidate, declaration, selected, artifactBytes);
    writeFileSync(join(candidate, receipt), selected.artifactHash!, {
      flag: "wx",
    });
  });
}

export function replaceCacheDirectory(
  destination: string,
  prepare: (path: string) => void,
): void {
  const parent = dirname(destination);
  mkdirSync(parent, { recursive: true });
  const staging = mkdtempSync(join(parent, ".pray-"));
  const candidate = join(staging, "package");
  const previous = join(staging, "previous");
  try {
    mkdirSync(candidate);
    prepare(candidate);
    if (existsSync(destination)) renameSync(destination, previous);
    try {
      renameSync(candidate, destination);
    } catch (error) {
      if (existsSync(previous)) renameSync(previous, destination);
      throw error;
    }
  } finally {
    rmSync(staging, { recursive: true, force: true });
  }
}

export function requireIntegrityFields(
  packageName: string,
  selected: RegistryPackageVersion,
): void {
  if (!selected.artifactHash) {
    throw PrayError.integrity(
      `package ${packageName} ${selected.version} is missing artifact_hash`,
    );
  }
  if (!selected.treeHash) {
    throw PrayError.integrity(
      `package ${packageName} ${selected.version} is missing tree_hash`,
    );
  }
}

function validateAndUnpack(
  cacheDirectory: string,
  declaration: ManifestPackage,
  selected: RegistryPackageVersion,
  artifactBytes: Buffer,
): void {
  const artifactHash = sha256Prefixed(artifactBytes);
  if (artifactHash !== selected.artifactHash) {
    throw PrayError.integrity(
      `package artifact hash mismatch for ${declaration.name} ${selected.version}`,
    );
  }

  verifyRegistrySignature(declaration.name, selected, artifactBytes);
  unpackPraypkg(artifactBytes, cacheDirectory);
  const specPath = findPrayspecFile(cacheDirectory);
  const spec = parsePackageSpec(readFileSync(specPath, "utf8"));
  if (spec.name !== declaration.name) {
    throw PrayError.resolution(
      `package path ${cacheDirectory} declares ${spec.name}, expected ${declaration.name}`,
    );
  }
  if (spec.version !== selected.version) {
    throw PrayError.resolution(
      `package ${declaration.name} version ${spec.version} does not match registry version ${selected.version}`,
    );
  }
  const treeHash = treeHashForRoot(cacheDirectory, spec);
  if (treeHash !== selected.treeHash) {
    throw PrayError.integrity(
      `package tree hash mismatch for ${declaration.name} ${selected.version}`,
    );
  }
}

export function cacheReady(
  cacheDirectory: string,
  selected: RegistryPackageVersion,
): boolean {
  if (
    !existsSync(cacheDirectory) ||
    !artifactMatches(cacheDirectory, selected.artifactHash)
  )
    return false;
  let specPath: string;
  try {
    specPath = findPrayspecFile(cacheDirectory);
  } catch {
    return false;
  }
  const bytes = readSourceFile(cacheDirectory, basename(specPath), "prayspec");
  const spec = parsePackageSpec(
    new TextDecoder("utf-8", { fatal: true }).decode(bytes),
  );
  // A missing listed file in a receipted tree is an integrity failure.
  return (
    spec.version === selected.version &&
    selected.treeHash !== undefined &&
    treeHashForRoot(cacheDirectory, spec) === selected.treeHash
  );
}

export function artifactMatches(
  root: string,
  hash: string | undefined,
): boolean {
  try {
    return (
      hash !== undefined &&
      readSourceFile(root, receipt, "archive digest").equals(Buffer.from(hash))
    );
  } catch {
    return false;
  }
}
