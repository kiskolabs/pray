import {
  mkdirSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { join } from "node:path";
import { PrayError } from "../errors.js";
import { reportProgress } from "../resolve/session.js";

const LOCK_ATTEMPTS = 2_400;
const LOCK_RETRY_MS = 25;
const STALE_LOCK_SECS = 600;

export function withGitCacheLock<T>(db: string, body: () => T): T {
  const lockDirectory = `${db}.lock.d`;
  mkdirSync(join(lockDirectory, ".."), { recursive: true });
  let acquired = false;
  let wait: Int32Array | undefined;
  for (let attempt = 0; attempt < LOCK_ATTEMPTS; attempt += 1) {
    try {
      mkdirSync(lockDirectory);
      writeFileSync(
        join(lockDirectory, "owner"),
        `${process.pid}\n${Math.floor(Date.now() / 1000)}\n`,
      );
      acquired = true;
      break;
    } catch (error) {
      const code = (error as NodeJS.ErrnoException).code;
      if (code !== "EEXIST") {
        throw error;
      }
      if (attempt === 0) reportProgress("Waiting for the Git cache lock...");
      clearStaleLock(lockDirectory);
      wait ??= new Int32Array(new SharedArrayBuffer(4));
      Atomics.wait(wait, 0, 0, LOCK_RETRY_MS);
    }
  }
  if (!acquired) {
    throw PrayError.resolution(
      `timed out waiting for git cache lock ${lockDirectory}. If no other pray process is using that cache, remove the lock directory and retry.`,
    );
  }
  try {
    return body();
  } finally {
    try {
      rmSync(lockDirectory, { recursive: true, force: true });
    } catch {
      // best-effort unlock
    }
  }
}

function clearStaleLock(lockDirectory: string): void {
  if (lockAgeSeconds(lockDirectory) < STALE_LOCK_SECS) {
    return;
  }
  try {
    const owner = readFileSync(join(lockDirectory, "owner"), "utf8").split(
      "\n",
    )[0];
    const pid = Number(owner);
    if (Number.isSafeInteger(pid) && pid > 0 && ownerIsAlive(pid)) return;
  } catch {
    // An interrupted process may not have written an owner.
  }
  try {
    rmSync(lockDirectory, { recursive: true, force: true });
  } catch {
    // another process may have cleared it
  }
}

function lockAgeSeconds(lockDirectory: string): number {
  try {
    const text = readFileSync(join(lockDirectory, "owner"), "utf8");
    const stamp = Number.parseInt(text.split("\n")[1] ?? "", 10);
    if (Number.isFinite(stamp) && stamp > 0) {
      return Math.floor(Date.now() / 1000) - stamp;
    }
  } catch {
    // fall through to directory mtime
  }
  try {
    return Math.floor((Date.now() - statSync(lockDirectory).mtimeMs) / 1000);
  } catch {
    return 0;
  }
}

function ownerIsAlive(pid: number): boolean {
  try {
    process.kill(pid, 0);
    return true;
  } catch (error) {
    return (error as NodeJS.ErrnoException).code !== "ESRCH";
  }
}
