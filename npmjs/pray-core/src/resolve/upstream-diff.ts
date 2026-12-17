export interface LineRange {
  start: number;
  end: number;
}

export interface Edit {
  base: LineRange;
  side: LineRange;
}

export function lineEdits(base: string[], side: string[]): Edit[] | undefined {
  const limit = Math.min(base.length, side.length);
  let prefix = 0;
  while (prefix < limit && base[prefix] === side[prefix]) prefix++;
  let suffix = 0;
  while (
    suffix < limit - prefix &&
    base[base.length - 1 - suffix] === side[side.length - 1 - suffix]
  ) {
    suffix++;
  }
  const baseEnd = base.length - suffix;
  const sideEnd = side.length - suffix;
  if (prefix === baseEnd && prefix === sideEnd) return [];
  if (prefix === baseEnd || prefix === sideEnd) {
    return [
      {
        base: { start: prefix, end: baseEnd },
        side: { start: prefix, end: sideEnd },
      },
    ];
  }
  return shortestEdits(
    base.slice(prefix, baseEnd),
    side.slice(prefix, sideEnd),
    prefix,
  );
}

function shortestEdits(
  base: string[],
  side: string[],
  offset: number,
): Edit[] | undefined {
  // The Myers trace grows with edit distance, including when there are few common lines.
  const maxDistance = Math.min(1024, base.length + side.length);
  const trace: Int32Array[] = [];
  for (let distance = 0; distance <= maxDistance; distance++) {
    const previous = trace.at(-1);
    const frontier = new Int32Array(distance + 1);
    for (let index = 0; index <= distance; index++) {
      let baseLine = previous ? furthestBase(previous, index) : 0;
      let sideLine = baseLine - (2 * index - distance);
      while (
        baseLine < base.length &&
        sideLine < side.length &&
        base[baseLine] === side[sideLine]
      ) {
        baseLine++;
        sideLine++;
      }
      if (baseLine === base.length && sideLine === side.length) {
        return backtrack(trace, baseLine, sideLine, offset);
      }
      frontier[index] = baseLine;
    }
    trace.push(frontier);
  }
  return undefined;
}

function takesInsertion(previous: Int32Array, index: number): boolean {
  return (
    index === 0 ||
    (index < previous.length && previous[index - 1]! < previous[index]!)
  );
}

function furthestBase(previous: Int32Array, index: number): number {
  return takesInsertion(previous, index)
    ? previous[index]!
    : previous[index - 1]! + 1;
}

function backtrack(
  trace: Int32Array[],
  base: number,
  side: number,
  offset: number,
): Edit[] {
  const edits: Edit[] = [];
  for (let distance = trace.length; distance > 0; distance--) {
    const previous = trace[distance - 1]!;
    const index = (base - side + distance) / 2;
    const insertion = takesInsertion(previous, index);
    const previousIndex = insertion ? index : index - 1;
    base = previous[previousIndex]!;
    side = base - (2 * previousIndex - distance + 1);
    const baseStart = base + offset;
    const sideStart = side + offset;
    const baseEnd = baseStart + (insertion ? 0 : 1);
    const sideEnd = sideStart + (insertion ? 1 : 0);
    const next = edits.at(-1);
    if (next && next.base.start === baseEnd && next.side.start === sideEnd) {
      next.base.start = baseStart;
      next.side.start = sideStart;
    } else {
      edits.push({
        base: { start: baseStart, end: baseEnd },
        side: { start: sideStart, end: sideEnd },
      });
    }
  }
  return edits.reverse();
}
