import { type Edit, type LineRange, lineEdits } from "./upstream-diff.js";

const utf8 = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true });

export function mergeText(
  baseBytes: Buffer,
  upstreamBytes: Buffer,
  localBytes: Buffer,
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
      return describeConflict(upstreamEdit, localEdit);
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

function describeConflict(upstream: Edit, local: Edit): string {
  const base = {
    start: Math.min(upstream.base.start, local.base.start),
    end: Math.max(upstream.base.end, local.base.end),
  };
  return `base lines ${describe(base)}, upstream lines ${describe(upstream.side)}, local lines ${describe(local.side)}`;
}

function describe(range: LineRange): string {
  const first = range.start + 1;
  if (range.start === range.end) return `before ${first}`;
  return first === range.end ? String(first) : `${first}-${range.end}`;
}
