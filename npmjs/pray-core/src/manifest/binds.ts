import { PrayError } from "../errors.js";
import { argument, type Binds, data } from "../inputs.js";
import {
  parseCall,
  stringFromLiteral,
  stringFromValue,
} from "../literal/call-parser.js";
import { parseLiteral } from "../literal/parser.js";
import { splitSymbolAssignment } from "../literal/statement-surface.js";
import type { StatementReader } from "../literal/statements.js";
import { isPraySymbolKey } from "../substitute.js";
import type { Manifest } from "./types.js";

export function policy(manifest: Manifest, rest: string) {
  const { values, keywords } = parseCall(rest);
  const entry = keywords.get("policy");
  const name = entry && stringFromValue(entry, "manifest");
  if (
    values.length ||
    keywords.size !== 1 ||
    !name ||
    !["legacy", "declared", "strict"].includes(name) ||
    manifest.symbols_policy
  )
    throw PrayError.parse("manifest", "invalid symbols policy");
  manifest.symbols_policy = name;
}

export function readBinds(
  reader: StatementReader,
  binds: Binds,
  exports?: Record<string, Binds>,
) {
  while (true) {
    const statement = reader.nextStatement();
    if (statement === undefined)
      throw PrayError.parse(
        "manifest",
        "missing 'end' for pray/template block",
      );
    if (statement === "end") return;
    if (
      exports &&
      statement.startsWith("export ") &&
      statement.endsWith(" do")
    ) {
      const name = stringFromLiteral(statement.slice(7, -3).trim(), "manifest");
      exports[name] ??= Object.create(null);
      readBinds(reader, exports[name]!);
      continue;
    }
    const assignment = splitSymbolAssignment(statement);
    if (!assignment)
      throw PrayError.parse(
        "manifest",
        "unsupported statement inside pray/template block",
      );
    const { key, value: valueLiteral } = assignment;
    if (!isPraySymbolKey(key))
      throw PrayError.parse("manifest", "invalid pray symbol key " + key);
    if (Object.hasOwn(binds, key))
      throw PrayError.parse("manifest", "duplicate pray symbol " + key);
    const value = data(parseLiteral(valueLiteral));
    if (!argument(value))
      throw PrayError.parse("manifest", "invalid bind for " + key);
    Object.defineProperty(binds, key, {
      value,
      writable: true,
      configurable: true,
      enumerable: true,
    });
  }
}

function merge(existing: Binds, values: Binds) {
  for (const [key, value] of Object.entries(values)) {
    if (
      Object.hasOwn(existing, key) &&
      JSON.stringify(existing[key]) !== JSON.stringify(value)
    )
      throw PrayError.parse("manifest", "conflicting bind " + key);
    existing[key] = value;
  }
}
export function readPrayer(reader: StatementReader, m: Manifest, name: string) {
  const values: Binds = Object.create(null);
  const exports: Record<string, Binds> = Object.create(null);
  readBinds(reader, values, exports);
  if (Object.keys(values).length) {
    m.prayer_binds ??= Object.create(null);
    m.prayer_binds![name] ??= Object.create(null);
    merge(m.prayer_binds![name]!, values);
  }
  for (const [key, binds] of Object.entries(exports)) {
    m.export_binds ??= Object.create(null);
    m.export_binds![name] ??= Object.create(null);
    const maps = m.export_binds![name]!;
    maps[key] ??= Object.create(null);
    merge(maps[key]!, binds);
  }
}
export function readLocal(
  reader: StatementReader,
  m: Manifest,
  path: string,
  index?: number,
) {
  const output = index === undefined ? undefined : m.targets[index]?.outputs[0];
  if (!output) throw PrayError.parse("manifest", "local binds require compose");
  m.local_binds ??= Object.create(null);
  m.local_binds![output] ??= Object.create(null);
  const paths = m.local_binds![output]!;
  paths[path] ??= Object.create(null);
  const values = paths[path]!;
  readBinds(reader, values);
  if (Object.values(values).some((v) => typeof v !== "string"))
    throw PrayError.parse("manifest", "local binds require strings");
}
