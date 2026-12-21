import { mkdirSync } from "node:fs";
import { resolve } from "node:path";
import { PrayError } from "../errors.js";
import { normalizeLineEndings } from "../hashing.js";
import { checkExtras } from "../input-render.js";
import type { Lockfile } from "../lockfile/types.js";
import { targetMode, targetScoped } from "../manifest/destination.js";
import type { ManifestTarget } from "../manifest/types.js";
import { validateDestinationPath } from "../manifest/validate.js";
import type { ResolvedProject } from "../resolve/types.js";
import { runTransaction } from "../transaction/index.js";
import { markerError } from "../verify/markers.js";
import { ensureHtmlCommentComposeDest } from "./compose-dest.js";
import {
  materializeProvisionedExports,
  provisionedDestinationStatuses,
} from "./dest.js";
import { renderLegacyCompose } from "./legacy.js";
import { relocateManagedSpans } from "./patch.js";
import { ensureSafeDestinationAncestors } from "./path-guard.js";
import { expectedFile, plannedProvisionedFiles } from "./provisioned.js";
import { retiredSpanChecksums } from "./reconcile.js";
import {
  layoutRenderedContent,
  writeRenderedContent,
} from "./rendered-dest.js";
import { renderScopedCompose } from "./scoped.js";
import type { RenderedTarget } from "./types.js";

/** Render all destination targets for a resolved project in memory. */
export function renderProject(project: ResolvedProject): RenderedTarget[] {
  checkExtras(project);
  for (const file of plannedProvisionedFiles(project))
    expectedFile(project, file);
  const rendered: RenderedTarget[] = [];
  for (const target of project.manifest.targets) {
    for (const output of target.outputs) {
      const renderedTarget = renderTarget(project, target, output);
      const size = Buffer.byteLength(renderedTarget.content);
      if (target.maxBytes !== undefined && size > target.maxBytes) {
        throw PrayError.render(
          `target \`${target.name}\` output \`${output}\` is ${size} bytes; max_bytes is ${target.maxBytes}`,
        );
      }
      const ids = renderedTarget.managedSpans.map((span) => span.id);
      const count =
        renderedTarget.content.match(
          /^[ \t]*<!-- pray:[a-z0-9]+ -->[ \t]*\r?$/gm,
        )?.length ?? 0;
      if (new Set(ids).size !== ids.length || count !== ids.length * 2)
        throw PrayError.render(markerError(output).message);
      rendered.push(renderedTarget);
    }
  }
  return rendered;
}

/** Write rendered destinations and provisioned files under the project root. */
export function writeRenderedTargets(
  project: ResolvedProject,
  rendered: RenderedTarget[],
  previousLockfile?: Lockfile,
): void {
  runTransaction(project.projectRoot, () =>
    writeProjectFiles(project, rendered, previousLockfile),
  );
}
function writeProjectFiles(
  project: ResolvedProject,
  rendered: RenderedTarget[],
  previousLockfile?: Lockfile,
): void {
  provisionedDestinationStatuses(project, previousLockfile);
  for (const target of rendered) {
    validateDestinationPath(target.path);
    ensureSafeDestinationAncestors(
      project.projectRoot,
      target.path,
      target.path,
    );
    const path = resolve(project.projectRoot, target.path);
    mkdirSync(resolve(path, ".."), { recursive: true });
    ensureSafeDestinationAncestors(
      project.projectRoot,
      target.path,
      target.path,
    );
    writeRenderedContent(
      path,
      target.path,
      target.content,
      retiredSpanChecksums(previousLockfile, target),
      previousLockfile,
    );
  }
  materializeProvisionedExports(project, previousLockfile);
}

export function layoutRenderedTargets(
  project: ResolvedProject,
  rendered: RenderedTarget[],
  previousLockfile?: Lockfile,
): RenderedTarget[] {
  return rendered.map((target) => {
    validateDestinationPath(target.path);
    ensureSafeDestinationAncestors(
      project.projectRoot,
      target.path,
      target.path,
    );
    const content = layoutRenderedContent(
      resolve(project.projectRoot, target.path),
      target.path,
      target.content,
      retiredSpanChecksums(previousLockfile, target),
      previousLockfile,
    );
    return {
      ...target,
      content,
      managedSpans: relocateManagedSpans(content, target.managedSpans),
    };
  });
}

function renderTarget(
  project: ResolvedProject,
  target: ManifestTarget,
  output: string,
): RenderedTarget {
  ensureHtmlCommentComposeDest(output);
  if (targetScoped(target) && targetMode(target) === "compose") {
    return renderScopedCompose(project, target, output);
  }
  return renderLegacyCompose(project, target, output);
}

export { normalizeLineEndings, plannedProvisionedFiles };
