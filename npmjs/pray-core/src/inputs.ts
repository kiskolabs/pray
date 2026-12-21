import { PrayError } from "./errors.js";
import { compile, matches } from "./input-pattern.js";
import type { LiteralValue } from "./literal/types.js";
import type { Definitions, PackageSpec } from "./package-spec/types.js";
import { isPraySymbolKey } from "./substitute.js";

type Scalar = string | number | boolean;
export type Binds = Record<string, Scalar | Scalar[]>;
export type { Definitions } from "./package-spec/types.js";
export function data(literal: LiteralValue): unknown {
  switch (literal.kind) {
    case "null":
      return null;
    case "array":
      return literal.value.map(data);
    case "map":
      return Object.fromEntries(
        [...literal.value].map(([key, v]) => [key, data(v)]),
      );
    default:
      return literal.value;
  }
}
export function argument(value: unknown): value is Scalar | Scalar[] {
  return (Array.isArray(value) ? value : [value]).every(
    (item) =>
      typeof item === "string" ||
      typeof item === "boolean" ||
      (typeof item === "number" &&
        Number.isInteger(item) &&
        item >= -2147483648 &&
        item <= 2147483647),
  );
}

const builtins = ["String", "Boolean", "Int", "Email", "Url"];
function name(value: unknown): value is string {
  return typeof value === "string" && /^[A-Za-z_][A-Za-z0-9_]*$/.test(value);
}
function fields(value: Record<string, unknown>, ...keys: string[]) {
  return Object.entries(value).every(([key, v]) =>
    key === "summary" ? typeof v === "string" : keys.includes(key),
  );
}
function scalarType(types: Definitions, type: unknown) {
  if (!name(type)) return false;
  return Object.hasOwn(types, type)
    ? types[type]?.kind !== "list"
    : builtins.includes(type);
}
function element(type: string) {
  return /^\[([A-Za-z_][A-Za-z0-9_]*)!?\]$/.exec(type)?.[1];
}
function validType(
  types: Definitions,
  key: string,
  def: Record<string, unknown>,
) {
  if (!name(key) || ["String", "Boolean", "Int"].includes(key)) return false;
  switch (def.kind) {
    case "enum":
      return (
        fields(def, "kind", "values") &&
        Array.isArray(def.values) &&
        def.values.length > 0 &&
        def.values.every(name) &&
        new Set(def.values).size === def.values.length
      );
    case "list":
      return (
        fields(def, "kind", "of", "join") &&
        scalarType(types, def.of) &&
        (!("join" in def) || typeof def.join === "string")
      );
    case "scalar": {
      const min = def.min_length === undefined ? 0 : def.min_length;
      const max = def.max_length === undefined ? 2147483647 : def.max_length;
      return (
        fields(def, "kind", "base", "pattern", "min_length", "max_length") &&
        typeof def.base === "string" &&
        builtins.includes(def.base) &&
        typeof min === "number" &&
        typeof max === "number" &&
        Number.isInteger(min) &&
        Number.isInteger(max) &&
        min >= 0 &&
        min <= max &&
        max <= 2147483647 &&
        (!("pattern" in def) || compile(def.pattern))
      );
    }
    default:
      return false;
  }
}
function record(value: unknown) {
  return !!value && typeof value === "object" && !Array.isArray(value);
}
export function validateInputs(spec: PackageSpec) {
  const types = spec.types ?? {};
  for (const [key, def] of Object.entries(types)) {
    if (!record(def) || !validType(types, key, def))
      throw PrayError.parse("prayspec", `${spec.name} invalid type ${key}`);
  }
  for (const [key, input] of Object.entries(spec.inputs ?? {})) {
    const type = input?.type === undefined ? "String" : input.type;
    const item = typeof type === "string" ? element(type) : undefined;
    if (
      !isPraySymbolKey(key) ||
      !record(input) ||
      !fields(input, "type", "default", "required") ||
      ("required" in input && typeof input.required !== "boolean") ||
      typeof type !== "string" ||
      !(item
        ? scalarType(types, item)
        : builtins.includes(type) || Object.hasOwn(types, type))
    ) {
      throw PrayError.parse(
        "prayspec",
        `${spec.name} invalid input ${key} type ${String(type)}`,
      );
    }
    if (
      "default" in input &&
      renderValue(types, type, input.default) === undefined
    )
      throw PrayError.render(
        `${spec.name} invalid default for ${key}, expected ${type}`,
      );
  }
  for (const [name, entry] of spec.exports) {
    const keys = entry.inputs;
    if (
      Boolean(keys) !== Boolean(spec.inputs || spec.types) ||
      (keys &&
        (keys.length !== new Set(keys).size ||
          keys.some((k) => !Object.hasOwn(spec.inputs ?? {}, k))))
    )
      throw PrayError.parse(
        "prayspec",
        `${spec.name} invalid inputs for export ${name}`,
      );
  }
}

function base(type: unknown, value: Scalar): string | undefined {
  if (
    (type === "Int" && typeof value === "number") ||
    (type === "Boolean" && typeof value === "boolean")
  )
    return String(value);
  if (typeof value !== "string") return;
  if (
    type === "String" ||
    (type === "Email" && /^[!-?A-~]+@[!-?A-~]+$/.test(value)) ||
    (type === "Url" && /^https?:\/\/(?![/?#])[!-~]+$/.test(value))
  )
    return value;
  return;
}
function scalar(types: Definitions, type: string, value: Scalar) {
  if (!Object.hasOwn(types, type)) return base(type, value);
  const def = types[type]!;
  if (Array.isArray(def.values))
    return def.values.includes(value) ? String(value) : undefined;
  const text = base(def.base, value);
  if (text === undefined) return;
  const length = Array.from(text).length;
  if (
    length < Number(def.min_length ?? 0) ||
    length > Number(def.max_length ?? Infinity) ||
    (def.pattern && !matches(def.pattern, text))
  )
    return;
  return text;
}
export function renderValue(
  types: Definitions,
  type: string,
  value: unknown,
): string | undefined {
  if (!argument(value)) return;
  const def = Object.hasOwn(types, type) ? types[type] : undefined;
  const item = element(type) ?? def?.of;
  if (typeof item !== "string")
    return Array.isArray(value) ? undefined : scalar(types, type, value);
  if (!Array.isArray(value)) return;
  const parts = value.map((v) => scalar(types, item, v));
  if (parts.includes(undefined)) return;
  if (typeof def?.join !== "string") return JSON.stringify(value);
  const utf8 = new TextEncoder();
  let bytes = utf8.encode(def.join).length * Math.max(0, parts.length - 1);
  for (const part of parts) bytes += utf8.encode(part).length;
  if (bytes > 8 * 1024 * 1024) return;
  return parts.join(def.join);
}
