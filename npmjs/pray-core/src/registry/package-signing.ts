import {
  createPrivateKey,
  createPublicKey,
  type KeyObject,
  sign,
  verify,
} from "node:crypto";
import { closeSync, openSync, readSync } from "node:fs";
import { PrayError } from "../errors.js";
import { sha256Prefixed } from "../hashing.js";
import { normalizeKey } from "../trust/policy-helpers.js";
import type { RegistryPackageVersion } from "./types.js";

const signaturePrefix = "ed25519:";
const privateKeyPrefix = Buffer.from("302e020100300506032b657004220420", "hex");
const publicKeyPrefix = Buffer.from("302a300506032b6570032100", "hex");
const sshKeyPrefix = Buffer.from(
  "0000000b7373682d6564323535313900000020",
  "hex",
);

export function loadPackageSigningKey(
  path: string | undefined,
): KeyObject | undefined {
  const configured = path ?? process.env.PRAY_SIGNING_KEY?.trim();
  if (!configured) return undefined;
  // Detect trailing data without reading an unbounded file.
  const seed = Buffer.alloc(33);
  let length = 0;
  try {
    const fd = openSync(configured, "r");
    try {
      while (length < seed.length) {
        const n = readSync(fd, seed, length, seed.length - length, null);
        if (!n) break;
        length += n;
      }
    } finally {
      closeSync(fd);
    }
  } catch {
    throw PrayError.usage("cannot read signing key");
  }
  if (length !== 32)
    throw PrayError.usage("signing key must contain 32 raw Ed25519 seed bytes");
  return createPrivateKey({
    key: Buffer.concat([privateKeyPrefix, seed.subarray(0, length)]),
    format: "der",
    type: "pkcs8",
  });
}

export function signRegistryHashes(
  key: KeyObject,
  artifactHash: string,
  treeHash: string,
) {
  const publicKey = createPublicKey(key).export({
    format: "der",
    type: "spki",
  });
  const blob = Buffer.concat([
    sshKeyPrefix,
    publicKey.subarray(publicKeyPrefix.length),
  ]);
  const signature = sign(null, payload(artifactHash, treeHash), key);
  return {
    signature: signaturePrefix + signature.toString("base64"),
    signerPublicKey: `ssh-ed25519 ${blob.toString("base64")}`,
    signerFingerprint: fingerprint(blob),
  };
}

export function verifiedRegistrySigner(
  packageName: string,
  selected: RegistryPackageVersion,
): string | undefined {
  if (!selected.signature?.startsWith(signaturePrefix)) return undefined;
  const label = `${packageName} ${selected.version}`;
  const [algorithm, encodedKey] =
    selected.signerPublicKey?.trim().split(/\s+/) ?? [];
  const blob = decodeBase64(encodedKey ?? "");
  const signature = decodeBase64(
    selected.signature.slice(signaturePrefix.length),
  );
  if (
    algorithm !== "ssh-ed25519" ||
    !blob ||
    blob.length !== sshKeyPrefix.length + 32 ||
    !blob.subarray(0, sshKeyPrefix.length).equals(sshKeyPrefix) ||
    !signature ||
    signature.length !== 64 ||
    !selected.artifactHash ||
    !selected.treeHash
  ) {
    throw PrayError.integrity(
      `package ${label} has invalid Ed25519 signature metadata`,
    );
  }
  const publicKey = createPublicKey({
    key: Buffer.concat([publicKeyPrefix, blob.subarray(sshKeyPrefix.length)]),
    format: "der",
    type: "spki",
  });
  if (
    !verify(
      null,
      payload(selected.artifactHash, selected.treeHash),
      publicKey,
      signature,
    )
  ) {
    throw PrayError.integrity(`package signature mismatch for ${label}`);
  }
  const derived = fingerprint(blob);
  if (
    selected.signerFingerprint &&
    normalizeKey(selected.signerFingerprint) !== normalizeKey(derived)
  ) {
    throw PrayError.integrity(
      `package ${label} signer fingerprint does not match the signing key`,
    );
  }
  return derived;
}

function decodeBase64(text: string): Buffer | undefined {
  const bytes = Buffer.from(text, "base64");
  return bytes.toString("base64") === text ? bytes : undefined;
}

function payload(artifactHash: string, treeHash: string): Buffer {
  return Buffer.from(`${artifactHash}\0${treeHash}`);
}

function fingerprint(blob: Buffer): string {
  return normalizeKey(sha256Prefixed(`ssh-ed25519 ${blob.toString("base64")}`));
}
