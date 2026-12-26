import { existsSync, writeFileSync } from "node:fs";
import { PrayError } from "pray-core/errors.js";
import { defaultManifestPath } from "pray-core/lockfile/paths.js";

export { runPrayerInit } from "./init-prayer.js";

export function runInit(argumentsList: string[]): void {
  const manifestPath = defaultManifestPath();
  if (existsSync(manifestPath)) {
    throw PrayError.manifest("Prayfile already exists");
  }
  const targetIndex = argumentsList.indexOf("--targets");
  const targetsArgument =
    targetIndex >= 0 ? argumentsList[targetIndex + 1] : undefined;
  const names = (targetsArgument ?? "")
    .split(",")
    .map((name) => name.trim())
    .filter(Boolean);
  if (!names.length) names.push("tool_a");
  const blocks = names.map((name) => {
    if (!/^[a-zA-Z0-9_-]+$/.test(name)) {
      throw PrayError.usage("invalid target name");
    }
    const output = name === "tool_a" ? "INSTRUCTIONS" : name.toUpperCase();
    return `compose "${output}.md" do\nend\n`;
  });
  const content = `prayfile "1"\n${blocks.join("")}`;
  writeFileSync(manifestPath, content, "utf8");
  process.stdout.write(`created ${manifestPath}\n`);
}
