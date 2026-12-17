import { PrayError } from "../errors.js";
import { sha256Prefixed } from "../hashing.js";
import { effectiveRule, normalizeKey } from "../trust/policy-helpers.js";
import { loadTrustPolicy } from "../trust/store.js";
import type { TrustRule } from "../trust/types.js";
import { verifiedRegistrySigner } from "./package-signing.js";
import type { RegistryPackageVersion } from "./types.js";

export function registryArtifactSignature(
  artifactBytes: Buffer,
  treeHash: string,
  signer: string,
): string {
  const payload = Buffer.concat([
    artifactBytes,
    Buffer.from("\0"),
    Buffer.from(treeHash, "utf8"),
    Buffer.from("\0"),
    Buffer.from(signer, "utf8"),
  ]);
  return sha256Prefixed(payload);
}

export function verifyRegistrySignature(
  packageName: string,
  selected: RegistryPackageVersion,
  artifactBytes: Buffer,
): void {
  if (!selected.signature) {
    return;
  }
  if (verifiedRegistrySigner(packageName, selected)) return;
  if (!selected.signer || !selected.treeHash) {
    throw PrayError.integrity(
      `package signature metadata incomplete for ${packageName} ${selected.version}`,
    );
  }
  const expected = registryArtifactSignature(
    artifactBytes,
    selected.treeHash,
    selected.signer,
  );
  if (expected !== selected.signature) {
    throw PrayError.integrity(
      `package signature mismatch for ${packageName} ${selected.version}`,
    );
  }
}

export function registryTrustRule(source: string): TrustRule {
  const rule = effectiveRule(loadTrustPolicy(), source);
  if (rule.allow === false)
    throw PrayError.integrity("registry source is blocked by trust policy");
  return rule;
}

export function trustedRegistrySigner(
  rule: TrustRule,
  name: string,
  version: RegistryPackageVersion,
): string | undefined {
  const verified = verifiedRegistrySigner(name, version);
  const label = `${name} ${version.version}`;
  if (rule.require_signed_packages && !verified) {
    throw PrayError.integrity(
      `trust policy requires an Ed25519 signature for ${label}`,
    );
  }
  const allowed = rule.allowed_publishers ?? [];
  if (
    allowed.length > 0 &&
    (!verified ||
      !allowed.some((value) => normalizeKey(value) === normalizeKey(verified)))
  ) {
    throw PrayError.integrity(
      `trust policy does not allow the publisher for ${label}`,
    );
  }
  return verified && version.signerFingerprint
    ? normalizeKey(version.signerFingerprint)
    : version.signerFingerprint;
}
