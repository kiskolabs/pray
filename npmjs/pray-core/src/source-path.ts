import {
  closeSync,
  constants,
  fstatSync,
  lstatSync,
  openSync,
  readFileSync,
} from "node:fs";
import { dirname, join, parse, resolve } from "node:path";
import { PrayError } from "./errors.js";

export function declaredSourceDirectory(
  root: string,
  relativePath: string,
  label: string,
): string {
  rejectSourceSymlinks(root, relativePath, label);
  return resolve(root, relativePath);
}

export function rejectSourceSymlinks(
  root: string,
  relativePath: string,
  label: string,
): void {
  const pathRoot = parse(relativePath).root;
  let current = pathRoot || root;
  const pathToWalk = pathRoot
    ? relativePath.slice(pathRoot.length)
    : relativePath;
  for (const component of pathToWalk.split(/[\\/]/)) {
    if (component.length === 0 || component === ".") continue;
    current = join(current, component);
    try {
      if (lstatSync(current).isSymbolicLink()) {
        throw PrayError.integrity(
          `${label} uses a symbolic link: ${relativePath}`,
        );
      }
    } catch (error) {
      if (
        error instanceof Error &&
        "code" in error &&
        error.code === "ENOENT"
      ) {
        return;
      }
      throw error;
    }
  }
}

export function readSourceFile(
  root: string,
  relativePath: string,
  label: string,
): Buffer {
  // O_NOFOLLOW checks the leaf at open. Parents still need their own checks.
  const parent =
    constants.O_NOFOLLOW &&
    process.platform !== "win32" &&
    !relativePath.includes("\\")
      ? dirname(relativePath)
      : relativePath;
  if (parent !== ".") rejectSourceSymlinks(root, parent, label);
  try {
    return readRegularSource(join(root, relativePath), label);
  } catch (error) {
    if (error instanceof Error && "code" in error && error.code === "ELOOP") {
      throw PrayError.integrity(
        `${label} uses a symbolic link: ${relativePath}`,
      );
    }
    throw error;
  }
}

export function readRegularSource(path: string, label: string): Buffer {
  const descriptor = openSync(
    path,
    constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK,
  );
  try {
    if (!fstatSync(descriptor).isFile())
      throw PrayError.integrity(`${label} is not a regular file`);
    return readFileSync(descriptor);
  } finally {
    closeSync(descriptor);
  }
}
