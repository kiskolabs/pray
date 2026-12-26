import { existsSync, readFileSync } from "node:fs";
import { isAbsolute, resolve } from "node:path";
import { PrayError } from "../errors.js";
import { materializeGitCatalogFile } from "../git/materialize.js";
import {
  rejectAbsoluteArtifactPath,
  resolveDistributionPath,
} from "../sync/path-safety.js";

export function localRegistryRoot(
  projectRoot: string,
  sourceUrl: string,
): string {
  const path = sourceUrl.startsWith("file://")
    ? sourceUrl.slice("file://".length)
    : sourceUrl;
  return isAbsolute(path) ? path : resolve(projectRoot, path);
}

export function readLocalArtifactBytes(
  sourceRoot: string,
  artifact: string,
): Buffer {
  if (artifact.includes("://") || artifact.startsWith("file:")) {
    throw PrayError.integrity(
      `local and git catalog artifacts must be relative paths under the distribution root, not URLs: ${artifact}`,
    );
  }
  rejectAbsoluteArtifactPath(artifact);
  const path = resolveDistributionPath(sourceRoot, artifact);
  materializeGitCatalogFile(sourceRoot, artifact);
  if (!existsSync(path)) {
    throw PrayError.resolution(`package artifact missing at ${path}`);
  }
  return readFileSync(path);
}
