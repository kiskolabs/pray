import { readFileSync } from "node:fs";
import { checkReleaseLicense, resolveProject } from "../../../npmjs/pray-core/dist/index.js";
import { versionSatisfies } from "../../../npmjs/pray-core/dist/constraint.js";
import { NoRegistryVersion, selectPackageVersion } from "../../../npmjs/pray-core/dist/registry/selection.js";

const input = JSON.parse(readFileSync(0, "utf8"));
const catalogs = input.catalogs.map(([rows, constraint, pin]) => {
  const versions = rows.map(([version, yanked]) => ({ version, yanked }));
  try {
    return selectPackageVersion({ name: "sample/base", versions }, constraint, pin).version;
  } catch (error) {
    if (error instanceof NoRegistryVersion) return null;
    throw error;
  }
});

const packages = [];
for (const path of input.packages) {
  const { packages: entries } = await resolveProject(path);
  if (entries.length !== 1) throw new Error("expected one package");
  const results = [];
  for (const publish of [false, true]) {
    for (const mode of ["standard", "metadata", "strict"]) {
      try {
        checkReleaseLicense(entries[0], mode, publish);
        results.push(true);
      } catch (error) {
        if (error.kind !== "manifest") throw error;
        results.push(false);
      }
    }
  }
  packages.push(results);
}

const ranges = input.ranges.map(([version, constraint]) => versionSatisfies(version, constraint));
process.stdout.write(JSON.stringify({ ranges, catalogs, packages }));
