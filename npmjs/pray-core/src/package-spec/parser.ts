import { PrayError } from "../errors.js";
import { type Definitions, data, validateInputs } from "../inputs.js";
import { stringFromLiteral } from "../literal/call-parser.js";
import { prepareParserLines } from "../literal/lines.js";
import { parseLiteralMap } from "../literal/parser.js";
import { StatementReader } from "../literal/statements.js";
import {
  arrayOfStrings,
  parseDependency,
  parseExports,
  parseSkills,
  parseStringMap,
  parseTemplates,
  parseUpstream,
} from "./parse-maps.js";
import { canonicalPackageSpec, type PackageSpec } from "./types.js";
import { validateRelativePaths } from "./validate-paths.js";

const PARSE_CONTEXT = "prayspec";

/** Parse prayspec text into a {@link PackageSpec}. */
export function parsePackageSpecText(text: string): PackageSpec {
  const parser = new BlockParser(prepareParserLines(text));
  return parser.parseRoot();
}

import { findTopLevel, splitTopLevel } from "../literal/split.js";
import { parseGitUpstream } from "./git-upstream.js";

class BlockParser {
  private readonly reader: StatementReader;

  constructor(lines: string[]) {
    this.reader = new StatementReader(lines);
  }

  parseRoot(): PackageSpec {
    const start = this.reader.nextStatement();
    if (!start?.startsWith("Package::Specification.new")) {
      throw PrayError.parse(
        PARSE_CONTEXT,
        "expected Package::Specification.new",
      );
    }

    const spec: PackageSpec = {
      name: "",
      version: "",
      authors: [],
      maintainers: [],
      files: [],
      exports: new Map(),
      skills: new Map(),
      templates: new Map(),
      adapters: new Map(),
      targets: [],
      related: [],
      dependencies: [],
      metadata: new Map(),
    };

    while (true) {
      const statement = this.reader.nextStatement();
      if (statement === undefined) {
        throw PrayError.parse(PARSE_CONTEXT, "missing 'end'");
      }
      if (statement === "end") {
        const packageSpec = canonicalPackageSpec(spec);
        validateRelativePaths(packageSpec);
        validateInputs(packageSpec);
        return packageSpec;
      }
      this.applyStatement(spec, statement);
    }
  }

  private applyStatement(spec: PackageSpec, statement: string): void {
    if (statement.startsWith("spec.add_dependency ")) {
      spec.dependencies.push(
        parseDependency(statement.slice("spec.add_dependency ".length), false),
      );
      return;
    }
    if (statement.startsWith("spec.add_optional_dependency ")) {
      spec.dependencies.push(
        parseDependency(
          statement.slice("spec.add_optional_dependency ".length),
          true,
        ),
      );
      return;
    }
    if (statement.startsWith("spec.upstream ")) {
      if (spec.upstream || spec.gitUpstream) {
        throw PrayError.parse(
          PARSE_CONTEXT,
          "upstream may only be declared once",
        );
      }
      const rest = statement.slice("spec.upstream ".length);
      const parts = splitTopLevel(rest, ",");
      if (parts.some((part) => findTopLevel(part, ":") !== undefined)) {
        spec.gitUpstream = parseGitUpstream(parts);
      } else {
        spec.upstream = parseUpstream(rest);
      }
      return;
    }
    if (statement.startsWith("spec.")) {
      const rest = statement.slice("spec.".length);
      const separator = rest.indexOf(" = ");
      if (separator === -1) {
        throw PrayError.parse(
          PARSE_CONTEXT,
          `unrecognized statement: ${statement}`,
        );
      }
      const field = rest.slice(0, separator).trim();
      const value = rest.slice(separator + 3).trim();
      this.applyAssignment(spec, field, value);
      return;
    }
    throw PrayError.parse(
      PARSE_CONTEXT,
      `unrecognized statement: ${statement}`,
    );
  }

  private applyAssignment(
    spec: PackageSpec,
    field: string,
    value: string,
  ): void {
    switch (field) {
      case "name":
        spec.name = stringFromLiteral(value, PARSE_CONTEXT);
        return;
      case "version":
        spec.version = stringFromLiteral(value, PARSE_CONTEXT);
        return;
      case "summary":
        spec.summary = stringFromLiteral(value, PARSE_CONTEXT);
        return;
      case "description":
        spec.description = stringFromLiteral(value, PARSE_CONTEXT);
        return;
      case "authors":
        spec.authors = arrayOfStrings(value);
        return;
      case "maintainers":
        spec.maintainers = arrayOfStrings(value);
        return;
      case "upstream_uri":
        spec.upstreamUri = stringFromLiteral(value, PARSE_CONTEXT);
        return;
      case "upstream_license":
        spec.upstreamLicense = stringFromLiteral(value, PARSE_CONTEXT);
        return;
      case "copyright":
        spec.copyright = stringFromLiteral(value, PARSE_CONTEXT);
        return;
      case "modified":
        spec.modified = stringFromLiteral(value, PARSE_CONTEXT);
        return;
      case "notice":
        spec.notice = stringFromLiteral(value, PARSE_CONTEXT);
        return;
      case "license":
        spec.license = stringFromLiteral(value, PARSE_CONTEXT);
        return;
      case "homepage":
        spec.homepage = stringFromLiteral(value, PARSE_CONTEXT);
        return;
      case "source_code_uri":
        spec.sourceCodeUri = stringFromLiteral(value, PARSE_CONTEXT);
        return;
      case "changelog_uri":
        spec.changelogUri = stringFromLiteral(value, PARSE_CONTEXT);
        return;
      case "prayfile_version":
      case "pray_version":
        spec.prayfileVersion = stringFromLiteral(value, PARSE_CONTEXT);
        return;
      case "files":
        spec.files = arrayOfStrings(value);
        return;
      case "targets":
        spec.targets = arrayOfStrings(value);
        return;
      case "related":
        spec.related = arrayOfStrings(value);
        return;
      case "types":
      case "inputs":
        if (spec[field])
          throw PrayError.parse("prayspec", "duplicate " + field);
        spec[field] = data({
          kind: "map",
          value: parseLiteralMap(value),
        }) as Definitions;
        return;
      case "exports":
        spec.exports = parseExports(value);
        return;
      case "skills":
        spec.skills = parseSkills(value);
        return;
      case "templates":
        spec.templates = parseTemplates(value);
        return;
      case "adapters":
        spec.adapters = parseStringMap(value);
        return;
      case "metadata":
        spec.metadata = parseLiteralMap(value);
        return;
      default:
        throw PrayError.parse(
          PARSE_CONTEXT,
          `unsupported assignment: ${field}`,
        );
    }
  }
}
