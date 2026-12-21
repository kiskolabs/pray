import { PrayError } from "./errors.js";
import { renderValue } from "./inputs.js";
import type { Manifest } from "./manifest/types.js";
import type { PackageSpec } from "./package-spec/types.js";
import type { ResolvedProject } from "./resolve/types.js";
import { expand } from "./substitute.js";

export function scan(spec: PackageSpec, files: Map<string, Buffer>) {
  if (!spec.types && !spec.inputs) return;
  for (const [name, entry] of spec.exports) {
    const keys = new Set<string>();
    const check = (bytes: Buffer) => {
      let text: string;
      try {
        text = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
      } catch {
        return;
      }
      try {
        expand(text, (key) => {
          keys.add(key);
          return "";
        });
      } catch (error) {
        throw PrayError.render(
          `${spec.name} export ${name} ${entry.path}: ${String(error)}`,
        );
      }
    };
    if (entry.kind === "folder" || entry.kind === "skill") {
      const prefix = entry.path.replace(/\/$/, "") + "/";
      for (const [path, bytes] of files) {
        if (!path.startsWith(prefix)) continue;
        const relative = path.slice(prefix.length);
        if (
          (!entry.only?.length || entry.only.includes(relative)) &&
          !entry.except?.includes(relative)
        )
          check(bytes);
      }
    } else {
      const bytes = files.get(entry.path);
      if (!bytes) throw PrayError.integrity("missing export " + name);
      check(bytes);
    }
    const expected = entry.inputs ?? [];
    const diff =
      expected.find((key) => !keys.has(key)) ??
      [...keys].find((key) => !expected.includes(key));
    if (diff)
      throw PrayError.render(
        `${spec.name} export ${name} ${entry.path} input list differs from body at ${diff}`,
      );
  }
}
export function winner(
  m: Manifest,
  spec: PackageSpec,
  name: string,
  key: string,
) {
  const scopes: [string, Record<string, unknown> | undefined, string][] = [
    ["export", m.export_binds?.[spec.name]?.[name], key],
    ["prayer", m.prayer_binds?.[spec.name], key],
    ["project", m.symbols, key],
    ["default", spec.inputs?.[key], "default"],
  ];
  for (const [scope, map, field] of scopes)
    if (map && Object.hasOwn(map, field)) return { scope, value: map[field] };
  return;
}
export function substitute(
  text: string,
  m: Manifest,
  spec: PackageSpec | undefined,
  name: string,
  output: string,
) {
  try {
    return expand(text, (key) => {
      if (spec?.inputs || spec?.types) {
        if (!spec.exports.get(name)?.inputs?.includes(key))
          throw PrayError.render("undeclared input " + key);
        const type = String(spec.inputs?.[key]?.type ?? "String");
        const resolved = winner(m, spec, name, key);
        if (!resolved)
          throw PrayError.render(`missing input ${key}, expected ${type}`);
        const value = renderValue(spec.types ?? {}, type, resolved.value);
        if (value === undefined)
          throw PrayError.render(`input ${key} expected ${type}`);
        return value;
      }
      if (m.symbols_policy === "strict")
        throw PrayError.render("input " + key + " requires spec.inputs");
      const local = spec ? undefined : m.local_binds?.[output]?.[name]?.[key];
      const value = local ?? m.symbols?.[key];
      if (typeof value !== "string")
        throw PrayError.render(
          "unknown pray symbol `" + key + "` or expected String",
        );
      return value;
    });
  } catch (error) {
    throw PrayError.render(
      `${spec?.name ?? "local"} export ${name} dest ${output}: ${String(error)}`,
    );
  }
}

export function checkExtras(project: ResolvedProject) {
  const m = project.manifest;
  const extra = (owner: string, key: string) => {
    const message = `unknown input ${key} for ${owner}`;
    if (m.symbols_policy === "strict") throw PrayError.render(message);
    console.warn("warning: " + message);
  };
  for (const { spec } of project.packages) {
    for (const key of Object.keys(m.prayer_binds?.[spec.name] ?? {}))
      if (!Object.hasOwn(spec.inputs ?? {}, key)) extra(spec.name, key);
    for (const [name, values] of Object.entries(
      m.export_binds?.[spec.name] ?? {},
    )) {
      for (const key of Object.keys(values))
        if (!spec.exports.get(name)?.inputs?.includes(key))
          extra(spec.name + " " + name, key);
    }
  }
  for (const key of Object.keys(m.symbols ?? {})) {
    const token = "((pray:" + key + "))";
    if (
      !project.packages.some(
        (p) =>
          Object.hasOwn(p.spec.inputs ?? {}, key) ||
          [...p.exportBodies.values()].some((s) => s.includes(token)),
      ) &&
      !project.localFiles.some((l) => l.content.includes(token))
    )
      extra("project", key);
  }
  for (const paths of Object.values(m.local_binds ?? {}))
    for (const [path, values] of Object.entries(paths)) {
      for (const key of Object.keys(values))
        if (
          !project.localFiles.some(
            (l) =>
              l.manifestPath === path &&
              l.content.includes("((pray:" + key + "))"),
          )
        )
          extra(path, key);
    }
}
