import { validatePublishRemotes } from "../publish/remote-validate.js";
import { sha256Prefixed } from "../sha256.js";
import { parseManifestText } from "./parser.js";
import { type Manifest, manifestToJson } from "./types.js";
import { validateManifestPaths } from "./validate.js";

/** Parse and validate Prayfile text into a {@link Manifest}. */
export function parseManifest(text: string): Manifest {
  const manifest = parseManifestText(text);
  validateManifestPaths(manifest);
  validatePublishRemotes(manifest);
  return manifest;
}

export function manifestHashInput(manifest: Manifest): string {
  return JSON.stringify(manifestToJson(manifest));
}

export function manifestHash(manifest: Manifest): string {
  return sha256Prefixed(manifestHashInput(manifest));
}
