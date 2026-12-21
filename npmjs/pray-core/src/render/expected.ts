import { readFileSync } from "node:fs";
import { PrayError } from "../errors.js";
import { substitute } from "../input-render.js";
import type { ResolvedProject } from "../resolve/types.js";
import { substitutePraySymbols } from "../substitute.js";
import type { PlannedProvisionedFile } from "./provisioned-owner.js";
export function expectedFile(
  project: ResolvedProject,
  file: PlannedProvisionedFile,
) {
  const bytes = file.bytes ?? readFileSync(file.source);
  let text: string;
  try {
    text = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(
      bytes,
    );
  } catch {
    return bytes;
  }
  const owner = project.packages.find((p) => p.spec.name === file.package);
  if (!owner) throw PrayError.render("missing package " + file.package);
  return Buffer.from(
    substitute(text, project.manifest, owner.spec, file.export, file.path),
  );
}
export function expectedProvisionedBytes(
  source: string,
  symbols: Record<string, string>,
  plannedBytes?: Buffer,
): Buffer {
  const bytes = plannedBytes ?? readFileSync(source);
  try {
    const decoded = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    return Buffer.from(substitutePraySymbols(decoded, symbols), "utf8");
  } catch (error) {
    if (error instanceof PrayError) {
      throw error;
    }
    return bytes;
  }
}
