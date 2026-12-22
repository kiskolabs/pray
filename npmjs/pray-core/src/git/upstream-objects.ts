import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { devNull } from "node:os";
import { dirname, join } from "node:path";
import { PrayError } from "../errors.js";
import {
  validateGitCommit,
  validateGitPath,
} from "../package-spec/git-upstream.js";
import {
  MAX_ARCHIVE_ENTRIES,
  MAX_ARCHIVE_ENTRY_BYTES,
  MAX_ARCHIVE_TOTAL_BYTES,
} from "../resource-limits.js";
import { gitEnvironment } from "./environment.js";

export function forkGit(
  directory: string,
  argumentsList: string[],
  {
    protocol = "",
    input = "",
    limit = MAX_ARCHIVE_TOTAL_BYTES,
    isolated = false,
  }: {
    protocol?: string;
    input?: string;
    limit?: number;
    isolated?: boolean;
  } = {},
): Buffer {
  const environment = gitEnvironment({
    GIT_NO_LAZY_FETCH: "1",
    GIT_TERMINAL_PROMPT: "0",
    GIT_ALLOW_PROTOCOL: protocol,
    GIT_CEILING_DIRECTORIES: dirname(directory),
  });
  environment.GIT_NO_REPLACE_OBJECTS = "1";
  if (isolated) {
    delete environment.GIT_CONFIG_PARAMETERS;
    environment.GIT_CONFIG_COUNT = "0";
    environment.GIT_CONFIG_GLOBAL = devNull;
    environment.GIT_CONFIG_NOSYSTEM = "1";
  }
  const result = spawnSync(
    "git",
    [
      "-c",
      "protocol.ext.allow=never",
      "-c",
      "gc.auto=0",
      "-C",
      directory,
      ...argumentsList,
    ],
    {
      input,
      stdio: ["pipe", "pipe", "ignore"],
      maxBuffer: limit + 1,
      env: environment,
    },
  );
  const spawnError = result.error as NodeJS.ErrnoException | undefined;
  if (spawnError?.code === "ENOENT") {
    throw PrayError.unsupported("git is required for Git upstreams");
  }
  if (spawnError?.code === "ENOBUFS" || (result.stdout?.length ?? 0) > limit) {
    throw PrayError.integrity("Git upstream exceeds package output limits");
  }
  if (result.status !== 0) {
    throw PrayError.resolution(
      `Git upstream could not complete git ${argumentsList[0]}`,
    );
  }
  return result.stdout;
}

export function networkGitProtocols(): string {
  const allowed = ["file", "git", "http", "https", "ssh"];
  const configured = process.env.GIT_ALLOW_PROTOCOL?.split(":") ?? allowed;
  return allowed.filter((protocol) => configured.includes(protocol)).join(":");
}

export function initForkCache(directory: string, commit: string): void {
  forkGit(dirname(directory), [
    "init",
    "--bare",
    "--template=",
    `--object-format=${commit.length === 64 ? "sha256" : "sha1"}`,
    directory,
  ]);
}

export function fetchForkObjects(
  directory: string,
  source: string,
  revision: string,
  {
    local = false,
    refetch = false,
  }: { local?: boolean; refetch?: boolean } = {},
): void {
  const flags = [
    "--no-tags",
    "--no-auto-gc",
    "--no-recurse-submodules",
    "--no-filter",
  ];
  if (!local && existsSync(join(directory, "shallow")))
    flags.push("--unshallow");
  if (refetch) flags.push("--refetch");
  try {
    forkGit(directory, ["fetch", ...flags, "--", source, revision], {
      protocol: local ? "file" : networkGitProtocols(),
      isolated: local,
    });
  } catch (error) {
    throw PrayError.resolution(
      `could not fetch Git revision ${revision}: ${(error as Error).message}`,
    );
  }
}

export function readForkTree(
  directory: string,
  commit: string,
  path: string,
): Map<string, Buffer> {
  const target = `${commit}:${path}`;
  if (
    forkGit(directory, ["cat-file", "-t", target]).toString().trim() !== "tree"
  ) {
    throw PrayError.integrity(`Git upstream path ${path} is not a directory`);
  }
  const listing = forkGit(directory, [
    "ls-tree",
    "-r",
    "-z",
    "-l",
    "--full-tree",
    target,
  ]);
  const entries = parseListing(listing);
  if (entries.size === 0) return new Map();

  const request = [...entries.values()]
    .map(({ object }) => `${object}\n`)
    .join("");
  const response = forkGit(directory, ["cat-file", "--batch"], {
    input: request,
    limit: MAX_ARCHIVE_TOTAL_BYTES + entries.size * 90,
  });
  const files = new Map<string, Buffer>();
  let cursor = 0;
  for (const [file, { object, size }] of entries) {
    const header = `${object} blob ${size}\n`;
    const start = cursor + header.length;
    if (
      response.toString("ascii", cursor, start) !== header ||
      response[start + size] !== 10
    ) {
      throw PrayError.resolution(
        `Git upstream object for ${file} is unavailable`,
      );
    }
    files.set(file, response.subarray(start, start + size));
    cursor = start + size + 1;
  }
  return files;
}

function parseListing(
  listing: Buffer,
): Map<string, { object: string; size: number }> {
  const entries = new Map<string, { object: string; size: number }>();
  const decoder = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true });
  let total = 0;
  for (let cursor = 0; cursor < listing.length; ) {
    const end = listing.indexOf(0, cursor);
    if (
      end < 0 ||
      end - cursor >= 65_536 ||
      entries.size === MAX_ARCHIVE_ENTRIES
    ) {
      throw PrayError.integrity(
        "Git upstream directory exceeds package listing limits",
      );
    }
    let entry: string;
    try {
      entry = decoder.decode(listing.subarray(cursor, end));
    } catch {
      throw PrayError.integrity("Git upstream path is not UTF-8");
    }
    cursor = end + 1;
    const separator = entry.indexOf("\t");
    const path = separator < 0 ? "" : entry.slice(separator + 1);
    validateGitPath(path);
    const [mode, type, object, count] = entry
      .slice(0, separator)
      .trim()
      .split(/\s+/);
    if (
      (mode !== "100644" && mode !== "100755") ||
      type !== "blob" ||
      !object
    ) {
      throw PrayError.integrity(
        `Git upstream entry ${path} is not a regular file`,
      );
    }
    if (
      path
        .split("/")
        .some((part) => part.toLowerCase().endsWith(".prayspec")) ||
      entries.has(path)
    ) {
      throw PrayError.integrity(`invalid Git upstream file ${path}`);
    }
    validateGitCommit(object);
    if (!count || !/^\d+$/.test(count)) {
      throw PrayError.resolution(
        `Git upstream object for ${path} is unavailable`,
      );
    }
    const size = Number(count);
    total += size;
    if (size > MAX_ARCHIVE_ENTRY_BYTES || total > MAX_ARCHIVE_TOTAL_BYTES) {
      throw PrayError.integrity(
        `Git upstream file ${path} exceeds package limits`,
      );
    }
    entries.set(path, { object, size });
  }
  return entries;
}

export function remoteObject(
  directory: string,
  url: string,
  revision: string,
): string {
  const output = forkGit(
    dirname(directory),
    ["ls-remote", "--refs", "--", url, revision],
    { protocol: networkGitProtocols() },
  );
  for (const line of output.toString().trim().split("\n")) {
    const [object, ref] = line.split("\t");
    if (object && ref === revision) return object;
  }
  throw PrayError.resolution(`Git upstream ref ${revision} was not found`);
}
