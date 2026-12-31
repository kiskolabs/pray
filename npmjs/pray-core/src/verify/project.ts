import { existsSync } from "node:fs";
import { resolve } from "node:path";
import { PrayError } from "../errors.js";
import { normalizeLineEndings } from "../hashing.js";
import type { Lockfile, ManagedSpanRecord } from "../lockfile/types.js";
import { recordedPackageVersion } from "../package-spec/index.js";
import { readRegularBytes } from "../render/destination-io.js";
import { checkedDestination } from "../render/path-guard.js";
import { renderProject } from "../render/project.js";
import {
  reconcileRenderedContent,
  retiredSpanChecksums,
} from "../render/reconcile.js";
import type { RenderedTarget } from "../render/types.js";
import { missingLocalEmbedGuidance } from "../resolve/local.js";
import type { ResolvedProject } from "../resolve/types.js";
import { markerError, markerPositions } from "./markers.js";
import {
  formatPositionDriftMessage,
  summarizePositionDrift,
} from "./position.js";
import { pushProvisionedFindings } from "./provisioned.js";

/** Single finding from inspect, verify, or drift. */
export interface VerificationFinding {
  /** Finding kind used for filtering and formatting. */
  kind: string;
  /** Human-readable description. */
  message: string;
}

/** Collection of verification findings. */
export interface VerificationReport {
  /** Findings in report order. */
  findings: VerificationFinding[];
}

/** Collect verification findings without throwing. */
export function inspectProject(
  project: ResolvedProject,
  lockfile: Lockfile,
): VerificationReport {
  return collectVerificationReport(project, lockfile).report;
}

/** Verify destinations against the lockfile; throw on errors (or any finding when strict). */
export function verifyProject(
  project: ResolvedProject,
  lockfile: Lockfile,
  strict = false,
): VerificationReport {
  const { report, freshTargets } = collectVerificationReport(project, lockfile);
  if (strict && !report.findings.length) {
    const expected = [...freshTargets.values()].flatMap((t) => t.managedSpans);
    const key = (s: ManagedSpanRecord) => JSON.stringify([s.target, s.id]);
    const known = new Set(expected.map(key));
    const shared = new Set(
      lockfile.managed_span.map(key).filter((k) => known.has(k)),
    );
    const evidence = (spans: ManagedSpanRecord[]) =>
      JSON.stringify(
        spans
          .map((s) =>
            JSON.stringify([
              s.target,
              shared.has(key(s)) ? s.id : null,
              s.package,
              s.export,
              s.source_checksum,
              s.ideal_checksum,
            ]),
          )
          .sort(),
      );
    if (evidence(expected) !== evidence(lockfile.managed_span))
      throw PrayError.verify("managed span evidence differs from render");
  }
  if (report.findings.length === 0) {
    return report;
  }
  if (strict || report.findings.some((finding) => !isWarning(finding))) {
    throw PrayError.verify(formatVerificationReport(report));
  }
  return report;
}

/** Compare on-disk destinations to a fresh render and report renderer drift. */
export function driftProject(
  project: ResolvedProject,
  lockfile: Lockfile,
): VerificationReport {
  const { report, renderedTargets, freshTargets } = collectVerificationReport(
    project,
    lockfile,
  );
  const lockTargets = new Set(
    lockfile.target.flatMap((target) => target.outputs),
  );

  for (const [path, freshTarget] of freshTargets.entries()) {
    const onDisk = renderedTargets.get(path);
    const expected =
      onDisk !== undefined
        ? reconcileRenderedContent(
            onDisk,
            freshTarget.content,
            retiredSpanChecksums(lockfile, freshTarget),
          )
        : freshTarget.content;
    if (
      onDisk === undefined ||
      normalizeLineEndings(onDisk) !== normalizeLineEndings(expected)
    ) {
      report.findings.push({
        kind: "renderer_drift",
        message: `${path} differs from fresh render`,
      });
    }
    if (!lockTargets.has(path)) {
      report.findings.push({
        kind: "renderer_drift",
        message: `${path} is not tracked in lockfile`,
      });
    }
  }

  if (report.findings.length === 0) {
    return report;
  }
  throw PrayError.verify(formatDriftReport(report));
}

export function formatVerificationReport(report: VerificationReport): string {
  return report.findings
    .map((finding) => `${finding.kind}: ${finding.message}`)
    .join("\n");
}

function formatDriftReport(report: VerificationReport): string {
  return formatVerificationReport(report);
}

