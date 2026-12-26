import { existsSync } from "node:fs";
import { PrayError } from "../errors.js";
import { sha256Prefixed } from "../hashing.js";
import { httpPost, joinUrl } from "../http/client.js";
import { lockfileHash, readLockfile } from "../lockfile/index.js";
import { defaultLockfilePath } from "../lockfile/paths.js";
import { packageSource } from "../resolve/implied-source.js";
import { resolveProject } from "../resolve/project.js";

export interface ConfessionOptions {
  packageName?: string;
  fromLock?: string;
  version?: string;
  accepted?: boolean;
  rejected?: boolean;
  note?: string;
  url?: string;
}

/** Submit a confession (accepted or rejected managed span) to a distribution server. */
export async function submitConfession(
  manifestPath: string,
  options: ConfessionOptions,
): Promise<void> {
  if (Boolean(options.accepted) === Boolean(options.rejected))
    throw PrayError.usage(
      "confess requires exactly one of --accepted or --rejected",
    );
  if ((options.packageName === undefined) === (options.fromLock === undefined))
    throw PrayError.usage("confess requires one package or --from-lock");

  const project = await resolveProject(manifestPath);
  const path = defaultLockfilePath(project.projectRoot);
  const lock = existsSync(path) ? readLockfile(path) : undefined;
  const span = lock?.managed_span.find((row) => row.id === options.fromLock);
  const name = options.packageName ?? span?.package;
  const resolved = project.packages.find((p) => p.declaration.name === name);
  if (!resolved || !name)
    throw PrayError.resolution("unknown package or lockfile span");
  const version = resolved.spec.version;
  const locked = lock?.package.find((p) => p.name === name);
  if (
    span &&
    (lock?.manifest_hash !== project.manifestHash ||
      locked?.version !== version ||
      locked.source !== resolved.declaration.source)
  )
    throw PrayError.resolution("confession target has changed since install");
  if (options.version !== undefined && options.version !== version)
    throw PrayError.resolution("confession version does not match package");

  const source = packageSource(resolved.declaration, project.manifest.sources);
  const url =
    options.url ?? (source?.kind === "registry" ? source.url : undefined);
  if (!url || !/^https?:\/\//i.test(url))
    throw PrayError.unsupported(
      "confess requires --url or an HTTP registry source",
    );
  const endpoint = new URL(url);
  if (
    endpoint.username ||
    endpoint.password ||
    endpoint.search ||
    endpoint.hash
  )
    throw PrayError.usage(
      "confess requires a recipient without credentials, query or fragment",
    );
  const payload = {
    package: name,
    version,
    status: options.accepted ? "accepted" : "rejected",
    span_id: options.fromLock,
    note: options.note,
    lockfile: lock && lockfileHash(lock),
    distribution_point: url,
    timestamp: String(Math.floor(Date.now() / 1000)),
  };
  const submission = {
    ...payload,
    signature: sha256Prefixed(JSON.stringify(payload)),
  };
  process.stderr.write(
    `Sending feedback to ${url}. The recipient may share your note.\n`,
  );
  try {
    await httpPost(
      joinUrl(url, "v1/confessions"),
      "application/json",
      JSON.stringify(submission),
    );
  } catch (error) {
    process.stderr.write(
      "Delivery unconfirmed. Check with the recipient before resending.\n",
    );
    throw error;
  }
  process.stdout.write(`confession submitted to ${url}\n`);
}
