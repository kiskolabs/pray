import { normalizeVersionConstraint } from "../constraint.js";
import type { SourceKind } from "../domain/types.js";
import { PrayError } from "../errors.js";
import {
  hostManagerKeywords,
  isHostSourceKind,
  validateHostPackageName,
  validateHostSubdir,
} from "../host-source-kinds.js";
import {
  keywordArray,
  keywordValue,
  parseCall,
  requirePositionalString,
  stringFromLiteral,
  stringFromValue,
} from "../literal/call-parser.js";
import { parseLiteral } from "../literal/parser.js";
import {
  literalAsBool,
  literalAsInteger,
  literalAsString,
} from "../literal/types.js";
import {
  DEPRECATED_OUTPUT,
  DEPRECATED_SKILLS,
  noteDeprecatedKeyword,
} from "./deprecation.js";
import type {
  ExportRole,
  Manifest,
  ManifestLocal,
  ManifestPackage,
  ManifestSource,
  ManifestTarget,
} from "./types.js";

const PARSE_CONTEXT = "manifest";

export function parseSource(rest: string): ManifestSource {
  const { values, keywords } = parseCall(rest);
  if (values.length === 0) {
    throw PrayError.parse(PARSE_CONTEXT, "source requires a name");
  }
  const hostKeyword = hostManagerKeywords().find((keyword) =>
    keywords.has(keyword),
  );
  if (
    values.length < 2 &&
    !keywords.has("path") &&
    !keywords.has("git") &&
    !hostKeyword
  ) {
    throw PrayError.parse(
      PARSE_CONTEXT,
      "source requires a name and url, path:, git:, or a host package keyword",
    );
  }
  const name = requirePositionalString(values, 0, PARSE_CONTEXT);
  let kind: SourceKind;
  let url: string;
  if (hostKeyword) {
    if (values.length > 1 || keywords.has("path") || keywords.has("git")) {
      throw PrayError.parse(
        PARSE_CONTEXT,
        `${hostKeyword}: cannot combine with a URL, path:, or git:`,
      );
    }
    const others = hostManagerKeywords().filter(
      (keyword) => keyword !== hostKeyword && keywords.has(keyword),
    );
    if (others.length > 0) {
      throw PrayError.parse(
        PARSE_CONTEXT,
        "source accepts only one host package keyword",
      );
    }
    kind = hostKeyword;
    const value = keywordValue(keywords, hostKeyword, PARSE_CONTEXT);
    if (value.kind !== "string") {
      throw PrayError.parse(
        PARSE_CONTEXT,
        `${kind}: requires a package name string`,
      );
    }
    url = value.value;
    validateHostPackageName(kind, url);
  } else if (keywords.has("path")) {
    kind = "path";
    url = stringFromValue(
      keywordValue(keywords, "path", PARSE_CONTEXT),
      PARSE_CONTEXT,
    );
  } else if (keywords.has("git")) {
    url = stringFromValue(
      keywordValue(keywords, "git", PARSE_CONTEXT),
      PARSE_CONTEXT,
    );
    if (!url.startsWith("git+")) {
      url = `git+${url}`;
    }
    kind = "git";
  } else {
    url = requirePositionalString(values, 1, PARSE_CONTEXT);
    if (url.startsWith("git+")) {
      kind = "git";
    } else if (url.startsWith("pray+ssh://") || url.startsWith("ssh+pray://")) {
      kind = "pray_ssh";
    } else {
      kind = "registry";
    }
  }
  const subdirValue = keywords.get("subdir") ?? keywords.get("distribution");
  const subdir = subdirValue
    ? stringFromValue(subdirValue, PARSE_CONTEXT)
    : undefined;
  if (subdir !== undefined && isHostSourceKind(kind)) {
    validateHostSubdir(subdir);
  }
  return {
    name,
    kind,
    url,
    ...(subdir !== undefined ? { subdir } : {}),
    ...(keywords.has("rev")
      ? {
          rev: stringFromValue(
            keywordValue(keywords, "rev", PARSE_CONTEXT),
            PARSE_CONTEXT,
          ),
        }
      : {}),
    ...(keywords.has("tag")
      ? {
          tag: stringFromValue(
            keywordValue(keywords, "tag", PARSE_CONTEXT),
            PARSE_CONTEXT,
          ),
        }
      : {}),
  };
}

