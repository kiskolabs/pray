import { PrayError } from "../errors.js";
import { stringFromLiteral } from "../literal/call-parser.js";
import { prepareParserLines } from "../literal/lines.js";
import { policy, readBinds } from "./binds.js";
import {
  DEPRECATED_AGENT,
  DEPRECATED_OUTPUT,
  DEPRECATED_SKILLS,
  DEPRECATED_TARGET,
  noteDeprecatedKeyword,
} from "./deprecation.js";
import { upsertLocal } from "./destination.js";
import { DestinationParser } from "./destination-parser.js";
import { applyPublishOrUnrecognized } from "./parse-publish.js";
import {
  applyTargetStatement,
  parseGroupHeader,
  parseLocalDecl,
  parseRenderPolicy,
  parseSource,
  parseTargetHeader,
} from "./parse-statements.js";
import { defaultRenderPolicy, type Manifest } from "./types.js";

const PARSE_CONTEXT = "manifest";

export function parseManifestText(text: string): Manifest {
  const parser = new BlockParser(prepareParserLines(text));
  return parser.parse();
}

class BlockParser extends DestinationParser {
  parse(): Manifest {
    const manifest: Manifest = {
      prayfileVersion: "",
      sources: [],
      targets: [],
      packages: [],
      local: [],
      publishRemotes: [],
      symbols: {},
      render: defaultRenderPolicy(),
    };

    while (true) {
      const statement = this.reader.nextStatement();
      if (statement === undefined) {
        break;
      }
      if (statement === "end") {
        throw PrayError.parse(PARSE_CONTEXT, "unexpected 'end'");
      }
      this.applyStatement(manifest, statement, false);
    }

    if (manifest.prayfileVersion.length === 0) {
      throw PrayError.manifest("missing prayfile version");
    }

    return manifest;
  }

