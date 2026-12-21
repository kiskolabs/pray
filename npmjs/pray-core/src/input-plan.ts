import { readFileSync } from "node:fs";
import { winner } from "./input-render.js";
import { plannedProvisionedFiles } from "./render/provisioned.js";
import type { RenderedTarget } from "./render/types.js";
import type { ResolvedProject } from "./resolve/types.js";
import { expand } from "./substitute.js";
export function inputPlan(
  project: ResolvedProject,
  rendered: RenderedTarget[],
) {
  const lines = new Set<string>();
  for (const span of rendered.flatMap((target) => target.managedSpans)) {
    if (span.package !== "local") continue;
    const local = project.localFiles.find(
      (item) => item.manifestPath === span.export,
    )!;
    expand(local.content, (key) => {
      const scope = Object.hasOwn(
        project.manifest.local_binds?.[span.target]?.[span.export] ?? {},
        key,
      )
        ? "local"
        : "project";
      lines.add(
        ["input", span.export, span.target, key, "(" + scope + ")"].join(" "),
      );
      return "";
    });
  }
  const packages = new Map(project.packages.map((p) => [p.spec.name, p]));
  const report = (owner: string, name: string, text: string) => {
    const spec = packages.get(owner)!.spec;
    expand(text, (key) => {
      const scope = spec.inputs
        ? winner(project.manifest, spec, name, key)?.scope
        : "project";
      lines.add(`input ${owner} ${name} ${key} (${scope})`);
      return "";
    });
  };
  for (const span of rendered.flatMap((target) => target.managedSpans)) {
    if (span.package === "local") continue;
    report(
      span.package,
      span.export,
      packages.get(span.package)!.exportBodies.get(span.export)!,
    );
  }
  for (const file of plannedProvisionedFiles(project)) {
    const bytes = file.bytes ?? readFileSync(file.source);
    let text: string;
    try {
      text = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    } catch {
      continue;
    }
    report(file.package, file.export, text);
  }
  return [...lines].sort();
}