export function parseTargetHeader(rest: string): {
  target: ManifestTarget;
  isBlock: boolean;
} {
  const isBlock = rest.trimEnd().endsWith("do");
  const header = isBlock ? rest.trimEnd().slice(0, -2).trim() : rest.trim();
  const { values, keywords } = parseCall(header);
  const name = requirePositionalString(values, 0, PARSE_CONTEXT);
  const skills = [
    ...keywordArray(keywords, "folder"),
    ...keywordArray(keywords, "skills"),
  ];
  return {
    target: {
      name,
      outputs: keywordArray(keywords, "output"),
      skills,
      commands: keywordArray(keywords, "commands"),
      rules: keywordArray(keywords, "rules"),
      ...(keywords.has("max_bytes")
        ? {
            maxBytes: literalAsInteger(
              keywordValue(keywords, "max_bytes", PARSE_CONTEXT),
            ),
          }
        : {}),
    },
    isBlock,
  };
}

export function parseGroupHeader(rest: string): {
  groups: string[];
  isBlock: boolean;
} {
  const isBlock = rest.trimEnd().endsWith("do");
  const header = isBlock ? rest.trimEnd().slice(0, -2).trim() : rest.trim();
  const { values } = parseCall(header);
  if (values.length === 0) {
    throw PrayError.parse(PARSE_CONTEXT, "group missing name");
  }
  return {
    groups: values.map((value) => stringFromValue(value, PARSE_CONTEXT)),
    isBlock,
  };
}

export function parsePackageDecl(rest: string): ManifestPackage {
  const { values, keywords } = parseCall(rest);
  if (values.length === 0) {
    throw PrayError.parse(PARSE_CONTEXT, "agent missing name");
  }
  const name = requirePositionalString(values, 0, PARSE_CONTEXT);
  const constraint = values[1]
    ? normalizeVersionConstraint(stringFromValue(values[1], PARSE_CONTEXT))
    : "*";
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

export function parseLocalDecl(rest: string): ManifestLocal {
  const { values, keywords } = parseCall(rest);
  return {
    path: requirePositionalString(values, 0, PARSE_CONTEXT),
    position: keywords.has("position")
      ? (stringFromValue(
          keywordValue(keywords, "position", PARSE_CONTEXT),
          PARSE_CONTEXT,
        ) as ManifestLocal["position"])
      : "after",
    optional: keywords.has("optional")
      ? (literalAsBool(keywordValue(keywords, "optional", PARSE_CONTEXT)) ??
        false)
      : false,
  };
}

export { parseRenderPolicy } from "./parse-render-policy.js";

export function applyTargetStatement(
  manifest: Manifest,
  target: ManifestTarget,
  statement: string,
): void {
  if (statement.startsWith("output ")) {
    manifest.deprecatedKeywords = noteDeprecatedKeyword(
      manifest.deprecatedKeywords,
      DEPRECATED_OUTPUT,
    );
    target.outputs.push(
      stringFromLiteral(statement.slice("output ".length), PARSE_CONTEXT),
    );
    return;
  }
  if (statement.startsWith("folder ") || statement.startsWith("skills ")) {
    if (statement.startsWith("skills ")) {
      manifest.deprecatedKeywords = noteDeprecatedKeyword(
        manifest.deprecatedKeywords,
        DEPRECATED_SKILLS,
      );
    }
    const rest = statement.startsWith("folder ")
      ? statement.slice("folder ".length)
      : statement.slice("skills ".length);
    target.skills.push(stringFromLiteral(rest, PARSE_CONTEXT));
    return;
  }
  if (statement.startsWith("commands ")) {
    target.commands.push(
      stringFromLiteral(statement.slice("commands ".length), PARSE_CONTEXT),
    );
    return;
  }
  if (statement.startsWith("rules ")) {
    target.rules.push(
      stringFromLiteral(statement.slice("rules ".length), PARSE_CONTEXT),
    );
    return;
  }
  if (statement.startsWith("max_bytes ")) {
    const value = parseLiteral(statement.slice("max_bytes ".length).trim());
    target.maxBytes = literalAsInteger(value);
    return;
  }
  throw PrayError.parse(
    PARSE_CONTEXT,
    `unrecognized target statement: ${statement}`,
  );
}
