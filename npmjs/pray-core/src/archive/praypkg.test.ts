import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  existsSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, it } from "node:test";
import { PrayError } from "../errors.js";
import { unpackPraypkg } from "./praypkg.js";

describe("praypkg extraction", () => {
  it("rejects GNU and PAX sparse entries before writing a file", () => {
    const fixtures: Record<string, string> = JSON.parse(
      readFileSync(
        new URL(
          "../../../../testdata/shared/archives/sparse.json",
          import.meta.url,
        ),
        "utf8",
      ),
    );
    for (const encoded of Object.values(fixtures)) {
      const output = mkdtempSync(join(tmpdir(), "pray-sparse-"));
      try {
        assert.throws(
          () => unpackPraypkg(Buffer.from(encoded, "base64"), output),
          PrayError,
        );
        assert.equal(existsSync(join(output, "file")), false);
      } finally {
        rmSync(output, { recursive: true, force: true });
      }
    }
  });

  it("honors the local path after a large unused PAX value", () => {
    const output = mkdtempSync(join(tmpdir(), "pray-pax-"));
    try {
      const records = Buffer.from(
        `1048593 comment=${"a".repeat(1_048_576)}\n${"0".repeat(8192)}8206 path=doc\n`,
      );
      const input = Buffer.concat([
        tarEntry("header", records, posixChecksum, "x"),
        tarEntry("file", Buffer.from("abc")),
        Buffer.alloc(1024),
      ]);
      unpackPraypkg(spawnSync("zstd", ["-qc"], { input }).stdout, output);
      assert.equal(readFileSync(join(output, "doc"), "utf8"), "abc");
    } finally {
      rmSync(output, { recursive: true, force: true });
    }
  });

  it("refuses malformed local PAX records and global sparse metadata", () => {
    for (const [type, record] of [
      ["x", "1 a=b\n"],
      ["x", "9 path=\xff\n"],
      ["g", "22 GNU.sparse.size=10\n"],
    ] as const) {
      const output = mkdtempSync(join(tmpdir(), "pray-pax-"));
      try {
        const input = Buffer.concat([
          tarEntry(
            "header",
            Buffer.from(record, "latin1"),
            posixChecksum,
            type,
          ),
          tarEntry("file", Buffer.from("abc")),
          Buffer.alloc(1024),
        ]);
        const frame = spawnSync("zstd", ["-qc"], { input });
        assert.throws(() => unpackPraypkg(frame.stdout, output), PrayError);
        assert.equal(existsSync(join(output, "file")), false);
      } finally {
        rmSync(output, { recursive: true, force: true });
      }
    }
  });

  it("reports scratch creation and write failures as I/O errors before extraction", (context) => {
    if (
      process.platform === "win32" ||
      process.versions.bun ||
      process.versions.deno ||
      !existsSync("/bin/sh") ||
      !existsSync("/usr/bin/head")
    ) {
      return context.skip("Requires the Unix disk-backed reader");
    }
    const root = mkdtempSync(join(tmpdir(), "pray-storage-"));
    try {
      const entry = tarEntry("file", Buffer.from("abc"));
      const frame = spawnSync("zstd", ["-qc"], {
        input: Buffer.concat([entry, Buffer.alloc(131072)]),
      });
      const script = `
        import {readFileSync} from "node:fs";
        const {unpackPraypkg} = await import(process.argv[1]);
        const input = readFileSync(0);
        for (const dir of [process.argv[2] + "/missing", process.argv[2]]) {
          process.env.TMPDIR = dir;
          try { unpackPraypkg(input, process.argv[2]); }
          catch (error) { console.log(error.kind); }
        }
      `;
      // The file size limit also caps the child's V8 coverage file, which breaks the coverage report.
      const result = spawnSync(
        "/bin/sh",
        [
          "-c",
          'unset NODE_V8_COVERAGE; ulimit -f 32 && exec "$@"',
          "pray",
          process.execPath,
          "--input-type=module",
          "-e",
          script,
          new URL("./praypkg.js", import.meta.url).href,
          root,
        ],
        { input: frame.stdout, encoding: "utf8" },
      );
      assert.equal(result.status, 0, result.stderr);
      assert.equal(result.stdout.trim(), "io\nio");
      assert.deepEqual(readdirSync(root), []);
    } finally {
      rmSync(root, { recursive: true, force: true });
    }
  });

  it("rejects a corrupt trailing frame without extracting the valid prefix", () => {
    const output = mkdtempSync(join(tmpdir(), "pray-tail-"));
    const frame = spawnSync("zstd", ["-qc"], {
      input: Buffer.concat([
        tarEntry("file", Buffer.from("body")),
        Buffer.alloc(1024),
      ]),
    });
    try {
      assert.throws(
        () =>
          unpackPraypkg(
            Buffer.concat([frame.stdout, Buffer.from("bad")]),
            output,
          ),
        PrayError,
      );
      assert.equal(existsSync(join(output, "file")), false);
    } finally {
      rmSync(output, { recursive: true, force: true });
    }
  });

  it("rejects duplicate archive paths", () => {
    const output = mkdtempSync(join(tmpdir(), "pray-archive-duplicate-"));
    const tarBytes = Buffer.concat([
      tarEntry("rules.md", Buffer.from("first\n")),
      tarEntry("rules.md", Buffer.from("second\n")),
      Buffer.alloc(1024),
    ]);
    const compressed = spawnSync("zstd", ["-q", "-c"], { input: tarBytes });
    try {
      assert.throws(
        () => unpackPraypkg(compressed.stdout, output),
        (error: unknown) =>
          error instanceof PrayError && error.message.includes("duplicate"),
      );
    } finally {
      rmSync(output, { recursive: true, force: true });
    }
  });

  it("rejects aliased duplicate archive paths", () => {
    const output = mkdtempSync(join(tmpdir(), "pray-archive-alias-"));
    const tarBytes = Buffer.concat([
      tarEntry("./rules.md", Buffer.from("first\n")),
      tarEntry("rules.md", Buffer.from("second\n")),
      Buffer.alloc(1024),
    ]);
    const compressed = spawnSync("zstd", ["-q", "-c"], { input: tarBytes });
    try {
      assert.throws(
        () => unpackPraypkg(compressed.stdout, output),
        (error: unknown) =>
          error instanceof PrayError && error.message.includes("duplicate"),
      );
    } finally {
      rmSync(output, { recursive: true, force: true });
    }
  });

  it("rejects parent directory escape paths and invalid checksums", () => {
    const output = mkdtempSync(join(tmpdir(), "pray-archive-escape-"));
    try {
      const escaped = spawnSync("zstd", ["-q", "-c"], {
        input: Buffer.concat([
          tarEntry("../escape.md", Buffer.from("owned\n")),
          Buffer.alloc(1024),
        ]),
      });
      assert.throws(
        () => unpackPraypkg(escaped.stdout, output),
        (error: unknown) =>
          error instanceof PrayError && error.message.includes("escapes"),
      );

      const header = tarEntry("rules.md", Buffer.from("ok\n"));
      header[0] = header[0]! ^ 0xff;
      const checksum = spawnSync("zstd", ["-q", "-c"], {
        input: Buffer.concat([header, Buffer.alloc(1024)]),
      });
      assert.throws(
        () => unpackPraypkg(checksum.stdout, output),
        (error: unknown) =>
          error instanceof PrayError && error.message.includes("checksum"),
      );
    } finally {
      rmSync(output, { recursive: true, force: true });
    }
  });

  it("skips AppleDouble sidecar members", () => {
    const output = mkdtempSync(join(tmpdir(), "pray-archive-apple-"));
    const compressed = spawnSync("zstd", ["-q", "-c"], {
      input: Buffer.concat([
        tarEntry("demo.prayspec", Buffer.from("ok\n")),
        tarEntry("._demo.prayspec", Buffer.from("sidecar\n")),
        Buffer.alloc(1024),
      ]),
    });
    try {
      unpackPraypkg(compressed.stdout, output);
      assert.equal(existsSync(join(output, "demo.prayspec")), true);
      assert.equal(existsSync(join(output, "._demo.prayspec")), false);
    } finally {
      rmSync(output, { recursive: true, force: true });
    }
  });

  it("accepts checksum fields written in other tar conventions", () => {
    for (const writeChecksum of [sevenDigitChecksum, paddedChecksum]) {
      const output = mkdtempSync(join(tmpdir(), "pray-archive-checksum-"));
      const compressed = spawnSync("zstd", ["-q", "-c"], {
        input: Buffer.concat([
          tarEntry("rules.md", Buffer.from("ok\n"), writeChecksum),
          Buffer.alloc(1024),
        ]),
      });
      try {
        unpackPraypkg(compressed.stdout, output);
        assert.equal(existsSync(join(output, "rules.md")), true);
      } finally {
        rmSync(output, { recursive: true, force: true });
      }
    }
  });
});

