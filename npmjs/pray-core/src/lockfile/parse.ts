import { PrayError } from "../errors.js";
import { validateGitCommit } from "../package-spec/git-upstream.js";
import {
  optionalString,
  requireBoolean,
  requireNumber,
  requireRecord,
  requireString,
  requireStringArray,
} from "../validation.js";
import type {
  LockedGitUpstream,
  LockedPackage,
  LockedTarget,
  Lockfile,
  LockSource,
  ManagedSpanRecord,
  ProvisionedFileRecord,
} from "./types.js";

const CONTEXT = "lockfile";

function checkEvidence(record: Record<string, unknown>): void {
  for (const key of [
    "verification_record",
    "render_digest",
    "annotation_provenance",
  ]) {
    if (Object.hasOwn(record, key))
      throw PrayError.unsupported(`lockfile ${key}`);
  }
}

export function parseLockfileValue(value: unknown): Lockfile {
  const record = requireRecord(value, CONTEXT);
  checkEvidence(record);
  for (const key of [
    "source",
    "package",
    "target",
    "managed_span",
    "provisioned",
  ]) {
    const rows = record[key];
    if (Array.isArray(rows))
      for (const row of rows) checkEvidence(requireRecord(row, CONTEXT));
  }
  if (record.generated_by === "")
    throw PrayError.parse(CONTEXT, "generated_by must be nonempty");
  return {
    prayfile_lock: requireString(
      record.prayfile_lock,
      "prayfile_lock",
      CONTEXT,
    ),
    spec: requireString(record.spec, "spec", CONTEXT),
    generated_by: requireString(record.generated_by, "generated_by", CONTEXT),
    manifest_hash: requireString(
      record.manifest_hash,
      "manifest_hash",
      CONTEXT,
    ),
    environment: optionalString(record.environment, "environment", CONTEXT),
    source: parseLockSources(record.source),
    package: parseLockedPackages(record.package),
    target: parseLockedTargets(record.target),
    managed_span: parseManagedSpans(record.managed_span),
    provisioned: parseProvisioned(record.provisioned),
  };
}

function parseLockSources(value: unknown): LockSource[] {
  if (!Array.isArray(value)) {
    throwFieldTypeError("source", "array");
  }
  return value.map((entry, index) => parseLockSource(entry, index));
}

function parseLockSource(value: unknown, index: number): LockSource {
  const record = requireRecord(value, `${CONTEXT}.source[${index}]`);
  return {
    name: requireString(record.name, "name", `${CONTEXT}.source[${index}]`),
    kind: requireString(record.kind, "kind", `${CONTEXT}.source[${index}]`),
    url: requireString(record.url, "url", `${CONTEXT}.source[${index}]`),
    revision: optionalString(
      record.revision,
      "revision",
      `${CONTEXT}.source[${index}]`,
    ),
    host_key_fingerprint: optionalString(
      record.host_key_fingerprint,
      "host_key_fingerprint",
      `${CONTEXT}.source[${index}]`,
    ),
  };
}

function parseLockedPackages(value: unknown): LockedPackage[] {
  if (!Array.isArray(value)) {
    throwFieldTypeError("package", "array");
  }
  const rows = value.map((entry, index) => parseLockedPackage(entry, index));
  if (new Set(rows.map((entry) => entry.name)).size !== rows.length)
    throw PrayError.parse(CONTEXT, "duplicate package name");
  return rows;
}

function parseLockedPackage(value: unknown, index: number): LockedPackage {
  const context = `${CONTEXT}.package[${index}]`;
  const record = requireRecord(value, context);
  if (record.upstream !== undefined && record.git_upstream !== undefined) {
    throw PrayError.parse(CONTEXT, "conflicting package upstream declarations");
  }
  return {
    name: requireString(record.name, "name", context),
    version: requireString(record.version, "version", context),
    source: optionalString(record.source, "source", context),
    path: requireString(record.path, "path", context),
    tree_hash: requireString(record.tree_hash, "tree_hash", context),
    artifact_hash: requireString(
      record.artifact_hash,
      "artifact_hash",
      context,
    ),
    artifact: requireString(record.artifact, "artifact", context),
    exports: requireStringArray(record.exports, "exports", context),
    dependencies: requireStringArray(
      record.dependencies,
      "dependencies",
      context,
    ),
    signer_fingerprint: optionalString(
      record.signer_fingerprint,
      "signer_fingerprint",
      context,
    ),
    upstream: parseLockedUpstream(record.upstream, context),
    ...(record.git_upstream === undefined
      ? {}
      : {
          git_upstream: parseLockedGitUpstream(
            record.git_upstream,
            `${context}.git_upstream`,
          ),
        }),
  };
}

