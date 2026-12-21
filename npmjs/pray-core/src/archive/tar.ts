import {
  closeSync,
  fstatSync,
  mkdirSync,
  openSync,
  readSync,
  writeFileSync,
} from "node:fs";
import { dirname, join } from "node:path";
import { PrayError } from "../errors.js";
import {
  MAX_ARCHIVE_ENTRIES,
  MAX_ARCHIVE_ENTRY_BYTES,
  MAX_ARCHIVE_TOTAL_BYTES,
} from "../resource-limits.js";
import { validateArchiveMemberPath } from "./path-safety.js";

const TAR_BLOCK_BYTES = 512;

export function validateTarArchive(bytes: Buffer): void {
  walkTarArchive(bytes);
}

export function extractTarArchive(
  bytes: Buffer | number,
  outputDirectory: string,
): void {
  mkdirSync(outputDirectory, { recursive: true });
  walkTarArchive(bytes, outputDirectory);
}

function readAt(
  source: Buffer | number,
  offset: number,
  size: number,
  scratch?: Buffer,
): Buffer {
  if (typeof source !== "number") return source.subarray(offset, offset + size);
  const bytes = scratch?.subarray(0, size) ?? Buffer.allocUnsafe(size);
  let done = 0;
  while (done < size) {
    const n = readSync(source, bytes, done, size - done, offset + done);
    if (!n) throw PrayError.integrity("truncated package archive entry");
    done += n;
  }
  return bytes;
}

function copyMember(
  source: Buffer | number,
  start: number,
  end: number,
  path: string,
  scratch: Buffer,
): void {
  if (typeof source !== "number") {
    writeFileSync(path, source.subarray(start, end), { flag: "wx" });
    return;
  }
  const output = openSync(path, "wx");
  try {
    for (let offset = start; offset < end; offset += scratch.length) {
      writeFileSync(
        output,
        readAt(source, offset, Math.min(scratch.length, end - offset), scratch),
      );
    }
  } finally {
    closeSync(output);
  }
}

function walkTarArchive(
  bytes: Buffer | number,
  outputDirectory?: string,
): void {
  const length =
    typeof bytes === "number" ? fstatSync(bytes).size : bytes.length;
  const paths = new Set<string>();
  let offset = 0;
  let entryCount = 0;
  let totalBytes = 0;
  const scratch = Buffer.allocUnsafe(
    typeof bytes === "number" ? Math.min(length, 256 * 1024) : 0,
  );
  let pendingPath: string | undefined;

  while (offset + TAR_BLOCK_BYTES <= length) {
    const header = readAt(bytes, offset, TAR_BLOCK_BYTES);
    if (header.every((byte) => byte === 0)) return;
    verifyChecksum(header);
    const size = parseOctal(header.subarray(124, 136), "entry size");
    const dataStart = offset + TAR_BLOCK_BYTES;
    const dataEnd = dataStart + size;
    if (dataEnd > length) {
      throw PrayError.integrity("truncated package archive entry");
    }
    const type = String.fromCharCode(header[156] ?? 0);
    if (type === "g" || type === "x") {
      const path = paxPath(bytes, dataStart, dataEnd);
      if (type === "x") pendingPath = path;
    } else if (type === "L") {
      pendingPath = cString(readAt(bytes, dataStart, size)).replace(/\n$/, "");
    } else {
      const rawPath = pendingPath ?? tarHeaderPath(header);
      pendingPath = undefined;
      if (type === "5" && (rawPath === "." || rawPath === "./")) {
        offset =
          dataStart + Math.ceil(size / TAR_BLOCK_BYTES) * TAR_BLOCK_BYTES;
        continue;
      }
      const path = validateArchiveMemberPath(rawPath);
      if (basenameStartsWithAppleDouble(path)) {
        offset =
          dataStart + Math.ceil(size / TAR_BLOCK_BYTES) * TAR_BLOCK_BYTES;
        continue;
      }
      if (type === "5") {
        if (outputDirectory !== undefined) {
          mkdirSync(extractedDestination(outputDirectory, path), {
            recursive: true,
          });
        }
      } else {
        if (type !== "0" && type !== "\0") {
          throw PrayError.integrity("unsupported package archive entry type");
        }
        entryCount += 1;
        if (entryCount > MAX_ARCHIVE_ENTRIES) {
          throw PrayError.integrity(
            `package archive exceeds ${MAX_ARCHIVE_ENTRIES} entries`,
          );
        }
        if (paths.has(path)) {
          throw PrayError.integrity(`duplicate package archive path: ${path}`);
        }
        paths.add(path);
        if (size > MAX_ARCHIVE_ENTRY_BYTES) {
          throw PrayError.integrity(
            `package archive entry exceeds ${MAX_ARCHIVE_ENTRY_BYTES} bytes: ${path}`,
          );
        }
        totalBytes += size;
        if (totalBytes > MAX_ARCHIVE_TOTAL_BYTES) {
          throw PrayError.integrity(
            `package archive exceeds ${MAX_ARCHIVE_TOTAL_BYTES} decompressed bytes`,
          );
        }
        if (outputDirectory !== undefined) {
          const destination = extractedDestination(outputDirectory, path);
          mkdirSync(dirname(destination), { recursive: true });
          copyMember(bytes, dataStart, dataEnd, destination, scratch);
        }
      }
    }
    offset = dataStart + Math.ceil(size / TAR_BLOCK_BYTES) * TAR_BLOCK_BYTES;
  }
  throw PrayError.integrity("package archive is missing its end marker");
}