// The eight byte checksum field is filled differently by different tar writers.
type ChecksumWriter = (checksum: number) => string;

const posixChecksum: ChecksumWriter = (checksum) =>
  `${checksum.toString(8).padStart(6, "0")}\0 `;
const sevenDigitChecksum: ChecksumWriter = (checksum) =>
  `${checksum.toString(8).padStart(7, "0")}\0`;
const paddedChecksum: ChecksumWriter = (checksum) =>
  `${checksum.toString(8).padStart(7, " ")}\0`;

function tarEntry(
  path: string,
  content: Buffer,
  writeChecksum: ChecksumWriter = posixChecksum,
  type = "0",
): Buffer {
  const header = Buffer.alloc(512);
  header.write(path, 0, 100, "utf8");
  header.write("0000644\0", 100, "ascii");
  header.write("0000000\0", 108, "ascii");
  header.write("0000000\0", 116, "ascii");
  header.write(
    `${content.length.toString(8).padStart(11, "0")}\0`,
    124,
    "ascii",
  );
  header.write("00000000000\0", 136, "ascii");
  header.fill(" ", 148, 156);
  header.write(type, 156, "ascii");
  header.write("ustar\0", 257, "ascii");
  header.write("00", 263, "ascii");
  const checksum = [...header].reduce((sum, byte) => sum + byte, 0);
  header.write(writeChecksum(checksum), 148, "ascii");
  const padding = Buffer.alloc((512 - (content.length % 512)) % 512);
  return Buffer.concat([header, content, padding]);
}
