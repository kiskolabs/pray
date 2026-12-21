import { PrayError } from "../errors.js";
import { parseCall, stringFromValue } from "../literal/call-parser.js";
import { StatementReader } from "../literal/statements.js";
import { readLocal, readPrayer } from "./binds.js";
import {
  bindLocalEntry,
  destinationHeaderKeyword,
  newDestinationTarget,
  packageRoles,
  roleForDestination,
  targetMode,
  upsertLocal,
} from "./destination.js";
import {
  ParserIndexes,
  tryApplyFileBlockPray,
  tryApplyLocalPray,
} from "./local-pray.js";
import { parseLocalDecl, parsePackageDecl } from "./parse-statements.js";
import type { DestinationMode, Manifest, ManifestPackage } from "./types.js";

const PARSE_CONTEXT = "manifest";
export class DestinationParser {
  protected readonly reader: StatementReader;
  protected readonly groupStack: string[][] = [];
  protected readonly indexes = new ParserIndexes();

  constructor(lines: string[]) {
    this.reader = new StatementReader(lines);
  }

  protected parseDestinationBlock(
    manifest: Manifest,
    rest: string,
    mode: DestinationMode,
  ): void {
    if (!rest.trimEnd().endsWith("do")) {
      throw PrayError.parse(
        PARSE_CONTEXT,
        `${mode === "compose" ? "compose" : "tree"} must use a block`,
      );
    }
    const header = rest.trimEnd().slice(0, -2).trim();
    const { values, keywords } = parseCall(header);
    const path = values[0]
      ? stringFromValue(values[0], PARSE_CONTEXT)
      : undefined;
    if (path === undefined) {
      throw PrayError.parse(PARSE_CONTEXT, "destination missing path");
    }
    const target = newDestinationTarget(mode, path);
    target.header = destinationHeaderKeyword(mode, keywords);
    manifest.targets.push(target);
    const index = manifest.targets.length - 1;
    while (true) {
      const statement = this.reader.nextStatement();
      if (statement === undefined) {
        throw PrayError.parse(
          PARSE_CONTEXT,
          "missing 'end' for destination block",
        );
      }
      if (statement === "end") {
        return;
      }
      const prefixes = ["pray ", "use ", "include ", "agent ", "package "];
      const prayPrefix = prefixes.find((prefix) =>
        statement.startsWith(prefix),
      );
      if (prayPrefix) {
        this.applyPrayStatement(
          manifest,
          statement.slice(prayPrefix.length),
          index,
        );
        continue;
      }
      if (mode === "compose" && statement.startsWith("local ")) {
        const local = parseLocalDecl(statement.slice("local ".length));
        local.bound = true;
        bindLocalEntry(manifest.targets[index]!, local.path);
        upsertLocal(manifest, local);
        continue;
      }
      throw PrayError.parse(
        PARSE_CONTEXT,
        `unsupported statement inside destination block: ${statement}`,
      );
    }
  }

  protected parseFileBlock(manifest: Manifest, rest: string): void {
    const isBlock = rest.trimEnd().endsWith("do");
    if (!isBlock) {
      throw PrayError.parse(
        PARSE_CONTEXT,
        'file must use a block (or use pray ..., file: "path")',
      );
    }
    const header = rest.trimEnd().slice(0, -2).trim();
    const { values } = parseCall(header);
    const filePath = values[0]
      ? stringFromValue(values[0], PARSE_CONTEXT)
      : undefined;
    if (filePath === undefined) {
      throw PrayError.parse(PARSE_CONTEXT, "file block missing path");
    }
    let sawPackage = false;
    while (true) {
      const statement = this.reader.nextStatement();
      if (statement === undefined) {
        throw PrayError.parse(PARSE_CONTEXT, "missing 'end' for file block");
      }
      if (statement === "end") {
        if (!sawPackage) {
          throw PrayError.parse(
            PARSE_CONTEXT,
            "file block requires a pray package",
          );
        }
        return;
      }
      const prefixes = ["pray ", "use ", "include ", "agent ", "package "];
      const prayPrefix = prefixes.find((prefix) =>
        statement.startsWith(prefix),
      );
      if (prayPrefix) {
        const prayRest = statement.slice(prayPrefix.length).replace(/ do$/, "");
        if (tryApplyFileBlockPray(manifest, prayRest, filePath)) {
          sawPackage = true;
          continue;
        }
        const packageEntry = this.parsePackageWithGroups(prayRest);
        if (statement.endsWith(" do"))
          readPrayer(this.reader, manifest, packageEntry.name);
        if (packageEntry.file) {
          throw PrayError.parse(
            PARSE_CONTEXT,
            "file: keyword is invalid inside a file block",
          );
        }
        packageEntry.file = filePath;
        packageEntry.bound = true;
        const roles = packageRoles(packageEntry);
        if (!roles.includes("file")) {
          roles.push("file");
        }
        packageEntry.roles = roles;
        this.indexes.upsertPackage(manifest, packageEntry);
        sawPackage = true;
        continue;
      }
      throw PrayError.parse(
        PARSE_CONTEXT,
        `unsupported statement inside file block: ${statement}`,
      );
    }
  }

  protected applyPrayStatement(
    manifest: Manifest,
    rest: string,
    destinationIndex: number | undefined,
  ): void {
    const block = rest.endsWith(" do");
    rest = rest.replace(/ do$/, "");
    const { values, keywords } = parseCall(rest);
    if (values.length === 0) {
      throw PrayError.parse(PARSE_CONTEXT, "pray missing package or path");
    }
    const first = stringFromValue(values[0]!, PARSE_CONTEXT);
    const fileDest = keywords.has("file")
      ? stringFromValue(keywords.get("file")!, PARSE_CONTEXT)
      : undefined;
    const otherPackageSignal =
      values.length > 1 ||
      [
        "source",
        "export",
        "exports",
        "optional",
        "path",
        "git",
        "tag",
        "rev",
        "tarball",
        "oci",
        "targets",
        "features",
        "only",
        "except",
      ].some((key) => keywords.has(key));
    if (
      tryApplyLocalPray(
        manifest,
        first,
        fileDest,
        otherPackageSignal,
        destinationIndex,
      )
    ) {
      if (block) readLocal(this.reader, manifest, first, destinationIndex);
      return;
    }
    if (block) readPrayer(this.reader, manifest, first);
    const packageEntry: ManifestPackage = this.parsePackageWithGroups(rest);
    if (packageEntry.file) {
      if (destinationIndex !== undefined) {
        throw PrayError.parse(
          PARSE_CONTEXT,
          "file: is mutually exclusive with compose/tree nesting",
        );
      }
      packageEntry.bound = true;
      const roles = packageRoles(packageEntry);
      if (!roles.includes("file")) {
        roles.push("file");
      }
      packageEntry.roles = roles;
    }
    if (destinationIndex !== undefined) {
      const target = manifest.targets[destinationIndex]!;
      const mode = targetMode(target);
      packageEntry.bound = true;
      const role = roleForDestination(mode);
      if (role) {
        const roles = packageRoles(packageEntry);
        if (!roles.includes(role)) {
          roles.push(role);
        }
        packageEntry.roles = roles;
      }
      this.indexes.bindPackage(target, packageEntry.name);
    }
    this.indexes.upsertPackage(manifest, packageEntry);
  }

  protected parsePackageWithGroups(rest: string): ManifestPackage {
    const packageEntry = parsePackageDecl(rest);
    packageEntry.groups = [
      ...(this.groupStack[this.groupStack.length - 1] ?? []),
    ];
    return packageEntry;
  }
}
