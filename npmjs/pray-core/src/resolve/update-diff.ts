import { isUtf8 } from "node:buffer";
import type { ResolvedPackage } from "./types.js";
import { displayActions } from "./update-plan.js";
import { type LineRange, lineEdits } from "./upstream-diff.js";
import { escapeDisplayControls } from "./upstream-text-merge.js";

const limit = 64 * 1024;
export function updateDiff(project: {
  packages: Pick<ResolvedPackage, "gitForkChanges">[];
}) {
  let output = "",
    omitted = 0;
  const offsets: number[] = [];
  for (const entry of project.packages) {
    const changes = entry.gitForkChanges;
    if (!changes) continue;
    for (const { path, action } of displayActions(changes)) {
      if (action === "kept") continue;
      const budget = limit - Buffer.byteLength(output);
      const diff =
        offsets.length < 20
          ? fileDiff(
              path,
              action,
              changes.before.get(path),
              changes.after.get(path),
              budget,
            )
          : undefined;
      if (diff && Buffer.byteLength(diff) <= budget) {
        offsets.push(output.length);
        output += diff;
      } else omitted++;
    }
  }
  while (omitted) {
    const note = `${omitted} file diffs omitted\n`;
    if (Buffer.byteLength(output + note) <= limit) return output + note;
    output = output.slice(0, offsets.pop());
    omitted++;
  }
  return output;
}

function fileDiff(
  name: string,
  action: string,
  before: Buffer | undefined,
  after: Buffer | undefined,
  budget: number,
) {
  const path = escapeDisplayControls(name);
  if (
    [before, after].some(
      (bytes) => bytes && (!isUtf8(bytes) || bytes.includes(0)),
    )
  )
    return `Binary file ${path}: ${action}\n`;
  let output = `--- ${before ? `a/${path}` : "/dev/null"}\n+++ ${after ? `b/${path}` : "/dev/null"}\n`;
  const [offset, left, right] = changedLines(before, after);
  if (left.length > limit || right.length > limit) return undefined;
  const edits = lineEdits(left, right);
  const changes = edits?.length
    ? edits
    : [
        {
          base: { start: 0, end: left.length },
          side: { start: 0, end: right.length },
        },
      ];
  for (const { base, side } of changes) {
    output += `@@ -${range(base, offset)} +${range(side, offset)} @@\n`;
    for (const [sign, lines, span] of [
      ["-", left, base],
      ["+", right, side],
    ] as const) {
      for (let i = span.start; i < span.end; i++) {
        const line = lines[i] ?? "";
        if (output.length + line.length > budget) return undefined;
        output += `${sign}${escapeDisplayControls(line.endsWith("\n") ? line.slice(0, -1) : line)}\n`;
        if (!line.endsWith("\n")) output += "\\ No newline at end of file\n";
      }
    }
  }
  return output;
}

function changedLines(before?: Buffer, after?: Buffer) {
  const a = before?.toString("utf8") ?? "";
  const b = after?.toString("utf8") ?? "";
  let offset = 0,
    start = 0,
    suffix = 0;
  if (a.length > limit || b.length > limit) {
    const length = Math.min(a.length, b.length);
    for (let i = 0; i < length && a[i] === b[i]; i++) {
      if (a[i] === "\n") {
        start = i + 1;
        offset++;
      }
    }
    for (let n = 1; n <= length - start && a.at(-n) === b.at(-n); n++) {
      if (
        (n === a.length || a.at(-n - 1) === "\n") &&
        (n === b.length || b.at(-n - 1) === "\n")
      )
        suffix = n;
    }
  }
  return [
    offset,
    splitLines(a.slice(start, a.length - suffix)),
    splitLines(b.slice(start, b.length - suffix)),
  ] as const;
}

function splitLines(text: string) {
  const lines: string[] = [];
  let start = 0;
  while (start < text.length && lines.length <= limit) {
    const newline = text.indexOf("\n", start);
    const end = newline === -1 ? text.length : newline + 1;
    lines.push(text.slice(start, end));
    start = end;
  }
  return lines;
}
function range({ start, end }: LineRange, offset: number) {
  return `${offset + start + Number(start !== end)},${end - start}`;
}
