import { PrayError } from "pray-core/errors.js";
import { checkProject, runTransaction } from "pray-core/transaction/index.js";
import { projectRoot } from "../invocation.js";
import { updateWithManifestConstraints } from "./update-core.js";
import { type UpdateFlags, updateInputs } from "./update-inputs.js";
import { updateLatestCommand } from "./update-latest.js";

export type { UpdateFlags } from "./update-inputs.js";
export function parseUpdateArguments(argumentsList: string[]): UpdateFlags {
  let packageName: string | undefined;
  let major = false;
  let latest = false;
  let dryRun = false;
  let json = false;
  let diff = false;
  let expect: string | undefined;
  const args = argumentsList.values();
  for (const argument of args) {
    switch (argument) {
      case "--diff":
        diff = true;
        break;
      case "--expect": {
        const value = args.next().value;
        if (
          expect ||
          !value ||
          value.length !== 24 ||
          !/^[a-f0-9]+$/.test(value)
        )
          throw PrayError.usage(
            "--expect requires one ID of 24 lowercase hexadecimal digits",
          );
        expect = value;
        break;
      }
      case "--major":
        major = true;
        break;
      case "--latest":
        latest = true;
        break;
      case "--dry-run":
        dryRun = true;
        break;
      case "--json":
        json = true;
        break;
      default:
        if (argument.startsWith("--")) {
          throw PrayError.usage(`unknown update flag: ${argument}`);
        }
        if (packageName) {
          throw PrayError.usage(`unexpected update argument: ${argument}`);
        }
        packageName = argument;
    }
  }
  if (diff && !dryRun) throw PrayError.usage("--diff requires --dry-run");
  return { packageName, major, latest, dryRun, json, diff, expect };
}

export async function runUpdateCommand(argumentsList: string[]): Promise<void> {
  try {
    await executeUpdate(parseUpdateArguments(argumentsList));
  } catch (error) {
    if (
      !argumentsList.includes("--json") ||
      !argumentsList.includes("--dry-run")
    )
      throw error;
    const failure = new PrayError(
      error instanceof PrayError ? error.kind : "io",
      "update preview failed",
    );
    const conflicts =
      error instanceof PrayError &&
      error.kind === "resolution" &&
      error.message.includes("upstream merge conflict ");
    console.log(
      JSON.stringify({
        version: 1,
        plan_id: null,
        plan: null,
        conflicts,
        error: failure.exitCode(),
      }),
    );
    throw failure;
  }
}

async function executeUpdate(flags: UpdateFlags) {
  if (flags.major && flags.latest) {
    throw PrayError.usage("use either --major or --latest, not both");
  }
  if (flags.major) {
    if (!flags.packageName) {
      throw PrayError.usage("major updates require a package name");
    }
    if (flags.dryRun) {
      throw PrayError.usage("major updates are not supported with --dry-run");
    }
  }
  if (flags.json && flags.diff)
    throw PrayError.usage("--json is not supported with --diff");
  const execute = async () => {
    const inputs = updateInputs(flags);
    if (flags.major || flags.latest) await updateLatestCommand(inputs);
    else await updateWithManifestConstraints(inputs);
    return inputs.reports;
  };
  if (flags.dryRun) {
    await checkProject(projectRoot(), execute);
    return;
  }
  const reports = await runTransaction(projectRoot(), execute);
  for (const print of reports) print();
}

export { previewRemoteUpdates } from "./update-core.js";
