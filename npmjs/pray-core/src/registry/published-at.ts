import { PrayError } from "../errors.js";

function invalid(): never {
  throw PrayError.integrity(
    "registry published_at must be whole UTC Unix seconds",
  );
}

// Node 20 cannot expose a numeric token's source in a JSON reviver.
// Skip complete strings, including quoted examples in descriptions.
export function checkTimestampTokens(text: string): void {
  for (const match of text.matchAll(
    /("(?:[^"\\]|\\.)*")\s*(?::\s*(-?[\d.eE+-]+))?/g,
  )) {
    if (
      match[2] &&
      /[.eE]/.test(match[2]) &&
      JSON.parse(match[1]!) === "published_at"
    )
      invalid();
  }
}

export function publishTimestampFromValue(value: unknown): number | undefined {
  if (value == null) return undefined;
  let timestamp = value;
  if (typeof value === "string") {
    if (/^\d+$/.test(value)) timestamp = Number(value);
    else {
      const match =
        /^(\d{4}-\d\d-\d\d)T([01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d+)?(?:Z|[+-](?:[01]\d|2[0-3]):[0-5]\d)$/.exec(
          value,
        );
      if (!match) invalid();
      const date = new Date(match[1]!);
      if (
        !Number.isFinite(date.getTime()) ||
        !date.toISOString().startsWith(match[1]!)
      )
        invalid();
      timestamp = Math.floor(Date.parse(value) / 1000);
    }
  }
  if (
    typeof timestamp !== "number" ||
    !Number.isSafeInteger(timestamp) ||
    timestamp < 0 ||
    timestamp > 253_402_300_799
  )
    invalid();
  return timestamp;
}
