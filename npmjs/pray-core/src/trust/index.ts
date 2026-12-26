import { stringify } from "smol-toml";
import { PrayError } from "../errors.js";
import { gitSourceCachedRepository } from "../git/sources.js";
import { importRegistryTrust } from "./import-registry.js";
import { importSigningKeysFromRepository } from "./import-repo.js";
import {
  appendMissingKeys,
  mutableRuleForMatchPrefix,
  normalizeKey,
} from "./policy-helpers.js";
import {
  defaultTrustPolicy,
  loadTrustPolicy,
  saveTrustPolicy,
  trustHome,
  trustPolicyPath,
} from "./store.js";

export type { TrustPolicy, TrustRule } from "./types.js";
export {
  defaultTrustPolicy,
  loadTrustPolicy,
  saveTrustPolicy,
  trustHome,
  trustPolicyPath,
};

export function listTrustPolicy(): string {
  return stringify(loadTrustPolicy());
}

function editKey(
  fingerprint: string,
  prefix: string | undefined,
  remove: boolean,
): void {
  const key = normalizeKey(fingerprint);
  if (!key || key.startsWith("-"))
    throw PrayError.usage("expected a signing key");
  const policy = loadTrustPolicy();
  const rule =
    prefix === undefined
      ? policy.default
      : mutableRuleForMatchPrefix(policy, prefix);
  if (remove) {
    // Unscoped TypeScript revocation historically includes all local rules.
    const targets = prefix === undefined ? [rule, ...policy.rules] : [rule];
    for (const target of targets) {
      const keys = target.allowed_signing_keys ?? [];
      const kept = keys.filter((entry) => normalizeKey(entry) !== key);
      if (prefix !== undefined && kept.length === keys.length)
        throw PrayError.usage("signing key not found in this scope");
      if (kept.length !== keys.length) target.allowed_signing_keys = kept;
    }
  } else {
    rule.allowed_signing_keys = appendMissingKeys(rule.allowed_signing_keys, [
      key,
    ]).list;
  }
  saveTrustPolicy(policy);
}

export function addSigningKey(fingerprint: string, prefix?: string): void {
  editKey(fingerprint, prefix, false);
}

export function removeSigningKey(fingerprint: string, prefix?: string): void {
  editKey(fingerprint, prefix, true);
}

function parsePrefix(args: string[]): string | undefined {
  if (!args.length) return undefined;
  if (
    args.length !== 2 ||
    args[0] !== "--match-prefix" ||
    !args[1]?.trim() ||
    args[1].startsWith("-")
  )
    throw PrayError.usage("expected one --match-prefix PREFIX");
  return args[1];
}

export function setRequireSignedCommit(required: boolean): void {
  const policy = loadTrustPolicy();
  policy.default.require_signed_commit = required;
  saveTrustPolicy(policy);
}

export function setDefaultAllow(allow: boolean): void {
  const policy = loadTrustPolicy();
  policy.default.allow = allow;
  saveTrustPolicy(policy);
}

function parseSwitch(value: string | undefined): boolean {
  switch (value?.toLowerCase()) {
    case "true":
    case "yes":
    case "1":
    case "on":
      return true;
    case "false":
    case "no":
    case "0":
    case "off":
      return false;
    default:
      throw PrayError.usage("expected true or false");
  }
}

function setPolicySwitch(command: string, args: string[]): void {
  // Retain explicit positional global switches from earlier TypeScript clients.
  if (args.length === 1 && command !== "set-require-signed-packages") {
    const value = parseSwitch(args[0]);
    if (command === "set-allow") setDefaultAllow(value);
    else setRequireSignedCommit(value);
    return;
  }
  const flag = command === "set-allow" ? "--allow" : "--enabled";
  let prefix: string | undefined;
  let enabled: boolean | undefined;
  for (let i = 0; i < args.length; i += 2) {
    if (args[i] === "--match-prefix" && prefix === undefined)
      prefix = parsePrefix(args.slice(i, i + 2));
    else if (args[i] === flag && enabled === undefined)
      enabled = parseSwitch(args[i + 1]);
    else
      throw PrayError.usage(
        `expected one --match-prefix PREFIX and optional ${flag} true|false`,
      );
  }
  if (!prefix) throw PrayError.usage("expected --match-prefix PREFIX");
  const policy = loadTrustPolicy();
  const rule = mutableRuleForMatchPrefix(policy, prefix);
  if (command === "set-allow") rule.allow = enabled ?? true;
  else if (command === "set-signed")
    rule.require_signed_commit = enabled ?? true;
  else rule.require_signed_packages = enabled ?? true;
  saveTrustPolicy(policy);
}

