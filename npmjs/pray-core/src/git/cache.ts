import { resolutionSession } from "../resolve/session.js";
import { envTruthy } from "../terminal.js";
import { promptImportSigningKeys } from "../trust/prompt.js";
import { quarantineLegacyProjectGitCheckouts } from "./legacy.js";
import { materializeCatalogTree } from "./materialize.js";
import { gitSourceCacheDirectory } from "./paths.js";
import { ensureGlobalGitDb } from "./store.js";

export { gitSourceCacheDirectory } from "./paths.js";

export function ensureGitRepository(
  projectRoot: string,
  cloneUrl: string,
  refresh: boolean,
  pinnedRevision?: string,
  sparseSubdir?: string,
  offline = false,
): { cacheDirectory: string; revision: string } {
  const session =
    refresh && !offline && !pinnedRevision ? resolutionSession() : undefined;
  const key = JSON.stringify([cloneUrl]);
  const selected = session?.revisions.get(key);
  const { db, revision } = ensureGlobalGitDb(
    cloneUrl,
    selected ?? pinnedRevision,
    refresh && !selected,
    offline,
    projectRoot,
  );
  session?.revisions.set(key, revision);
  if (envTruthy("PRAY_TRUST_IMPORT")) {
    promptImportSigningKeys(cloneUrl, db, revision);
  }
  quarantineLegacyProjectGitCheckouts(projectRoot, cloneUrl);
  const cacheDirectory = gitSourceCacheDirectory(
    projectRoot,
    cloneUrl,
    sparseSubdir,
  );
  materializeCatalogTree(
    db,
    cacheDirectory,
    revision,
    sparseSubdir,
    refresh && !session?.catalogs.has(cacheDirectory),
    offline,
  );
  session?.catalogs.add(cacheDirectory);
  return { cacheDirectory, revision };
}
