import { PrayError } from "pray-core/errors.js";
import { readLockfile } from "pray-core/lockfile/index.js";
import { parseManifest, readManifestText } from "pray-core/manifest/index.js";
import { printlnStdout } from "pray-core/output.js";
import { recoverGitFork } from "pray-core/resolve/git-fork-project.js";
import { lockfilePath, manifestPath, projectRoot } from "../invocation.js";

export function runUpstream(argumentsList: string[]): void {
  const [action, name, flag, path] = argumentsList;
  if (
    action !== "recover" ||
    !name ||
    name.startsWith("-") ||
    !(
      argumentsList.length === 2 ||
      (argumentsList.length === 4 && flag === "--from" && path)
    )
  ) {
    throw PrayError.usage(
      "Usage: pray upstream recover <package> [--from PATH]",
    );
  }
  const manifest = parseManifest(readManifestText(manifestPath()));
  const lock = readLockfile(lockfilePath());
  recoverGitFork(projectRoot(), manifest, lock, name, path);
  printlnStdout(`Recovered locked Git base for ${name}`);
}
