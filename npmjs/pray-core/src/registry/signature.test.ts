import assert from "node:assert/strict";
import { createHash, generateKeyPairSync } from "node:crypto";
import { describe, it } from "node:test";
import { PrayError } from "../errors.js";
import { versionFromHash } from "./index.js";
import { signRegistryHashes } from "./package-signing.js";
import {
  registryArtifactSignature,
  verifyRegistrySignature,
} from "./signature.js";
import type { RegistryPackageVersion } from "./types.js";

describe("registry signatures", () => {
  it("distinguishes an empty signature from an absent one", () => {
    const row = { version: "1", signer: "local", tree_hash: "sha256:tree" };
    const check = (entry: Record<string, unknown>) =>
      verifyRegistrySignature(
        "sample/base",
        versionFromHash(entry),
        Buffer.alloc(0),
      );
    check(row);
    assert.throws(() => check({ ...row, signature: "" }), PrayError);
  });

  it("uses the same publisher fingerprint as the Rust CLI", () => {
    const { privateKey } = generateKeyPairSync("ed25519");
    const signed = signRegistryHashes(
      privateKey,
      "sha256:artifact",
      "sha256:tree",
    );
    const digest = createHash("sha256")
      .update(signed.signerPublicKey)
      .digest("hex");
    assert.equal(signed.signerFingerprint, `SHA256:${digest.toUpperCase()}`);
  });

  it("accepts a matching signature and rejects a mismatch", () => {
    const artifact = Buffer.from("package");
    const selected = {
      version: "1.0.0",
      artifact: "v1/artifacts/sample.praypkg",
      treeHash: "sha256:tree",
      signer: "local",
      yanked: false,
      targets: [],
      exports: [],
      signature: registryArtifactSignature(artifact, "sha256:tree", "local"),
    } as RegistryPackageVersion;

    verifyRegistrySignature("sample/base", selected, artifact);

    selected.signerFingerprint = " sha256:publisher ";
    assert.throws(() =>
      verifyRegistrySignature("sample/base", selected, artifact),
    );
    selected.signature = registryArtifactSignature(
      artifact,
      "sha256:tree",
      "SHA256:PUBLISHER",
    );
    verifyRegistrySignature("sample/base", selected, artifact);

    selected.signature = "sha256:deadbeef";
    assert.throws(
      () => verifyRegistrySignature("sample/base", selected, artifact),
      (error: unknown) =>
        error instanceof PrayError &&
        error.message.includes("signature mismatch"),
    );
  });
});
