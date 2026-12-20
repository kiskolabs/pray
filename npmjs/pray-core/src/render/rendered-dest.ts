import { closeSync, constants, ftruncateSync, writeSync } from "node:fs";
import { TextDecoder } from "node:util";
import { PrayError } from "../errors.js";
import type { Lockfile } from "../lockfile/types.js";
import { replaceProjectFile } from "../transaction/hooks.js";
import { checkSpans } from "./conflict.js";
import {
  createBytes,
  destinationKind,
  openRegular,
  readDestinationBytes,
  readRegularBytes,
} from "./destination-io.js";
import { reconcileRenderedContent } from "./reconcile.js";

function checkedContent(
  existing: string,
  fresh: string,
  retired: ReadonlyMap<string, string>,
  display: string,
  lock: Lockfile | undefined,
) {
  if (!existing || existing === fresh) return fresh;
  if (!lock?.target.some((entry) => entry.outputs.includes(display)))
    throw PrayError.render(
      "Refusing to replace existing " +
        display +
        ". Move it aside and include your notes as a local compose input before retrying.",
    );
  checkSpans(existing, fresh, display, lock);
  return reconcileRenderedContent(existing, fresh, retired);
}

export function layoutRenderedContent(
  path: string,
  display: string,
  fresh: string,
  retired: ReadonlyMap<string, string>,
  lock: Lockfile | undefined,
): string {
  const kind = destinationKind(path);
  if (kind === "missing") return fresh;
  if (kind === "symlink") {
    throw PrayError.render(
      `refusing to write \`${display}\` because it is a symbolic link`,
    );
  }
  if (kind !== "regular") {
    throw PrayError.render(
      `refusing to write \`${display}\`; destination is not a regular file`,
    );
  }
  return checkedContent(
    decodeUtf8(readRegularBytes(path, display)),
    fresh,
    retired,
    display,
    lock,
  );
}

export function writeRenderedContent(
  path: string,
  display: string,
  fresh: string,
  retired: ReadonlyMap<string, string>,
  lock: Lockfile | undefined,
): void {
  if (destinationKind(path) === "missing") {
    createBytes(path, display, Buffer.from(fresh, "utf8"));
    return;
  }
  const descriptor = openRegular(path, display, constants.O_RDWR);
  try {
    const existing = decodeUtf8(readDestinationBytes(descriptor, display));
    const content = checkedContent(existing, fresh, retired, display, lock);
    if (existing === content) return;
    const bytes = Buffer.from(content, "utf8");
    if (replaceProjectFile(path, Buffer.from(existing, "utf8"), bytes)) return;
    ftruncateSync(descriptor, 0);
    writeAll(descriptor, bytes);
  } finally {
    closeSync(descriptor);
  }
}

function decodeUtf8(bytes: Buffer): string {
  try {
    return new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(
      bytes,
    );
  } catch {
    throw PrayError.render("rendered destination is not valid UTF-8");
  }
}

function writeAll(descriptor: number, bytes: Buffer): void {
  let offset = 0;
  while (offset < bytes.length) {
    offset += writeSync(
      descriptor,
      bytes,
      offset,
      bytes.length - offset,
      offset,
    );
  }
}
