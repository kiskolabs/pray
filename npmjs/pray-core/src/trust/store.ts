import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { parse, stringify } from "smol-toml";
import { PrayError } from "../errors.js";
import { persistentPrayHome, policyFilePresent } from "./home.js";
import { parseTrustPolicyValue } from "./parse.js";
import type { TrustPolicy } from "./types.js";

export function trustHome(): string {
  const configured = process.env.PRAY_HOME;
  return configured?.trim() ? configured : persistentPrayHome();
}

export function trustPolicyPath(): string {
  return join(trustHome(), "trust.toml");
}

export function defaultTrustPolicy(): TrustPolicy {
  return {
    default: { allow: true },
    rules: [],
  };
}

export function loadTrustPolicy(): TrustPolicy {
  const path = trustPolicyPath();
  if (!policyFilePresent(path)) {
    return defaultTrustPolicy();
  }
  try {
    return parseTrustPolicyValue(parse(readFileSync(path, "utf8")));
  } catch (error) {
    if (error instanceof PrayError) {
      throw error;
    }
    throw PrayError.parse("trust policy", "cannot read or parse trust.toml");
  }
}

export function saveTrustPolicy(policy: TrustPolicy): void {
  const path = trustPolicyPath();
  parseTrustPolicyValue(policy);
  mkdirSync(join(path, ".."), { recursive: true });
  writeFileSync(path, `${stringify(policy)}\n`, "utf8");
}
