import { PrayError } from "../errors.js";
import {
  requireBoolean,
  requireRecord,
  requireString,
  requireStringArray,
} from "../validation.js";
import type { TrustPolicy, TrustRule } from "./types.js";

const CONTEXT = "trust policy";

export function parseTrustPolicyValue(value: unknown): TrustPolicy {
  const record = requireRecord(value, CONTEXT);
  if (Object.keys(record).some((key) => key !== "default" && key !== "rules"))
    throw PrayError.parse(CONTEXT, "expected [default] and [[rules]]");
  const rules = record.rules === undefined ? [] : record.rules;
  if (!Array.isArray(rules))
    throw PrayError.parse(CONTEXT, "rules must be an array");
  const prefixes = new Set<string>();
  return {
    default: parseTrustRule(record.default === undefined ? {} : record.default),
    rules: rules.map((entry) => parseTrustRule(entry, prefixes)),
  };
}

function parseTrustRule(value: unknown, prefixes?: Set<string>): TrustRule {
  const record = requireRecord(value, CONTEXT);
  if (record instanceof Date)
    throw PrayError.parse(CONTEXT, "expected rule table");
  const rule: TrustRule = {};
  for (const [field, entry] of Object.entries(record)) {
    switch (field) {
      case "match_prefix":
        if (!prefixes)
          throw PrayError.parse(CONTEXT, "match_prefix belongs in [[rules]]");
        rule.match_prefix = requireString(entry, field, CONTEXT);
        break;
      case "allow":
      case "require_signed_packages":
      case "require_signed_commit":
        rule[field] = requireBoolean(entry, field, CONTEXT);
        break;
      case "allowed_publishers":
      case "allowed_signing_keys":
      case "allowed_host_keys": {
        const keys = requireStringArray(entry, field, CONTEXT);
        if (keys.some((key) => !key.trim()))
          throw PrayError.parse(CONTEXT, "empty key in trust policy");
        rule[field] = keys;
        break;
      }
      default:
        throw PrayError.parse(CONTEXT, "unknown rule field");
    }
  }
  if (prefixes) {
    const prefix = rule.match_prefix;
    if (!prefix?.trim() || prefixes.has(prefix))
      throw PrayError.parse(
        CONTEXT,
        "each rule needs a unique nonempty match_prefix",
      );
    prefixes.add(prefix);
  }
  return rule;
}
