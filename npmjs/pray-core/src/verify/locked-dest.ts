import { existsSync } from "node:fs";
import type { Lockfile, ManagedSpanRecord } from "../lockfile/types.js";
import { readRegularBytes } from "../render/destination-io.js";
import { checkedDestination } from "../render/path-guard.js";
import { markerError, markerPositions } from "./markers.js";
import type { VerificationReport } from "./project.js";

/** Inspect locked managed spans on disk without re-resolving the project. */
export function inspectLockedDestinations(
  projectRoot: string,
  lockfile: Lockfile,
): VerificationReport {
  const report: VerificationReport = { findings: [] };
  const targetSpans = new Map<string, ManagedSpanRecord[]>();
  for (const span of lockfile.managed_span) {
    const spans = targetSpans.get(span.target) ?? [];
    spans.push(span);
    targetSpans.set(span.target, spans);
  }

  for (const [targetPath, spans] of targetSpans.entries()) {
    const absolutePath = checkedDestination(projectRoot, targetPath);
    if (!existsSync(absolutePath)) {
      report.findings.push({
        kind: "verify_error",
        message: `Rendered file \`${targetPath}\` is missing. Run \`pray install\` to generate it.`,
      });
      continue;
    }
    const text = readRegularBytes(absolutePath, targetPath).toString("utf8");
    const markers = markerPositions(text.split(/\r?\n/));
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

  return report;
}