function collectVerificationReport(
  project: ResolvedProject,
  lockfile: Lockfile,
): {
  report: VerificationReport;
  renderedTargets: Map<string, string>;
  freshTargets: Map<string, RenderedTarget>;
} {
  const report: VerificationReport = { findings: [] };
  const renderedTargets = new Map<string, string>();
  const freshTargets = new Map(
    renderProject(project).map((target) => [target.path, target]),
  );

  if (project.manifestHash !== lockfile.manifest_hash) {
    report.findings.push({
      kind: "verify_error",
      message:
        "The manifest hash differs from `Prayfile.lock`. Check whether Prayfile changed or another CLI computed the hash. Run `pray plan` before `pray install`.",
    });
  }

  const lockedPackages = new Map(
    lockfile.package.map((packageEntry) => [packageEntry.name, packageEntry]),
  );
  if (lockedPackages.size !== lockfile.package.length)
    report.findings.push({
      kind: "verify_error",
      message: "duplicate package name in lockfile",
    });
  for (const packageEntry of project.packages) {
    const locked = lockedPackages.get(packageEntry.declaration.name);
    if (!locked) {
      report.findings.push({
        kind: "verify_error",
        message: `Package \`${packageEntry.declaration.name}\` is declared in Prayfile but missing from \`Prayfile.lock\`. Run \`pray install\` to update the lockfile.`,
      });
      continue;
    }
    lockedPackages.delete(packageEntry.declaration.name);
    if (
      locked.tree_hash !== packageEntry.treeHash ||
      locked.artifact_hash !== packageEntry.artifactHash
    ) {
      report.findings.push({
        kind: "package_integrity",
        message: `Package \`${packageEntry.declaration.name}\` no longer matches the locked tree hash or artifact hash. Run \`pray install\` to re-resolve packages.`,
      });
    }
    if (locked.version !== recordedPackageVersion(packageEntry.spec)) {
      report.findings.push({
        kind: "verify_error",
        message: `Package \`${packageEntry.declaration.name}\` resolved to version ${recordedPackageVersion(packageEntry.spec)} but \`Prayfile.lock\` has ${locked.version}. Run \`pray install\` to refresh the lockfile.`,
      });
    }
  }
  for (const locked of lockedPackages.values()) {
    report.findings.push({
      kind: "verify_error",
      message: `Package \`${locked.name}\` is in \`Prayfile.lock\` but not declared in Prayfile. Remove it from the lockfile with \`pray install\` or add it back to Prayfile.`,
    });
  }

  const targetSpans = new Map<string, ManagedSpanRecord[]>();
  for (const span of lockfile.managed_span) {
    const spans = targetSpans.get(span.target) ?? [];
    spans.push(span);
    targetSpans.set(span.target, spans);
  }
  for (const targetPath of freshTargets.keys()) {
    if (!targetSpans.has(targetPath)) {
      targetSpans.set(targetPath, []);
    }
  }

  for (const [targetPath, spans] of targetSpans.entries()) {
    const absolutePath = checkedDestination(project.projectRoot, targetPath);
    if (!existsSync(absolutePath)) {
      report.findings.push({
        kind: "verify_error",
        message: `Rendered file \`${targetPath}\` is missing. Run \`pray install\` to generate it.`,
      });
      continue;
    }
    const text = readRegularBytes(absolutePath, targetPath).toString("utf8");
    renderedTargets.set(targetPath, text);
    const lines = text.split(/\r?\n/);
    const markers = markerPositions(lines);
    if (!markers) {
      report.findings.push(markerError(targetPath));
      continue;
    }
    for (const span of spans) {
      const marker = markers.get(span.id);
      if (!marker) {
        report.findings.push({
          kind: "removed_prayer",
          message: `\`${targetPath}\` is missing managed marker \`${span.id}\` for \`${span.package}::${span.export}\`. Save a copy outside the project and reconcile local edits before restoring the markers.`,
        });
        continue;
      }
      if (marker.checksum !== span.ideal_checksum) {
        report.findings.push({
          kind: "custom_implementation",
          message: `\`${targetPath}\` marker \`${span.id}\` (\`${span.package}::${span.export}\`) differs from the locked content. Restore the managed block, or move the file aside to preserve your changes before regenerating it.`,
        });
      }
    }
    const fresh = freshTargets.get(targetPath);
    const summary = summarizePositionDrift(
      targetPath,
      spans,
      markers,
      lines,
      fresh?.content.split(/\r?\n/),
      project.localFiles,
    );
    if (summary) {
      report.findings.push({
        kind: "position_drift",
        message: formatPositionDriftMessage(summary),
      });
    }
    const trackedIds = new Set(spans.map((span) => span.id));
    for (const markerId of markers.keys()) {
      if (markerId !== "0" && !trackedIds.has(markerId)) {
        report.findings.push({
          kind: "orphan_marker",
          message: `\`${targetPath}\` contains marker \`${markerId}\` that is not tracked in \`Prayfile.lock\`. Inspect the block and remove it explicitly if it is no longer needed.`,
        });
      }
    }
  }

  pushProvisionedFindings(project, report, lockfile);

  for (const local of project.localFiles) {
    if (local.optional) {
      continue;
    }
    if (!existsSync(resolve(project.projectRoot, local.path))) {
      report.findings.push({
        kind: "verify_error",
        message: missingLocalEmbedGuidance(local.path),
      });
    }
  }

  return { report, renderedTargets, freshTargets };
}

function isWarning(finding: VerificationFinding): boolean {
  return finding.kind === "orphan_marker";
}
