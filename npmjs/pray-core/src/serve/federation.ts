import { readFile, stat } from "node:fs/promises";
import { join } from "node:path";
import { PrayError } from "../errors.js";
import { parseMetadata } from "../registry/index.js";
import { MAX_HTTP_RESPONSE_BYTES } from "../resource-limits.js";
import { rejectSourceSymlinks } from "../source-path.js";
import { validateRegistryCacheIdentity } from "../sync/path-safety.js";

async function readCatalog(root: string, path: string): Promise<string> {
  rejectSourceSymlinks(root, path, "distribution file");
  const file = join(root, path);
  const info = await stat(file);
  if (!info.isFile() || info.size > MAX_HTTP_RESPONSE_BYTES)
    throw PrayError.integrity("invalid distribution file");
  return readFile(file, "utf8");
}

export async function federationIndex(
  root: string,
  search: string,
): Promise<string | undefined> {
  const fields = search
    .slice(1)
    .split("&")
    .filter((field) => /^(since|replay_from)(=|$)/.test(field));
  let minimum = 0;
  if (fields.length) {
    const match = /^(since|replay_from)=([0-9]+)$/.exec(fields[0]!);
    if (fields.length !== 1 || !match || BigInt(match[2]!) >= 1n << 63n) return;
    // Publication timestamps are exact through year 9999.
    minimum = Number(match[2]) + (match[1] === "since" ? 1 : 0);
  }
  const index = JSON.parse(await readCatalog(root, "v1/index.json"));
  if (!Array.isArray(index.packages))
    throw PrayError.integrity("invalid registry index");
  const packages = [];
  let latest = 0;
  for (const name of index.packages) {
    validateRegistryCacheIdentity(name, "metadata");
    const path = `v1/packages/${name}.json`;
    const metadata = parseMetadata(await readCatalog(root, path));
    if (metadata.name !== name || !metadata.versions.length)
      throw PrayError.integrity("invalid registry metadata");
    let second = 0;
    for (const version of metadata.versions)
      second = Math.max(second, version.publishedAt ?? 0);
    latest = Math.max(latest, second);
    if (second >= minimum)
      packages.push({ name, updated_at: String(second), url: `/${path}` });
  }
  return JSON.stringify({
    spec: "prayfile-distribution-1",
    sync_version: latest,
    packages,
  });
}
