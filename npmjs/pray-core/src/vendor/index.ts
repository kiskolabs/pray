import {
  copyFileSync,
  existsSync,
  mkdirSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { basename, dirname, join } from "node:path";
import { PrayError } from "../errors.js";
import { sha256Hex, sha256Prefixed } from "../hashing.js";
import { isLocalSourceUrl } from "../http/client.js";
import { findPrayspecFile } from "../package-spec/index.js";
import { localRegistryRoot } from "../registry/local-root.js";
import { packageSource } from "../resolve/implied-source.js";
import type { ResolvedProject } from "../resolve/types.js";
import { readSourceFile, rejectSourceSymlinks } from "../source-path.js";
import { resolveDistributionPath } from "../sync/path-safety.js";

export { cleanUnusedRegistryCache } from "./clean.js";

/** Copy resolved packages into `.pray/vendor` under the project root. */
export function vendorProject(project: ResolvedProject): void {
  for (const packageEntry of project.packages) {
    const vendorRoot = join(
      project.projectRoot,
      ".pray",
      "vendor",
      packageEntry.declaration.name.replaceAll("/", "-"),
      packageEntry.spec.version,
    );
    rejectSourceSymlinks(project.projectRoot, vendorRoot, "vendor directory");
    if (packageEntry.root === vendorRoot) continue;
    mkdirSync(vendorRoot, { recursive: true });
    const target = (path: string) => {
      const file = resolveDistributionPath(vendorRoot, path);
      rejectSourceSymlinks(vendorRoot, path, "vendor file");
      return file;
    };
    const prayspecPath = findPrayspecFile(packageEntry.root);
    copyFileSync(prayspecPath, target(basename(prayspecPath)));
    writeFileSync(
      target("metadata.json"),
      JSON.stringify({
        name: packageEntry.spec.name,
        version: packageEntry.spec.version,
        tree_hash: packageEntry.treeHash,
        exports: packageEntry.selectedExports,
      }),
      "utf8",
    );
    for (const file of packageEntry.spec.files) {
      const destination = target(file);
      mkdirSync(dirname(destination), { recursive: true });
      copyFileSync(join(packageEntry.root, file), destination);
    }
    const source = packageSource(
      packageEntry.declaration,
      project.manifest.sources,
    );
    if (
      !source ||
      !["registry", "static index"].includes(source.kind) ||
      !isLocalSourceUrl(source.url)
    )
      continue;
    const root = localRegistryRoot(project.projectRoot, source.url);
    const { name, version } = packageEntry.spec;
    const metadata = JSON.parse(
      readSourceFile(root, `v1/packages/${name}.json`, "metadata").toString(
        "utf8",
      ),
    );
    const versions = metadata.versions.filter(
      (v: { version: string }) => v.version === version,
    );
    const row = versions[0];
    if (
      metadata.name !== name ||
      versions.length !== 1 ||
      row.artifact_hash !== packageEntry.artifactHash ||
      row.tree_hash !== packageEntry.treeHash
    )
      throw PrayError.integrity("registry metadata changed");
    resolveDistributionPath(root, row.artifact);
    const bytes = readSourceFile(root, row.artifact, "archive");
    if (sha256Prefixed(bytes) !== row.artifact_hash)
      throw PrayError.integrity("registry archive changed");
    const base = `.pray-${sha256Hex(source.url)}`;
    writeFileSync(target(`${base}.praypkg`), bytes);
    writeFileSync(target(`${base}.json`), JSON.stringify({ name, versions }));
  }
}

export function cleanProjectCaches(projectRoot: string): void {
  for (const relative of [".pray/cache", ".pray/vendor", ".pray/state.json"]) {
    const path = join(projectRoot, relative);
    if (existsSync(path)) {
      rmSync(path, { recursive: true, force: true });
    }
  }
}
