import { normalizeVersionConstraint } from "../constraint.js";
import { PrayError } from "../errors.js";
import {
  keywordArray,
  keywordValue,
  type ParsedCall,
  parseCall,
  requirePositionalString,
  stringFromValue,
} from "../literal/call-parser.js";
import {
  type LiteralValue,
  literalAsBool,
  literalAsString,
} from "../literal/types.js";
import type { ExportRole, ManifestPackage } from "./types.js";

const PARSE_CONTEXT = "manifest";
function filterPaths(keywords: Map<string, LiteralValue>, key: string) {
  const value = keywords.get(key);
  if (!value) return undefined;
  const paths = keywordArray(keywords, key);
  if (
    value.kind !== "array" ||
    paths.length === 0 ||
    paths.length !== value.value.length ||
    paths.includes("")
  )
    throw PrayError.parse(
      PARSE_CONTEXT,
      key + " requires a nonempty array of paths",
    );
  return paths;
}
export function parsePackageDecl(rest: string | ParsedCall): ManifestPackage {
  const { values, keywords } =
    typeof rest === "string" ? parseCall(rest) : rest;
  if (values.length === 0) {
    throw PrayError.parse(PARSE_CONTEXT, "agent missing name");
  }
  const name = requirePositionalString(values, 0, PARSE_CONTEXT);
  let constraint = values[1]
    ? normalizeVersionConstraint(stringFromValue(values[1], PARSE_CONTEXT))
    : "*";
  const prerelease = keywords.get("prerelease");
  if (prerelease && literalAsBool(prerelease))
    constraint = constraint.replace(
      /^(~>\s*\d+\.\d+)\.([a-zA-Z][a-zA-Z0-9-]*)$/,
      "$1-$2",
    );
  const exports = keywordArray(keywords, "exports");
  if (keywords.has("export")) {
    const single = literalAsString(
      keywordValue(keywords, "export", PARSE_CONTEXT),
    );
    if (single && !exports.includes(single)) {
      exports.push(single);
    }
  }
  const file = keywords.has("file")
    ? literalAsString(keywordValue(keywords, "file", PARSE_CONTEXT))
    : undefined;
  const roles: ExportRole[] = file ? ["file"] : [];
  return {
    name,
    constraint,
    source: keywords.has("source")
      ? stringFromValue(
          keywordValue(keywords, "source", PARSE_CONTEXT),
          PARSE_CONTEXT,
        )
      : undefined,
    exports,
    targets: keywordArray(keywords, "targets"),
    only: filterPaths(keywords, "only"),
    except: filterPaths(keywords, "except"),
    features: keywordArray(keywords, "features"),
    groups: [],
    optional: keywords.has("optional")
      ? (literalAsBool(keywordValue(keywords, "optional", PARSE_CONTEXT)) ??
        false)
      : false,
    path: keywords.has("path")
      ? stringFromValue(
          keywordValue(keywords, "path", PARSE_CONTEXT),
          PARSE_CONTEXT,
        )
      : undefined,
    git: keywords.has("git")
      ? stringFromValue(
          keywordValue(keywords, "git", PARSE_CONTEXT),
          PARSE_CONTEXT,
        )
      : undefined,
    tag: keywords.has("tag")
      ? stringFromValue(
          keywordValue(keywords, "tag", PARSE_CONTEXT),
          PARSE_CONTEXT,
        )
      : undefined,
    rev: keywords.has("rev")
      ? stringFromValue(
          keywordValue(keywords, "rev", PARSE_CONTEXT),
          PARSE_CONTEXT,
        )
      : undefined,
    tarball: keywords.has("tarball")
      ? stringFromValue(
          keywordValue(keywords, "tarball", PARSE_CONTEXT),
          PARSE_CONTEXT,
        )
      : undefined,
    oci: keywords.has("oci")
      ? stringFromValue(
          keywordValue(keywords, "oci", PARSE_CONTEXT),
          PARSE_CONTEXT,
        )
      : undefined,
    file,
    roles,
    bound: false,
  };
}
