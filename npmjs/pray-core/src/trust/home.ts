import {
  copyFileSync,
  type Dirent,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  rmSync,
  type Stats,
  statSync,
} from "node:fs";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { PrayError } from "../errors.js";

export function persistentPrayHome(): string {
  const configured = process.env.PRAY_USER_HOME;
  return configured?.trim() ? configured : join(homedir(), ".pray");
}

export function policyFilePresent(path: string): boolean {
  try {
    const entry = lstatSync(path, { throwIfNoEntry: false });
    if (!entry) return false;
    if (entry.isFile() || (entry.isSymbolicLink() && statSync(path).isFile()))
      return true;
  } catch {
    throw PrayError.integrity("cannot inspect trust.toml");
  }
  throw PrayError.integrity("trust.toml must resolve to a regular file");
}

export function prepareEphemeralHome(): string {
  const persistent = persistentPrayHome();
  const home = mkdtempSync(join(tmpdir(), "pray-ephemeral-"));
  try {
    const policy = join(persistent, "trust.toml");
    if (policyFilePresent(policy))
      copyFileSync(policy, join(home, "trust.toml"));
    const entry = statSync(join(persistent, "trust"), {
      throwIfNoEntry: false,
    });
    if (entry?.isDirectory()) copyTrustEntry(persistent, home, "trust", entry);
    return home;
  } catch (error) {
    rmSync(home, { recursive: true, force: true });
    throw error;
  }
}

function copyTrustEntry(
  source: string,
  destination: string,
  name: string,
  entry: Dirent | Stats,
): void {
  const from = join(source, name);
  const to = join(destination, name);
  if (entry.isFile() || (entry.isSymbolicLink() && statSync(from).isFile())) {
    copyFileSync(from, to);
  } else if (entry.isDirectory()) {
    mkdirSync(to);
    for (const child of readdirSync(from, { withFileTypes: true })) {
      copyTrustEntry(from, to, child.name, child);
    }
  } else {
    throw PrayError.unsupported(`unsupported trust state entry: ${name}`);
  }
}