function extractedDestination(outputDirectory: string, path: string): string {
  const destination = join(outputDirectory, path);
  if (
    destination !== outputDirectory &&
    !destination.startsWith(`${outputDirectory}/`) &&
    !destination.startsWith(`${outputDirectory}\\`)
  ) {
    throw PrayError.integrity(`package path escapes package root: ${path}`);
  }
  return destination;
}

function basenameStartsWithAppleDouble(path: string): boolean {
  const parts = path.split(/[/\\]/);
  const basename = parts[parts.length - 1] ?? "";
  return basename.startsWith("._");
}

function verifyChecksum(header: Buffer): void {
  // The checksum field is eight bytes. Writers fill it differently: six octal
  // digits then NUL and space, seven digits then NUL, or space padding. Read the
  // whole field and let parseOctal strip the terminator.
  const stored = parseOctal(header.subarray(148, 156), "checksum");
  let sum = 0;
  for (let index = 0; index < header.length; index += 1) {
    sum += index >= 148 && index < 156 ? 32 : (header[index] ?? 0);
  }
  if (sum !== stored) {
    throw PrayError.integrity("invalid package archive checksum");
  }
}

function tarHeaderPath(header: Buffer): string {
  const name = cString(header.subarray(0, 100));
  const prefix = cString(header.subarray(345, 500));
  return prefix.length > 0 ? `${prefix}/${name}` : name;
}

function cString(bytes: Buffer): string {
  const end = bytes.indexOf(0);
  return new TextDecoder("utf-8", { fatal: true }).decode(
    end >= 0 ? bytes.subarray(0, end) : bytes,
  );
}

function parseOctal(bytes: Buffer, label: string): number {
  const value = cString(bytes).trim();
  if (!/^[0-7]+$/.test(value)) {
    throw PrayError.integrity(`invalid package archive ${label}`);
  }
  const parsed = Number.parseInt(value, 8);
  if (!Number.isSafeInteger(parsed)) {
    throw PrayError.integrity(`invalid package archive ${label}`);
  }
  return parsed;
}

function paxPath(
  source: Buffer | number,
  start: number,
  end: number,
): string | undefined {
  let offset = start;
  let window: Buffer = Buffer.alloc(0);
  function byte(position: number): number {
    if (position >= offset + window.length) {
      offset = position;
      window = readAt(source, position, Math.min(4096, end - position));
    }
    return window[position - offset] ?? -1;
  }
  const invalid = () =>
    PrayError.integrity("invalid package archive pax header");
  let cursor = start;
  let path: string | undefined;
  while (cursor < end) {
    const record = cursor;
    let length = 0;
    while (cursor < end && byte(cursor) !== 32) {
      const digit = byte(cursor++) - 48;
      if (digit < 0 || digit > 9) throw invalid();
      length = length * 10 + digit;
      if (length > end - record) throw invalid();
    }
    const last = record + length - 1;
    const keyStart = ++cursor;
    let key = "";
    while (cursor < last && byte(cursor) !== 61) {
      if (key.length < "GNU.sparse.".length)
        key += String.fromCharCode(byte(cursor));
      cursor++;
    }
    if (cursor === keyStart || cursor >= last || byte(last) !== 10)
      throw invalid();
    if (key === "GNU.sparse.") {
      throw PrayError.integrity("unsupported sparse package entry");
    }
    if (key === "path") {
      const value = readAt(source, cursor + 1, last - cursor - 1);
      try {
        path = new TextDecoder("utf-8", { fatal: true }).decode(value);
      } catch {
        throw PrayError.integrity("invalid package archive path encoding");
      }
    }
    cursor = last + 1;
  }
  return path;
}
