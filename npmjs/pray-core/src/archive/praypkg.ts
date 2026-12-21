import { spawnSync } from "node:child_process";
import {
  closeSync,
  copyFileSync,
  existsSync,
  fstatSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  openSync,
  readdirSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { basename, dirname, join, resolve } from "node:path";
import { PrayError } from "../errors.js";
import { findPrayspecFile } from "../package-spec/index.js";
import type { ResolvedPackage } from "../resolve/types.js";
import { MAX_ARCHIVE_TOTAL_BYTES } from "../resource-limits.js";
import { validateArchiveMemberPath } from "./path-safety.js";
import { extractTarArchive } from "./tar.js";

export function buildPackageArchiveBytes(
  packageEntry: ResolvedPackage,
): Buffer {
  if (packageEntry.gitForkChanges) {
    throw PrayError.resolution(
      `Run \`pray install\` to import the Git upstream for ${packageEntry.declaration.name} first.`,
    );
  }
  const prayspecPath = findPrayspecFile(packageEntry.root);
  const prayspecName = validateArchiveMemberPath(basename(prayspecPath));
  const writtenPaths = new Set<string>();
  recordArchivePath(writtenPaths, "metadata.json", prayspecName);
  recordArchivePath(writtenPaths, prayspecName, prayspecName);
  for (const file of packageEntry.spec.files) {
    recordArchivePath(writtenPaths, file, prayspecName);
  }
  const staging = mkdtempSync(join(tmpdir(), "pray-package-"));
  try {
    writeFileSync(
      join(staging, "metadata.json"),
      packageMetadataJson(packageEntry),
      "utf8",
    );
    if (
      packageEntry.spec.gitUpstream &&
      packageEntry.spec.files.includes(prayspecName)
    ) {
      throw PrayError.integrity(
        "Remove the package's prayspec from spec.files before publishing the Git fork.",
      );
    }
    copyFileSync(prayspecPath, join(staging, prayspecName));
    for (const file of packageEntry.spec.files) {
      const member = validateArchiveMemberPath(file);
      if (member === prayspecName) {
        continue;
      }
      const destination = join(staging, member);
      mkdirSync(dirname(destination), { recursive: true });
      copyFileSync(join(packageEntry.root, file), destination);
    }
    const tarBytes = runCommand("tar", ["-cf", "-", "-C", staging, "."]);
    return runCommand("zstd", ["-q", "-c"], tarBytes);
  } finally {
    rmSync(staging, { recursive: true, force: true });
  }
}

function recordArchivePath(
  writtenPaths: Set<string>,
  path: string,
  autoIncludedPrayspec: string,
): boolean {
  const normalized = validateArchiveMemberPath(path);
  if (!writtenPaths.has(normalized)) {
    writtenPaths.add(normalized);
    return true;
  }
  if (normalized === autoIncludedPrayspec) {
    return false;
  }
  throw PrayError.integrity(`duplicate package archive path: ${normalized}`);
}

export function unpackPraypkg(
  artifactBytes: Buffer,
  outputDirectory: string,
): void {
  if (artifactBytes.byteLength > MAX_ARCHIVE_TOTAL_BYTES) {
    throw PrayError.integrity(
      `package archive exceeds ${MAX_ARCHIVE_TOTAL_BYTES} bytes`,
    );
  }

  if (
    process.platform !== "win32" &&
    !process.versions.bun &&
    !process.versions.deno &&
    existsSync("/bin/sh") &&
    existsSync("/usr/bin/head")
  ) {
    unpackViaFile(artifactBytes, outputDirectory);
  } else {
    const bytes = runCommand("zstd", ["-d", "-q", "-c"], artifactBytes);
    checkExpandedSize(bytes.length);
    extractTarArchive(bytes, outputDirectory);
  }
  rejectUnsafeExtractedTree(outputDirectory);
}

function checkExpandedSize(size: number): void {
  if (size > MAX_ARCHIVE_TOTAL_BYTES) {
    throw PrayError.integrity(
      `package archive exceeds ${MAX_ARCHIVE_TOTAL_BYTES} decompressed bytes`,
    );
  }
}

function unpackViaFile(input: Buffer, destination: string): void {
  const directory = mkdtempSync(join(tmpdir(), "pray-unpack-"));
  try {
    const file = openSync(join(directory, "archive"), "wx+", 0o600);
    try {
      // The pipeline status belongs to head. Descriptor 3 confirms that zstd finished too.
      const result = spawnSync(
        "/bin/sh",
        [
          "-c",
          'command -v zstd >/dev/null || exit 127; { zstd -dqc && printf ok >&3; } | /usr/bin/head -c "$1"',
          "pray",
          String(MAX_ARCHIVE_TOTAL_BYTES + 1),
        ],
        {
          input,
          stdio: ["pipe", file, "pipe", "pipe"],
          maxBuffer: 65536,
          env: { PATH: process.env.PATH },
        },
      );
      if (result.status === 127)
        throw PrayError.unsupported(
          "zstd is required to build or unpack package archives",
        );
      checkExpandedSize(fstatSync(file).size);
      if (result.status !== null && result.status !== 0) {
        throw PrayError.io("could not write temporary package archive");
      }
      if (
        result.error ||
        result.status === null ||
        result.output[3]?.toString() !== "ok"
      ) {
        throw PrayError.integrity("invalid compressed package archive");
      }
      extractTarArchive(file, destination);
    } finally {
      closeSync(file);
    }
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}

export function packageArchivePath(
  packageName: string,
  version: string,
): string {
  const slug = packageName.replaceAll("/", "-");
  return join(".pray", "packages", `${slug}-${version}.praypkg`);
}

export function writePackageArchive(
  packageEntry: ResolvedPackage,
  outputPath: string,
): void {
  const bytes = buildPackageArchiveBytes(packageEntry);
  mkdirSync(dirname(resolve(outputPath)), { recursive: true });
  writeFileSync(outputPath, bytes);
}

function packageMetadataJson(packageEntry: ResolvedPackage): string {
  return JSON.stringify({
    name: packageEntry.spec.name,
    version: packageEntry.spec.version,
    tree_hash: packageEntry.treeHash,
    exports: packageEntry.selectedExports,
  });
}

function rejectUnsafeExtractedTree(outputDirectory: string): void {
  const stack = [outputDirectory];
  while (stack.length > 0) {
    const current = stack.pop();
    if (current === undefined) {
      continue;
    }
    for (const entry of readdirSync(current, { withFileTypes: true })) {
      const fullPath = join(current, entry.name);
      if (entry.isDirectory()) {
        stack.push(fullPath);
        continue;
      }
      if (lstatSync(fullPath).isSymbolicLink()) {
        throw PrayError.integrity("unsupported package archive entry type");
      }
      const relative = fullPath.slice(outputDirectory.length + 1);
      validateArchiveMemberPath(relative);
    }
  }
}

function runCommand(
  program: string,
  argumentsList: string[],
  input?: Buffer,
): Buffer {
  const result = spawnSync(program, argumentsList, {
    input,
    encoding: "buffer",
    env: { ...process.env, COPYFILE_DISABLE: "1" },
    maxBuffer: MAX_ARCHIVE_TOTAL_BYTES,
  });
  if ((result.error as NodeJS.ErrnoException | undefined)?.code === "ENOENT") {
    throw PrayError.unsupported(
      `${program} is required to build or unpack package archives`,
    );
  }
  if (result.status !== 0) {
    const message = result.stderr?.toString("utf8").trim();
    throw PrayError.integrity(
      message && message.length > 0 ? message : `${program} failed`,
    );
  }
  return result.stdout as Buffer;
}