  private applyStatement(
    manifest: Manifest,
    statement: string,
    allowTarget: boolean,
  ): void {
    if (statement.startsWith("prayfile ")) {
      manifest.prayfileVersion = stringFromLiteral(
        statement.slice("prayfile ".length),
        PARSE_CONTEXT,
      );
      return;
    }
    if (statement.startsWith("source ")) {
      manifest.sources.push(parseSource(statement.slice("source ".length)));
      return;
    }
    if (statement.startsWith("target ")) {
      if (!allowTarget && !statement.endsWith(" do")) {
        throw PrayError.parse(PARSE_CONTEXT, "target must use a block");
      }
      manifest.deprecatedKeywords = noteDeprecatedKeyword(
        manifest.deprecatedKeywords,
        DEPRECATED_TARGET,
      );
      const { target, isBlock } = parseTargetHeader(
        statement.slice("target ".length),
      );
      manifest.targets.push(target);
      if (isBlock) {
        const index = manifest.targets.length - 1;
        this.parseTargetBlock(manifest, index);
      }
      return;
    }
    if (statement.startsWith("group ")) {
      const { groups, isBlock } = parseGroupHeader(
        statement.slice("group ".length),
      );
      if (!isBlock) {
        throw PrayError.parse(PARSE_CONTEXT, "group must use a block");
      }
      if (this.groupStack.length > 0) {
        throw PrayError.parse(
          PARSE_CONTEXT,
          "nested group blocks are not supported",
        );
      }
      this.groupStack.push(groups);
      this.parseGroupBlock(manifest);
      this.groupStack.pop();
      return;
    }
    if (statement.startsWith("agent ")) {
      manifest.deprecatedKeywords = noteDeprecatedKeyword(
        manifest.deprecatedKeywords,
        DEPRECATED_AGENT,
      );
      this.indexes.upsertPackage(
        manifest,
        this.parsePackageWithGroups(statement.slice("agent ".length)),
      );
      return;
    }
    if (statement.startsWith("package ")) {
      this.indexes.upsertPackage(
        manifest,
        this.parsePackageWithGroups(statement.slice("package ".length)),
      );
      return;
    }
    if (statement.startsWith("symbols ")) {
      policy(manifest, statement.slice(8));
      return;
    }
    if (statement === "pray do" || statement === "template do") {
      readBinds(this.reader, manifest.symbols);
      return;
    }
    for (const prefix of ["pray ", "use ", "include "]) {
      if (statement.startsWith(prefix)) {
        this.applyPrayStatement(
          manifest,
          statement.slice(prefix.length),
          undefined,
        );
        return;
      }
    }
    if (statement.startsWith("compose ") || statement.startsWith("output ")) {
      if (statement.startsWith("output ")) {
        if (!statement.endsWith(" do")) {
          throw PrayError.parse(
            PARSE_CONTEXT,
            'top-level output must use a compose block (output "path" do ... end)',
          );
        }
        manifest.deprecatedKeywords = noteDeprecatedKeyword(
          manifest.deprecatedKeywords,
          DEPRECATED_OUTPUT,
        );
      }
      const rest = statement.startsWith("compose ")
        ? statement.slice("compose ".length)
        : statement.slice("output ".length);
      this.parseDestinationBlock(manifest, rest, "compose");
      return;
    }
    if (
      statement.startsWith("tree ") ||
      statement.startsWith("folder ") ||
      statement.startsWith("skills ")
    ) {
      const isFolderOrSkills =
        statement.startsWith("folder ") || statement.startsWith("skills ");
      if (isFolderOrSkills && !statement.endsWith(" do")) {
        throw PrayError.parse(
          PARSE_CONTEXT,
          "top-level folder/skills must use a tree block",
        );
      }
      const rest = statement.startsWith("tree ")
        ? statement.slice("tree ".length)
        : statement.startsWith("folder ")
          ? statement.slice("folder ".length)
          : statement.slice("skills ".length);
      if (statement.startsWith("skills ")) {
        manifest.deprecatedKeywords = noteDeprecatedKeyword(
          manifest.deprecatedKeywords,
          DEPRECATED_SKILLS,
        );
      }
      this.parseDestinationBlock(manifest, rest, "tree");
      return;
    }
    if (statement.startsWith("file ")) {
      this.parseFileBlock(manifest, statement.slice("file ".length));
      return;
    }
    if (statement.startsWith("local ")) {
      const local = parseLocalDecl(statement.slice("local ".length));
      local.bound = false;
      upsertLocal(manifest, local);
      return;
    }
    if (statement.startsWith("render ")) {
      manifest.render = parseRenderPolicy(statement.slice("render ".length));
      return;
    }
    applyPublishOrUnrecognized(this.reader, manifest, statement);
  }

  private parseGroupBlock(manifest: Manifest): void {
    while (true) {
      const statement = this.reader.nextStatement();
      if (statement === undefined) {
        throw PrayError.parse(PARSE_CONTEXT, "missing 'end' for group block");
      }
      if (statement === "end") {
        return;
      }
      if (statement.startsWith("agent ")) {
        manifest.deprecatedKeywords = noteDeprecatedKeyword(
          manifest.deprecatedKeywords,
          DEPRECATED_AGENT,
        );
        this.indexes.upsertPackage(
          manifest,
          this.parsePackageWithGroups(statement.slice("agent ".length)),
        );
        continue;
      }
      const prefix = ["package ", "pray ", "use "].find((candidate) =>
        statement.startsWith(candidate),
      );
      if (prefix) {
        this.applyPrayStatement(
          manifest,
          statement.slice(prefix.length),
          undefined,
        );
        continue;
      }
      throw PrayError.parse(
        PARSE_CONTEXT,
        `group blocks only support agent, package, or pray declarations: ${statement}`,
      );
    }
  }

  private parseTargetBlock(manifest: Manifest, targetIndex: number): void {
    while (true) {
      const statement = this.reader.nextStatement();
      if (statement === undefined) {
        throw PrayError.parse(PARSE_CONTEXT, "missing 'end' for target block");
      }
      if (statement === "end") {
        return;
      }
      const target = manifest.targets[targetIndex];
      if (!target) {
        throw PrayError.manifest("target index out of range");
      }
      applyTargetStatement(manifest, target, statement);
    }
  }
}
