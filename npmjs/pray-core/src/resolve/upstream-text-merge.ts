import { type Edit, type LineRange, lineEdits } from "./upstream-diff.js";

const MAX_EXCERPT_BYTES = 160;
const utf8 = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true });

export function mergeText(
  baseBytes: Buffer,
  upstreamBytes: Buffer,
  localBytes: Buffer,
  reportConflict = true,
): Buffer | string | undefined {
  const base = lines(baseBytes);
  const upstream = lines(upstreamBytes);
  const local = lines(localBytes);
  if (!base || !upstream || !local) return undefined;

  const upstreamEdits = lineEdits(base, upstream);
  const localEdits = lineEdits(base, local);
  if (!upstreamEdits || !localEdits)
    return "text merge exceeded its edit budget";

  const merged: string[] = [];
  let cursor = 0;
  let upstreamIndex = 0;
  let localIndex = 0;
  const append = (side: string[], edit: Edit) => {
    merged.push(base.slice(cursor, edit.base.start).join(""));
    merged.push(side.slice(edit.side.start, edit.side.end).join(""));
    cursor = edit.base.end;
  };
  while (
    upstreamIndex < upstreamEdits.length &&
    localIndex < localEdits.length
  ) {
    const upstreamEdit = upstreamEdits[upstreamIndex]!;
    const localEdit = localEdits[localIndex]!;
    if (
      sameRange(upstreamEdit.base, localEdit.base) &&
      upstream
        .slice(upstreamEdit.side.start, upstreamEdit.side.end)
        .join("") ===
        local.slice(localEdit.side.start, localEdit.side.end).join("")
    ) {
      append(upstream, upstreamEdit);
      upstreamIndex++;
      localIndex++;
    } else if (overlaps(upstreamEdit.base, localEdit.base)) {
      return reportConflict
        ? describeConflict(base, upstream, local, upstreamEdit, localEdit)
        : undefined;
    } else if (precedes(upstreamEdit.base, localEdit.base)) {
      append(upstream, upstreamEdit);
      upstreamIndex++;
    } else {
      append(local, localEdit);
      localIndex++;
    }
  }
  for (const edit of upstreamEdits.slice(upstreamIndex)) append(upstream, edit);
  for (const edit of localEdits.slice(localIndex)) append(local, edit);
  merged.push(base.slice(cursor).join(""));
  return Buffer.from(merged.join(""));
}

function lines(bytes: Buffer): string[] | undefined {
  if (bytes.includes(0)) return undefined;
  try {
    return utf8.decode(bytes).match(/[^\n]*\n|[^\n]+$/g) ?? [];
  } catch {
    return undefined;
  }
}

function sameRange(first: LineRange, second: LineRange): boolean {
  return first.start === second.start && first.end === second.end;
}

function overlaps(first: LineRange, second: LineRange): boolean {
  return (
    (first.start === first.end && sameRange(first, second)) ||
    (first.start < second.end && second.start < first.end)
  );
}

function precedes(first: LineRange, second: LineRange): boolean {
  return (
    first.start < second.start ||
    (first.start === second.start && first.end < second.end)
  );
}

function describeConflict(
  base: string[],
  upstream: string[],
  local: string[],
  upstreamEdit: Edit,
  localEdit: Edit,
): string {
  const baseRange = {
    start: Math.min(upstreamEdit.base.start, localEdit.base.start),
    end: Math.max(upstreamEdit.base.end, localEdit.base.end),
  };
  return `base lines ${describe(baseRange)}, upstream lines ${describe(upstreamEdit.side)}, local lines ${describe(localEdit.side)}; base: ${excerpt(base, baseRange)}, upstream: ${excerpt(upstream, upstreamEdit.side)}, local: ${excerpt(local, localEdit.side)}`;
}

function excerpt(lines: readonly string[], range: LineRange): string {
  let prefix = "";
  let remaining = MAX_EXCERPT_BYTES;
  for (let index = range.start; index < range.end; index++) {
    const line = lines[index]!;
    if (line.length <= remaining && Buffer.byteLength(line) <= remaining) {
      prefix += line;
      remaining -= Buffer.byteLength(line);
      continue;
    }
    const bounded = line.slice(0, remaining);
    for (const character of bounded) {
      const bytes = Buffer.byteLength(character);
      if (bytes > remaining || /^[\ud800-\udfff]$/.test(character)) break;
      prefix += character;
      remaining -= bytes;
    }
    return `${escapeDisplayControls(JSON.stringify(prefix))}...`;
  }
  return escapeDisplayControls(JSON.stringify(prefix));
}

export function escapeDisplayControls(text: string): string {
  return text.replace(
    /[\p{Cc}\u2028-\u202e\u2066-\u2069]/gu,
    (character) =>
      `\\u${character.charCodeAt(0).toString(16).padStart(4, "0")}`,
  );
}

function describe(range: LineRange): string {
  const first = range.start + 1;
  if (range.start === range.end) return `before ${first}`;
  return first === range.end ? String(first) : `${first}-${range.end}`;
}