export function checkTrustPolicy(): string {
  return "trust check: no compromised key feed configured";
}

/** Run a `pray trust` subcommand against the given project root. */
export async function runTrustCommand(
  argumentsList: string[],
  projectRoot: string,
): Promise<void> {
  const [subcommand, ...rest] = argumentsList;
  switch (subcommand) {
    case "list":
      process.stdout.write(`${listTrustPolicy()}\n`);
      return;
    case "show":
      process.stdout.write(`${listTrustPolicy()}\n`);
      return;
    case "add-key": {
      const fingerprint = rest[0];
      if (!fingerprint) {
        throw PrayError.usage("trust add-key requires a fingerprint");
      }
      addSigningKey(fingerprint, parsePrefix(rest.slice(1)));
      return;
    }
    case "remove-key":
    case "revoke": {
      const fingerprint = rest[0];
      if (!fingerprint) {
        throw PrayError.usage("trust remove-key requires a fingerprint");
      }
      removeSigningKey(fingerprint, parsePrefix(rest.slice(1)));
      return;
    }
    case "set-signed":
    case "set-require-signed-packages":
    case "set-allow":
      setPolicySwitch(subcommand, rest);
      return;
    case "check":
      process.stdout.write(`${checkTrustPolicy()}\n`);
      return;
    case "import-repo": {
      const { sourceUrl, matchPrefix } = parseImportRepoArguments(rest);
      const added = importSigningKeysFromRepository(
        projectRoot,
        sourceUrl,
        matchPrefix,
      );
      const cloneUrl = sourceUrl.replace(/^git\+/, "");
      process.stdout.write(
        `imported ${added} key(s) from ${gitSourceCachedRepository(projectRoot, cloneUrl)}\n`,
      );
      return;
    }
    case "import-registry": {
      const options = parseImportRegistryArguments(rest);
      const result = await importRegistryTrust(
        options.sourceUrl,
        options.matchPrefix,
        options.includeHostKey,
      );
      process.stdout.write(
        `imported ${result.publishersAdded} publisher fingerprint(s) and ${result.hostKeysAdded} host key(s) for ${options.matchPrefix ?? options.sourceUrl}\n`,
      );
      return;
    }
    default:
      throw PrayError.usage(
        `unknown trust subcommand: ${subcommand ?? "(none)"}`,
      );
  }
}

function parseImportRepoArguments(argumentsList: string[]): {
  sourceUrl: string;
  matchPrefix?: string;
} {
  const sourceUrl = argumentsList[0];
  if (!sourceUrl) {
    throw PrayError.usage("trust import-repo requires SOURCE_URL");
  }
  return { sourceUrl, matchPrefix: parsePrefix(argumentsList.slice(1)) };
}

function parseImportRegistryArguments(argumentsList: string[]): {
  sourceUrl: string;
  matchPrefix?: string;
  includeHostKey: boolean;
} {
  const sourceUrl = argumentsList[0];
  if (!sourceUrl) {
    throw PrayError.usage("trust import-registry requires SOURCE_URL");
  }
  let matchPrefix: string | undefined;
  let includeHostKey =
    sourceUrl.startsWith("pray+ssh://") || sourceUrl.startsWith("ssh+pray://");
  for (let index = 1; index < argumentsList.length; index += 1) {
    const argument = argumentsList[index]!;
    switch (argument) {
      case "--match-prefix": {
        if (matchPrefix !== undefined)
          throw PrayError.usage("duplicate --match-prefix");
        matchPrefix = parsePrefix(argumentsList.slice(index, index + 2));
        index += 1;
        break;
      }
      case "--host-key":
        includeHostKey = true;
        break;
      case "--no-host-key":
        includeHostKey = false;
        break;
      default:
        throw PrayError.usage(
          `unknown trust import-registry argument: ${argument}`,
        );
    }
  }
  return { sourceUrl, matchPrefix, includeHostKey };
}
