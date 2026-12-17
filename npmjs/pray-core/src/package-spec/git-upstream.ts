import { validateArchiveMemberPath } from "../archive/path-safety.js";
import { PrayError } from "../errors.js";
import { parseLiteral } from "../literal/parser.js";
import { findTopLevel } from "../literal/split.js";

export interface GitUpstream {
  url: string;
  path: string;
  into: string;
  pinKind: "branch" | "tag" | "commit";
  pin: string;
}

export function gitRevision(spec: GitUpstream): string {
  if (spec.pinKind === "commit") return spec.pin;
  return `refs/${spec.pinKind === "branch" ? "heads" : "tags"}/${spec.pin}`;
}

export function parseGitUpstream(parts: string[]): GitUpstream {
  const fields = new Map<string, string>();
  for (const part of parts) {
    const colon = findTopLevel(part, ":");
    if (colon === undefined) {
      throw PrayError.parse(
        "prayspec",
        "Git upstream requires named arguments",
      );
    }
    const key = part.slice(0, colon).trim();
    const value = parseLiteral(part.slice(colon + 1).trim());
    if (value.kind !== "string" || fields.has(key)) {
      throw PrayError.parse(
        "prayspec",
        `invalid or duplicate Git upstream argument ${key}`,
      );
    }
    fields.set(key, value.value);
  }
  const url = fields.get("git");
  const path = fields.get("path");
  const into = fields.get("into");
  const [kind] = [...fields.keys()].filter(
    (key) => !["git", "path", "into"].includes(key),
  );
  const pin = kind === undefined ? undefined : fields.get(kind);
  const pinKind = kind === "rev" ? "commit" : kind;
  if (
    url === undefined ||
    path === undefined ||
    into === undefined ||
    pin === undefined ||
    fields.size !== 4 ||
    !(pinKind === "branch" || pinKind === "tag" || pinKind === "commit")
  ) {
    throw PrayError.parse(
      "prayspec",
      "Git upstream requires git, path, into, and exactly one branch, tag, commit, or rev",
    );
  }
  if (
    !/^(?:https?:\/\/|ssh:\/\/|git:\/\/|git@[^:]+:|file:\/\/\/|\/)/i.test(
      url,
    ) ||
    /\p{Cc}/u.test(url) ||
    (url.includes("::") && !url.includes("://"))
  ) {
    throw PrayError.parse(
      "prayspec",
      "Git upstream requires a Git URL or an absolute repository path",
    );
  }
  if (containsUrlCredentials(url)) {
    throw PrayError.parse(
      "prayspec",
      "Git upstream URL must omit credentials, query, and fragment",
    );
  }
  validateGitPath(path);
  validateGitPath(into);
  const spec: GitUpstream = { url, path, into, pinKind, pin };
  if (pinKind === "commit") {
    validateGitCommit(pin);
    spec.pin = pin.toLowerCase();
  } else if (!validRef(gitRevision(spec))) {
    throw PrayError.parse("prayspec", "invalid Git upstream branch or tag");
  }
  return spec;
}

function containsUrlCredentials(url: string): boolean {
  const [, scheme, location] =
    /^(https?|ssh|git):\/\/(.*)$/i.exec(url.trim()) ?? [];
  if (!scheme || location === undefined) return false;

  const authority = location.replace(/^\/+/, "").split("/", 1)[0]!;
  const separator = authority.lastIndexOf("@");
  return (
    /[?#\\]/.test(location) ||
    (separator >= 0 &&
      (scheme.toLowerCase() !== "ssh" ||
        authority.slice(0, separator).includes(":")))
  );
}

export function validateGitPath(path: string): void {
  if (
    /[\p{Cc}\\:]/u.test(path) ||
    path
      .split("/")
      .some((part) => ["", ".", "..", ".git"].includes(part.toLowerCase()))
  ) {
    throw PrayError.integrity(
      `invalid Git upstream path ${JSON.stringify(path)}`,
    );
  }
  validateArchiveMemberPath(path);
}

export function validateGitCommit(commit: string): void {
  if (
    (commit.length !== 40 && commit.length !== 64) ||
    /[^0-9a-f]/i.test(commit)
  ) {
    throw PrayError.integrity(
      "Git upstream commit must be a full Git object ID",
    );
  }
}

function validRef(reference: string): boolean {
  return (
    !/[\p{Cc} ~^:?*[\\]/u.test(reference) &&
    !reference.includes("..") &&
    !reference.includes("@{") &&
    !reference.endsWith(".") &&
    reference
      .split("/")
      .every((part) => part && !part.startsWith(".") && !part.endsWith(".lock"))
  );
}
