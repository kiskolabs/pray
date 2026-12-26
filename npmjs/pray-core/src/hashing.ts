import { createHash } from "node:crypto";

export function sha256Hex(bytes: Uint8Array | string): string {
  return createHash("sha256").update(bytes).digest("hex");
}

export function sha256Prefixed(bytes: Uint8Array | string): string {
  return `sha256:${sha256Hex(bytes)}`;
}

export function sha256Parts(parts: (Uint8Array | string)[]): string {
  const hash = createHash("sha256");
  for (const part of parts) hash.update(part);
  return `sha256:${hash.digest("hex")}`;
}

export function markerId(seed: string): string {
  return sha256Hex(seed).slice(0, 8);
}

export function normalizeLineEndings(text: string): string {
  if (!text.includes("\r")) {
    return text;
  }
  return text.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
}

export function checksumManagedSpanContent(body: string): string {
  const normalized = normalizeLineEndings(body);
  let end = normalized.length;
  while (end > 0 && normalized[end - 1] === "\n") end -= 1;
  return sha256Prefixed(normalized.slice(0, end));
}

export function checksumManagedBodyLineRefs(bodyLines: string[]): string {
  return checksumManagedSpanContent(
    bodyLines.map(normalizeLineEndings).join("\n"),
  );
}
