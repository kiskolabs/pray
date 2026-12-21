import type { Binds } from "../inputs.js";
import { formatPackageDeclaration } from "./package-declaration.js";
import type { Manifest, ManifestPackage } from "./types.js";

export function boundPackage(m: Manifest, p: ManifestPackage, indent: string) {
  return bound(
    formatPackageDeclaration(p),
    m.prayer_binds?.[p.name],
    m.export_binds?.[p.name],
    indent,
  );
}
export function bound(
  line: string,
  values: Binds | undefined,
  exports: Record<string, Binds> | undefined,
  indent: string,
) {
  if (!values && !exports) return line;
  const lines = [line + " do"];
  const add = (binds: Binds, space: string) => {
    for (const key of Object.keys(binds).sort())
      lines.push(space + key + " " + JSON.stringify(binds[key]));
  };
  add(values ?? {}, indent + "  ");
  for (const [name, binds] of Object.entries(exports ?? {})) {
    lines.push(indent + "  export " + JSON.stringify(name) + " do");
    add(binds, indent + "    ");
    lines.push(indent + "  end");
  }
  lines.push(indent + "end");
  return lines.join("\n");
}
