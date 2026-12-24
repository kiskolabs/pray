import { randomUUID } from "node:crypto";
import {
  existsSync,
  renameSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { join } from "node:path";
import { PrayError } from "pray-core/errors.js";
import { defaultManifestPath } from "pray-core/lockfile/paths.js";
import { printlnStdout } from "pray-core/output.js";
import { loadPublishRemotes } from "pray-core/publish/command.js";
import { resolvePathRemote } from "pray-core/publish/remote.js";
import { parseMetadata } from "pray-core/registry/index.js";
import { readSourceFile } from "pray-core/source-path.js";
import { validateRegistryCacheIdentity } from "pray-core/sync/path-safety.js";
import { projectRoot } from "../invocation.js";
import { display } from "./licenses.js";

export function runYank(args: string[]): void {
  let root: string | undefined;
  let to: string | undefined;
  let undo = false;
  const positional: string[] = [];
  for (let i = 0; i < args.length; i++) {
    const arg = args[i]!;
    if (arg === "--undo") undo = true;
    else if (arg === "--root" || arg === "--to") {
      const value = args[++i];
      if (!value || value.startsWith("--") || root || to)
        throw PrayError.usage("specify one --root PATH or --to NAME");
      if (arg === "--root") root = value;
      else to = value;
    } else if (arg.startsWith("-"))
      throw PrayError.usage(`unknown yank flag: ${arg}`);
    else positional.push(arg);
  }
  const [name, version] = positional;
  if (!name || !version || positional.length !== 2)
    throw PrayError.usage("yank requires a package and version");
  validateRegistryCacheIdentity(name, version);
  const remotes = existsSync(defaultManifestPath())
    ? loadPublishRemotes().remotes
    : [];
  const directory = resolvePathRemote(remotes, to, root, projectRoot());
  const relative = `v1/packages/${name}.json`;
  const path = join(directory, relative);
  const text = new TextDecoder("utf-8", { fatal: true }).decode(
    readSourceFile(directory, relative, "registry metadata"),
  );
  const metadata = parseMetadata(text);
  if (metadata.name !== name)
    throw PrayError.integrity(`registry metadata name mismatch for ${name}`);
  const index = metadata.versions.findIndex(
    (entry) => entry.version === version,
  );
  if (index < 0)
    throw PrayError.resolution(`package ${name} has no version ${version}`);
  // Preserve fields that this client does not yet know how to serialize.
  const data = JSON.parse(text);
  data.versions[index].yanked = !undo;
  const temp = `${path}.${randomUUID()}`;
  try {
    writeFileSync(temp, `${JSON.stringify(data, null, 2)}\n`, {
      flag: "wx",
      mode: statSync(path).mode,
    });
    renameSync(temp, path);
  } finally {
    rmSync(temp, { force: true });
  }
  printlnStdout(
    display(
      (undo ? "unyanked " : "yanked ") +
        name +
        " " +
        version +
        " in " +
        directory,
    ),
  );
}
