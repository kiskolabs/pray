import { isUtf8 } from "node:buffer";
import { readdirSync } from "node:fs";
import { PrayError } from "../errors.js";
import type { ResolvedPackage } from "../resolve/types.js";
import { validateRegistryCacheIdentity } from "../sync/path-safety.js";
import { uriHasUserInfo } from "./related.js";
import { requireReleaseVersion } from "./version.js";

function license(name: string): boolean {
  return (
    name === "LICENSE" ||
    (name.startsWith("LICENSE-") &&
      !/[/\\]/u.test(name) &&
      /[^\p{White_Space}]/u.test(name.slice(8)))
  );
}

export function licenseDocument(name: string): boolean {
  return name === "NOTICE" || license(name);
}

export function invalidDocument(
  files: Map<string, Buffer>,
): string | undefined {
  for (const [name, bytes] of files) {
    if (!licenseDocument(name)) continue;
    if (!isUtf8(bytes) || bytes.includes(0)) return name;
    // A printable ASCII first byte proves the text is nonblank without decoding it.
    const first = bytes[0] ?? 0;
    if (first > 32 && first < 127) continue;
    if (blank(bytes.toString("utf8"))) return name;
  }
  return undefined;
}

export type ReleaseMode = "standard" | "metadata" | "strict";

export function releaseMode(args: string[]): ReleaseMode {
  const strict = args.includes("--strict");
  if (args.includes("--metadata-only")) {
    if (strict)
      throw PrayError.usage("--strict cannot be combined with --metadata-only");
    return "metadata";
  }
  return strict ? "strict" : "standard";
}

function blank(value?: string): boolean {
  return !value || !/[^\p{White_Space}]/u.test(value);
}

export function checkReleaseLicense(
  entry: ResolvedPackage,
  mode: ReleaseMode,
  publish = false,
): void {
  const { spec } = entry;
  requireReleaseVersion(spec);
  if (publish)
    validateRegistryCacheIdentity(entry.declaration.name, spec.version);
  const required = publish || mode === "strict";
  const fail = (reason: string) => {
    throw PrayError.manifest(spec.name + ": " + reason);
  };
  if (
    (required || mode === "metadata" || spec.license !== undefined) &&
    blank(spec.license)
  )
    fail("set spec.license to the package license identifier");
  if (
    spec.license !== undefined &&
    mode !== "metadata" &&
    !spec.files.some(license)
  )
    fail("list LICENSE or LICENSE-* in spec.files");
  if (required && spec.authors.every(blank) && blank(spec.copyright))
    fail("declare spec.authors or spec.copyright");
  const converted =
    spec.upstream ||
    spec.gitUpstream ||
    spec.upstreamUri !== undefined ||
    spec.upstreamLicense !== undefined ||
    spec.modified !== undefined;
  if (required && converted && blank(spec.sourceCodeUri))
    fail("set spec.source_code_uri for a conversion or fork");
  for (const [field, uri] of Object.entries({
    source_code_uri: spec.sourceCodeUri,
    upstream_uri: spec.upstreamUri,
    homepage: spec.homepage,
    changelog_uri: spec.changelogUri,
  })) {
    if (
      uri !== undefined &&
      (!/^[A-Za-z][A-Za-z0-9+.-]*:[^\p{White_Space}\p{Cc}]+$/u.test(uri) ||
        uriHasUserInfo(uri))
    )
      fail("use an absolute URI without credentials for spec." + field);
  }
  if (
    spec.notice !== undefined &&
    (spec.notice !== "NOTICE" || !spec.files.includes(spec.notice))
  )
    fail("spec.notice must point to NOTICE listed in spec.files");
  if (entry.invalidDocument)
    fail(entry.invalidDocument + " must contain nonempty UTF-8 text");
  if (mode === "strict") {
    for (const name of readdirSync(entry.root)) {
      if (licenseDocument(name) && !spec.files.includes(name))
        fail("list " + name + " in spec.files");
    }
  }
}
