import {
  copyFileSync,
  type Dirent,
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

export function prepareEphemeralHome(): string {
  const persistent = persistentPrayHome();
  const home = mkdtempSync(join(tmpdir(), "pray-ephemeral-"));
  try {
    for (const name of ["trust.toml", "trust"]) {
      const entry = statSync(join(persistent, name), {
        throwIfNoEntry: false,
      });
      if (
        entry &&
        (name === "trust.toml" ? entry.isFile() : entry.isDirectory())
      ) {
        copyTrustEntry(persistent, home, name, entry);
      }
    }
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
