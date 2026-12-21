import { PrayError } from "./errors.js";

export function isPraySymbolKey(key: string) {
  return /^[A-Za-z0-9._/-]+$/.test(key);
}
export function expand(text: string, lookup: (key: string) => string): string {
  return text.replace(
    /\(\((literal:)?pray:(?:([A-Za-z0-9._/-]+)\)\))?/g,
    (_, literal, key) => {
      if (!key)
        throw PrayError.render("invalid or unclosed ((pray:...) placeholder");
      return literal ? "((pray:" + key + "))" : lookup(key);
    },
  );
}
export function substitutePraySymbols(
  text: string,
  symbols: Record<string, string> | Map<string, string>,
) {
  const lookup =
    symbols instanceof Map ? symbols : new Map(Object.entries(symbols));
  return expand(text, (key) => {
    const value = lookup.get(key);
    if (value === undefined)
      throw PrayError.render(
        "unknown pray symbol `" + key + "`; declare it in `pray do ... end`",
      );
    return value;
  });
}