function parseLockedGitUpstream(
  value: unknown,
  context: string,
): LockedGitUpstream {
  const record = requireRecord(value, context);
  const commit = requireString(record.commit, "commit", context);
  validateGitCommit(commit);
  const hash = requireString(record.tree_hash, "tree_hash", context);
  if (hash.length !== 71 || !/^sha256:[0-9a-f]{64}$/.test(hash))
    throw PrayError.parse(CONTEXT, "invalid Git upstream tree hash");
  return {
    url: requireString(record.url, "url", context),
    path: requireString(record.path, "path", context),
    into: requireString(record.into, "into", context),
    commit,
    tree_hash: hash,
  };
}

function parseLockedUpstream(
  value: unknown,
  context: string,
): import("./types.js").LockedUpstream | undefined {
  if (value === undefined || value === null) {
    return undefined;
  }
  const record = requireRecord(value, `${context}.upstream`);
  return {
    name: requireString(record.name, "name", `${context}.upstream`),
    version: requireString(record.version, "version", `${context}.upstream`),
    source: optionalString(record.source, "source", `${context}.upstream`),
    tree_hash: requireString(
      record.tree_hash,
      "tree_hash",
      `${context}.upstream`,
    ),
    artifact_hash: requireString(
      record.artifact_hash,
      "artifact_hash",
      `${context}.upstream`,
    ),
  };
}

function parseLockedTargets(value: unknown): LockedTarget[] {
  if (!Array.isArray(value)) {
    throwFieldTypeError("target", "array");
  }
  return value.map((entry, index) => parseLockedTarget(entry, index));
}

function parseLockedTarget(value: unknown, index: number): LockedTarget {
  const context = `${CONTEXT}.target[${index}]`;
  const record = requireRecord(value, context);
  return {
    name: requireString(record.name, "name", context),
    outputs: requireStringArray(record.outputs, "outputs", context),
  };
}

function parseManagedSpans(value: unknown): ManagedSpanRecord[] {
  if (!Array.isArray(value)) {
    throwFieldTypeError("managed_span", "array");
  }
  const ids = new Set<string>();
  return value.map((entry, index) => {
    const span = parseManagedSpan(entry, index);
    const key = JSON.stringify([span.target, span.id]);
    if (!/^[a-z0-9]{8,16}$/.test(span.id) || ids.has(key))
      throw PrayError.parse(
        CONTEXT,
        "invalid or duplicate managed marker ID in target",
      );
    ids.add(key);
    return span;
  });
}

function lineNumber(value: unknown, field: string, context: string): number {
  const line = requireNumber(value, field, context);
  if (!Number.isSafeInteger(line) || line < 1)
    throw PrayError.parse(context, `${field} must be a positive safe integer`);
  return line;
}

function parseManagedSpan(value: unknown, index: number): ManagedSpanRecord {
  const context = `${CONTEXT}.managed_span[${index}]`;
  const record = requireRecord(value, context);
  const open_line = lineNumber(record.open_line, "open_line", context);
  const close_line = lineNumber(record.close_line, "close_line", context);
  if (close_line <= open_line)
    throw PrayError.parse(context, "close_line must follow open_line");
  return {
    id: requireString(record.id, "id", context),
    target: requireString(record.target, "target", context),
    open_line,
    close_line,
    ideal_checksum: requireString(
      record.ideal_checksum,
      "ideal_checksum",
      context,
    ),
    package: requireString(record.package, "package", context),
    export: requireString(record.export, "export", context),
    source_checksum: requireString(
      record.source_checksum,
      "source_checksum",
      context,
    ),
    silenced: requireBoolean(record.silenced, "silenced", context),
  };
}

function parseProvisioned(value: unknown): ProvisionedFileRecord[] {
  if (value === undefined || value === null) {
    return [];
  }
  if (!Array.isArray(value)) {
    throwFieldTypeError("provisioned", "array");
  }
  return value.map((entry, index) => parseProvisionedRecord(entry, index));
}

function parseProvisionedRecord(
  value: unknown,
  index: number,
): ProvisionedFileRecord {
  const context = `${CONTEXT}.provisioned[${index}]`;
  const record = requireRecord(value, context);
  return {
    path: requireString(record.path, "path", context),
    content_hash: requireString(record.content_hash, "content_hash", context),
    package: requireString(record.package, "package", context),
    export: requireString(record.export, "export", context),
  };
}

function throwFieldTypeError(field: string, expected: string): never {
  throw PrayError.parse(CONTEXT, `${field} must be a ${expected}`);
}
