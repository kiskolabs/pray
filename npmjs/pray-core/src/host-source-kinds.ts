import { PrayError } from "./errors.js";

export const DEFAULT_HOST_PRAYERS_SUBDIR = "prayers";

export const HOST_SOURCE_KINDS = [
  "gem",
  "npm",
  "crate",
  "hex",
  "pypi",
] as const;

export interface HostPackageLocation {
  installRoot: string;
  version?: string;
}

export type HostSourceKind = (typeof HOST_SOURCE_KINDS)[number];

export function isHostSourceKind(kind: string): kind is HostSourceKind {
  return (HOST_SOURCE_KINDS as readonly string[]).includes(kind);
}

export function hostManagerKeywords(): readonly HostSourceKind[] {
  return HOST_SOURCE_KINDS;
}

export function validateHostPackageName(kind: string, name: string): void {
  const pattern =
    kind === "npm" && name.startsWith("@")
      ? /^@[a-z\d_][\w.-]*\/[a-z\d_][\w.-]*$/i
      : /^[a-z\d_][\w.-]*$/i;
  if (
    name.trim() !== name ||
    !pattern.test(name) ||
    name.includes("./") ||
    name.endsWith(".")
  ) {
    throw PrayError.parse("manifest", `${kind}: invalid package name`);
  }
}

export function isHostRelativePath(path: string): boolean {
  return (
    !!path.trim() &&
    !path.startsWith("/") &&
    !/[\\:"<>|?*]/.test(path) &&
    !Array.from(path).some((character) => character.charCodeAt(0) < 32) &&
    !path.split("/").some((part) => part !== "." && /[. ]$/.test(part))
  );
}

export function validateHostSubdir(subdir: string): void {
  if (!isHostRelativePath(subdir)) {
    throw PrayError.parse(
      "manifest",
      "subdir must be a portable relative path",
    );
  }
}
