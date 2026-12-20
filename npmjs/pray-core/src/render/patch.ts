import { checksumManagedSpanContent } from "../hashing.js";
import type { ManagedSpanRecord } from "../lockfile/types.js";

type Segment =
  | { kind: "text"; text: string }
  | { kind: "managed"; id: string; body: string; text: string };

export function patchRenderedContent(
  existing: string,
  fresh: string,
  retired: ReadonlyMap<string, string> = new Map(),
): string {
  const freshSegments = splitSegments(fresh);
  const freshManaged = new Set<string>();
  freshSegments.forEach((segment) => {
    if (segment.kind === "managed") freshManaged.add(segment.id);
  });
  const original = splitSegments(existing);
  const existingSegments = original.filter((segment) => {
    if (segment.kind !== "managed" || freshManaged.has(segment.id)) return true;
    const expected = retired.get(segment.id);
    return (
      expected === undefined ||
      checksumManagedSpanContent(segment.body) !== expected
    );
  });
  const existingIds = new Set(
    existingSegments.filter((s) => s.kind === "managed").map((s) => s.id),
  );
  const slots: number[] = [];
  let last = 0;
  freshSegments.forEach((part, index) => {
    if (part.kind !== "managed") return;
    if (existingIds.has(part.id)) slots.push(index);
    last = index;
  });
  if (!slots.length) {
    const header = freshSegments[0];
    const layout =
      header?.kind === "text" &&
      existing.startsWith(header.text) &&
      original.some((segment) => segment.kind === "managed")
        ? fresh.slice(header.text.length)
        : fresh;
    return replaceLayout(layout, existingSegments, original);
  }

  slots[slots.length - 1] = last;
  let slot = 0;
  let cursor = 0;
  let output = "";
  for (const [index, segment] of existingSegments.entries()) {
    if (segment.kind === "text" || !freshManaged.has(segment.id)) {
      output += segment.text;
      continue;
    }
    const end = slots[slot++];
    if (end === undefined) return existing;
    const gap = freshSegments[cursor]!;
    const previous = existingSegments[index - 1];
    if (
      gap.kind === "text" &&
      (cursor === 0
        ? slots.length === freshManaged.size || existing.startsWith(gap.text)
        : previous?.kind !== "managed" || !freshManaged.has(previous.id))
    )
      cursor++;
    while (cursor <= end) output += freshSegments[cursor++]!.text;
  }
  return output;
}

function replaceLayout(
  fresh: string,
  segments: Segment[],
  original: Segment[],
): string {
  const first = original.findIndex((segment) => segment.kind === "managed");
  if (first < 0) return fresh;
  const parts = segments.map((segment) => segment.text);
  parts.splice(first, 0, fresh);
  return parts.join("");
}

export function relocateManagedSpans(
  content: string,
  spans: ManagedSpanRecord[],
): ManagedSpanRecord[] {
  const positions = markerPositions(linesOf(content));
  return spans.map((span) => {
    const position = positions.get(span.id);
    return position
      ? { ...span, open_line: position[0], close_line: position[1] }
      : span;
  });
}

function splitSegments(content: string): Segment[] {
  const lines = content.split(/(?<=\n)/);
  const segments: Segment[] = [];
  let text = "";
  for (let index = 0; index < lines.length; index += 1) {
    const id = markerId(lines[index] ?? "");
    const close = id ? findClosingMarker(lines, index + 1, id) : undefined;
    if (id && close !== undefined) {
      if (text) segments.push({ kind: "text", text });
      text = "";
      const body = lines.slice(index + 1, close).join("");
      const raw = lines.slice(index, close + 1).join("");
      segments.push({ kind: "managed", id, body, text: raw });
      index = close;
    } else {
      text += lines[index];
    }
  }
  if (text) segments.push({ kind: "text", text });
  return segments;
}

function linesOf(content: string): string[] {
  if (!content) return [];
  const lines = content.split(/\r?\n/);
  if (content.endsWith("\n")) lines.pop();
  return lines;
}

function findClosingMarker(
  lines: string[],
  start: number,
  id: string,
): number | undefined {
  for (let index = start; index < lines.length; index += 1) {
    if (markerId(lines[index] ?? "") === id) return index;
  }
  return undefined;
}

function markerPositions(lines: string[]): Map<string, [number, number]> {
  const positions = new Map<string, [number, number]>();
  let active: [string, number] | undefined;
  lines.forEach((line, index) => {
    const id = markerId(line);
    if (!id || !/^[a-z0-9]+$/.test(id)) return;
    if (!active) active = [id, index + 1];
    else if (active[0] === id) {
      positions.set(id, [active[1], index + 1]);
      active = undefined;
    }
  });
  return positions;
}

function markerId(line: string): string | undefined {
  const match = /^<!-- pray:(.+) -->$/.exec(line.trim());
  const id = match?.[1];
  return id && id !== "0 ignore-comments" ? id : undefined;
}
