import { relative, resolve } from "node:path";
import { activeInvocationContext } from "../project-context/runtime.js";

export function relativeLockfilePath(
  projectRoot: string,
  targetPath: string,
): string {
  const absolute = resolve(projectRoot, targetPath);
  const normalizedRoot = lexicalNormalizePath(resolve(projectRoot));
  const normalizedAbsolute = lexicalNormalizePath(absolute);
  let relativePath = normalizedAbsolute.startsWith(normalizedRoot)
    ? normalizedAbsolute.slice(normalizedRoot.length).replace(/^[/\\]/, "")
    : targetPath;
  relativePath = relativePath.replace(/\\/g, "/");
  if (relativePath === "." || relativePath.startsWith("./")) {
    return relativePath;
  }
  return `./${relativePath}`;
}

export function normalizeLockfileArtifact(
  projectRoot: string,
  artifact: string,
  packageRoot: string,
): string {
  if (!artifact.startsWith("path:")) {
    return artifact;
  }
  const pathText = artifact.slice("path:".length);
  const relative = pathText.startsWith("/")
    ? relativeLockfilePath(projectRoot, pathText)
    : relativeLockfilePath(projectRoot, packageRoot);
  return `path:${relative}`;
}

function lexicalNormalizePath(path: string): string {
  // resolve() already normalized absolute POSIX paths without backslashes.
  if (path.startsWith("/") && !path.includes("\\")) return path;
  const segments = path.split(/[/\\]/);
  const normalized: string[] = [];
  for (const segment of segments) {
    if (segment.length === 0 || segment === ".") {
      continue;
    }
    if (segment === "..") {
      normalized.pop();
      continue;
    }
    normalized.push(segment);
  }
  const prefix = path.startsWith("/") ? "/" : "";
  return `${prefix}${normalized.join("/")}`;
}

/** Project root directory containing the given Prayfile path. */
export function projectRootFromManifest(manifestPath: string): string {
  const parent = resolve(manifestPath, "..");
  return parent.length === 0 ? "." : parent;
}

/** Default Prayfile path for the working directory or active invocation. */
export function defaultManifestPath(
  workingDirectory: string = process.cwd(),
): string {
  const active = activeInvocationContext();
  if (active) {
    return active.manifestPath;
  }
  return resolve(workingDirectory, "Prayfile");
}

export function defaultProjectRoot(
  workingDirectory: string = process.cwd(),
): string {
  const active = activeInvocationContext();
  if (active) {
    return active.projectRoot;
  }
  return projectRootFromManifest(defaultManifestPath(workingDirectory));
}

/** Default `Prayfile.lock` path under the project root. */
export function defaultLockfilePath(projectRoot: string): string {
  return resolve(projectRoot, "Prayfile.lock");
}

export function relativeProjectPath(
  projectRoot: string,
  absolutePath: string,
): string {
  return relative(projectRoot, absolutePath).replace(/\\/g, "/");
}
