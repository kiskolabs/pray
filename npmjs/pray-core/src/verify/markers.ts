import { checksumManagedBodyLineRefs } from "../hashing.js";

export function markerPositions(
  lines: string[],
):
  | Map<string, { openLine: number; closeLine: number; checksum: string }>
  | undefined {
  const markers = new Map<
    string,
    { openLine: number; closeLine: number; checksum: string }
  >();
  let active: { id: string; openLine: number; body: string[] } | undefined;

  for (let index = 0; index < lines.length; index += 1) {
    const line = lines[index]!;
    const parsed = parseMarker(line);
    if (!parsed) {
      active?.body.push(line);
      continue;
    }
    if (parsed === true) {
      continue;
    }
    if (!active) {
      if (markers.has(parsed)) return undefined;
      active = { id: parsed, openLine: index + 1, body: [] };
      continue;
    }
    if (active.id !== parsed) return undefined;
    markers.set(active.id, {
      openLine: active.openLine,
      closeLine: index + 1,
      checksum: checksumManagedBodyLineRefs(active.body),
    });
    active = undefined;
  }

  return active ? undefined : markers;
}

function parseMarker(line: string): string | true | undefined {
  const trimmed = line.trim();
  if (!trimmed.startsWith("<!-- pray:") || !trimmed.endsWith(" -->")) {
    return undefined;
  }
  const id = trimmed.slice("<!-- pray:".length, -" -->".length);
  if (id === "0 ignore-comments") {
    return true;
  }
  if (/^[a-z0-9]+$/.test(id)) {
    return id;
  }
  return undefined;
}

export function markerError(target: string) {
  return {
    kind: "verify_error",
    message:
      "Repair duplicate, nested or unmatched managed markers in " +
      target +
      " before retrying.",
  };
}
