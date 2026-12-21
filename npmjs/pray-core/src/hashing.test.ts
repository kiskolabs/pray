import assert from "node:assert/strict";
import { describe, it } from "node:test";
import {
  checksumManagedBodyLineRefs,
  checksumManagedSpanContent,
  sha256Hex,
  sha256Prefixed,
} from "./hashing.js";
import { sha256HexBytes } from "./sha256.js";

describe("hashing", () => {
  it("keeps the host and portable parser digests identical for text and byte views", () => {
    const bytes = Uint8Array.from({ length: 1027 }, (_, index) => index % 256);
    for (const input of [
      "käyttö\r\n🌿",
      bytes.subarray(2, 2),
      bytes.subarray(1, 65),
      bytes.subarray(3, 1026),
    ]) {
      assert.equal(sha256Hex(input), sha256HexBytes(input));
    }
  });

  it("checksum body line refs matches joined content", () => {
    const joined = checksumManagedSpanContent("alpha\nbeta\n\n");
    const refs = checksumManagedBodyLineRefs(["alpha", "beta", "", ""]);
    assert.equal(joined, refs);
  });

  it("preserves long internal blank runs and trailing spaces", () => {
    const blanks = "\n".repeat(16_384);
    const body = `first${blanks}last `;
    assert.equal(
      checksumManagedSpanContent(body + blanks),
      sha256Prefixed(body),
    );
  });

  it("matches NIST SHA-256 test vectors", () => {
    assert.equal(
      sha256Hex(""),
      "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
    );
    assert.equal(
      sha256Hex("abc"),
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
    );
  });
});
