import { spawnSync } from "node:child_process";
import {
  closeSync,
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
import {
  readPackageFiles,
  treeHashFromFileBytes,
} from "../package-spec/tree-hash.js";
import type { ResolvedPackage } from "../resolve/types.js";
import { MAX_ARCHIVE_TOTAL_BYTES } from "../resource-limits.js";
import { readSourceFile } from "../source-path.js";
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
  if (!lstatSync(packageEntry.root).isDirectory()) {
    throw PrayError.integrity("package directory changed");
  }
  const prayspecPath = findPrayspecFile(packageEntry.root);
  const prayspecName = validateArchiveMemberPath(basename(prayspecPath));
  const writtenPaths = new Set<string>();
  recordArchivePath(writtenPaths, "metadata.json", prayspecName);
  recordArchivePath(writtenPaths, prayspecName, prayspecName);
  for (const file of packageEntry.spec.files) {
    recordArchivePath(writtenPaths, file, prayspecName);
  }
  const directory = mkdtempSync(join(tmpdir(), "pray-package-"));
  try {
    const staging = join(directory, "files");
    mkdirSync(staging);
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
    stageFiles(packageEntry, prayspecName, staging);
    // Give the compressor a complete file so it never waits on the parent's input pipe.
    const archive = join(directory, "archive.tar");
    runCommand("tar", ["-cf", archive, "-C", staging, "."]);
    checkExpandedSize(lstatSync(archive).size);
    return runCommand("zstd", ["-q", "-c", "--", archive]);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
}

function stageFiles(
  entry: ResolvedPackage,
  name: string,
  staging: string,
): void {
  const files = readPackageFiles(entry.root, entry.spec);
  const spec = files.get(name) ?? readSourceFile(entry.root, name, "prayspec");
  if (
    (entry.specBefore && !spec.equals(entry.specBefore)) ||
    treeHashFromFileBytes(files) !== entry.treeHash
  ) {
    throw PrayError.integrity("package changed after resolution");
  }
  let total = spec.byteLength;
  checkExpandedSize(total);
  writeFileSync(join(staging, name), spec);
  for (const [file, bytes] of files) {
    const member = validateArchiveMemberPath(file);
    if (member === name) continue;
    total += bytes.byteLength;
    checkExpandedSize(total);
    const destination = join(staging, member);
    mkdirSync(dirname(destination), { recursive: true });
    writeFileSync(destination, bytes);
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
    try {
      unpackViaFile(artifactBytes, outputDirectory);
    } catch (error) {
      if (error instanceof Error && "syscall" in error) {
        throw PrayError.io("could not unpack package archive");
      }
      throw error;
    }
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
