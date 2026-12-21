import { build } from "esbuild";
import { readdir, unlink } from "node:fs/promises";
import { resolve } from "node:path";

// Fold new implementation details into their owners. Keep earlier subpaths,
// CLI imports and all modules referenced by public declarations addressable.
const internal = new Set([
  "analysis/corpus.js",
  "analysis/metrics.js",
  "analysis/publisher.js",
  "analysis/report.js",
  "input-pattern.js",
  "manifest/binds.js",
  "manifest/destination-parser.js",
  "manifest/format-binds.js",
].map((file) => resolve("dist", file)));

const entries = (await readdir("dist", { recursive: true }))
  .filter((file) => file.endsWith(".js"))
  .map((file) => resolve("dist", file))
  .filter((file) => !internal.has(file));

await build({
  entryPoints: entries,
  outdir: "dist",
  allowOverwrite: true,
  bundle: true,
  platform: "node",
  target: "node20",
  format: "esm",
  minify: true,
  keepNames: true,
  plugins: [{
    name: "private-modules",
    setup(builder) {
      builder.onResolve({ filter: /.*/ }, ({ kind, resolveDir, path }) => {
        if (kind === "entry-point") return;
        const target = resolve(resolveDir, path);
        if (internal.has(target)) return { path: target };
        return { path, external: true };
      });
    },
  }],
});
for (const file of internal) {
  await unlink(file);
  await unlink(file.slice(0, -3) + ".d.ts");
}
