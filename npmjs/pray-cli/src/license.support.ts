import { readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";

export function addLicense(spec: string): void {
  writeFileSync(
    spec,
    readFileSync(spec, "utf8").replace(
      "spec.files = [",
      `spec.license = "MIT"
  spec.authors = ["Fixture team"]
  spec.source_code_uri = "https://source.5ce91e"
  spec.files = ["LICENSE", `,
    ),
  );
  writeFileSync(join(dirname(spec), "LICENSE"), "Fixture terms\n");
}
