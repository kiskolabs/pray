import { basename, normalize, sep } from "node:path";
import { PrayError } from "pray-core/errors.js";
import { readLockfile } from "pray-core/lockfile/index.js";
import type { LockedPackage } from "pray-core/lockfile/types.js";
import { validateProjectRelativePath } from "pray-core/manifest/validate.js";
import { quiet } from "pray-core/output.js";
import {
  findPrayspecFile,
  parsePackageSpec,
  recordedPackageVersion,
  treeHashForRoot,
} from "pray-core/package-spec/index.js";
import { licenseDocument } from "pray-core/package-spec/license.js";
import { redactPublishTarget } from "pray-core/publish/report.js";
import { artifactMatches } from "pray-core/registry/install.js";
import type { ResolvedProject } from "pray-core/resolve/types.js";
import {
  declaredSourceDirectory,
  readSourceFile,
} from "pray-core/source-path.js";
import { lockfilePath, projectRoot } from "../invocation.js";

export function display(value: string): string {
  return value.replace(/\p{Cc}/gu, " ");
}

function line(value: string) {
  process.stdout.write(`${display(value)}\n`);
}

export function previewLicenses(project: ResolvedProject): void {
  if (quiet()) return;
  for (const { spec } of project.packages) {
    if (spec.license !== undefined)
      line(`${spec.name} license: ${spec.license}`);
  }
}

function installedSpec(entry: LockedPackage) {
  const relative = normalize(validateProjectRelativePath(entry.path));
  const root = declaredSourceDirectory(
    projectRoot(),
    relative,
    "locked package",
  );
  const file = basename(findPrayspecFile(root));
  const bytes = readSourceFile(root, file, "prayspec");
  const spec = parsePackageSpec(
    new TextDecoder("utf-8", { fatal: true }).decode(bytes),
  );
  if (
    spec.name !== entry.name ||
    recordedPackageVersion(spec) !== entry.version
  )
    throw PrayError.integrity(
      `installed package does not match ${entry.name} ${entry.version}`,
    );
  if (treeHashForRoot(root, spec) !== entry.tree_hash)
    throw PrayError.integrity(
      `${entry.name} does not match the locked tree hash`,
    );
  if (
    /^\.pray\/(?:cache\/registry|vendor)\//u.test(
      relative.split(sep).join("/"),
    ) &&
    !artifactMatches(root, entry.artifact_hash)
  )
    throw PrayError.integrity(
      `${entry.name} does not match the locked artifact receipt`,
    );
  return spec;
}

export function reportLicenses(): void {
  const lock = readLockfile(lockfilePath());
  if (!lock.package.length) line("No locked packages.");
  for (const entry of lock.package) {
    const spec = installedSpec(entry);
    line(
      `${spec.name} ${entry.version}  ${spec.license ?? "license unspecified"}`,
    );
    for (const [label, text] of Object.entries({
      Source: spec.sourceCodeUri ?? entry.source ?? entry.path,
      Upstream: spec.upstreamUri,
      "Upstream license": spec.upstreamLicense,
      Copyright: spec.copyright,
      Modified: spec.modified,
    })) {
      if (text !== undefined) line(`  ${label}: ${redactPublishTarget(text)}`);
    }
    for (const file of spec.files) {
      if (licenseDocument(file))
        line(`  ${entry.path.replace(/\/+$/u, "")}/${file}`);
    }
  }
}
