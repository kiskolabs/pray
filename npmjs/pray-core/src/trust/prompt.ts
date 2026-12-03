import { readSync } from "node:fs";
import { PrayError } from "../errors.js";
import { envTruthy, noInputRequested } from "../terminal.js";
import { repositorySigningKeys } from "./import-repo.js";
import { appendMissingKeys, normalizeKey } from "./policy-helpers.js";
import { loadTrustPolicy, saveTrustPolicy } from "./store.js";
import type { TrustPolicy, TrustRule } from "./types.js";

export function promptImportSigningKeys(
  source: string,
  repository: string,
  revision: string,
): void {
  const policy = loadTrustPolicy();
  const effective = effectiveRule(policy, source);
  const label = JSON.stringify(
    source.replace(/^(\w[\w+.-]*:\/\/)[^/@]*@/, "$1***@"),
  );
  if (effective.allow === false) {
    throw PrayError.integrity(`source is blocked by trust policy: ${label}`);
  }
  const global = envTruthy("PRAY_TRUST_GLOBAL");
  const rule = global ? policy.default : effective;
  const keys = repositorySigningKeys(repository, revision);
  const existing = new Set((rule.allowed_signing_keys ?? []).map(normalizeKey));
  const missing = keys.filter((key) => !existing.has(normalizeKey(key)));
  if (missing.length === 0) {
    return;
  }
  if (noInputRequested()) {
    throw PrayError.usage(
      `--trust requires interactive consent; remove --no-input and run in a terminal for ${label}`,
    );
  }
  if (!process.stdin.isTTY || !process.stderr.isTTY) {
    throw PrayError.unsupported(
      `--trust requires an interactive terminal to confirm signer key import for ${label}`,
    );
  }

  const scope = global ? "default policy" : "source policy";
  process.stderr.write(
    `[pray][trust] Add ${missing.join(", ")} for ${label} to the ${scope}? [y/N]: `,
  );
  if (!confirmedYes(process.stdin.fd)) {
    return;
  }

  const latest = loadTrustPolicy();
  const current = effectiveRule(latest, source);
  if (current.allow === false) {
    throw PrayError.integrity(`source is blocked by trust policy: ${label}`);
  }
  const target = global ? latest.default : sourceRule(latest, source, current);
  const result = appendMissingKeys(target.allowed_signing_keys, missing);
  if (result.added > 0) {
    target.allowed_signing_keys = result.list;
    saveTrustPolicy(latest);
  }
}

function effectiveRule(policy: TrustPolicy, source: string): TrustRule {
  let selected = policy.default;
  let length = 0;
  for (const rule of policy.rules) {
    const prefix = rule.match_prefix;
    if (prefix && prefix.length > length && source.startsWith(prefix)) {
      selected = rule;
      length = prefix.length;
    }
  }
  return selected;
}

function sourceRule(
  policy: TrustPolicy,
  source: string,
  effective: TrustRule,
): TrustRule {
  if (effective.match_prefix === source) {
    return effective;
  }
  const rule = { ...effective, match_prefix: source };
  policy.rules.push(rule);
  return rule;
}

function confirmedYes(descriptor: number): boolean {
  const byte = Buffer.alloc(1);
  const wait = new Int32Array(new SharedArrayBuffer(4));
  let answer = "";
  while (true) {
    try {
      if (
        readSync(descriptor, byte, 0, byte.length, null) === 0 ||
        byte[0] === 10
      ) {
        return /^(y|yes)$/i.test(answer.trim());
      }
      if (answer.length <= 16) {
        answer += byte.toString();
      }
    } catch (error) {
      // Node opens terminal input in nonblocking mode.
      if ((error as NodeJS.ErrnoException).code !== "EAGAIN") {
        throw error;
      }
      Atomics.wait(wait, 0, 0, 25);
    }
  }
}
