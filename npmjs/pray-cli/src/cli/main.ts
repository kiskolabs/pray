/**
 * TypeScript `pray` CLI for Prayfile. Depends on `pray-core` / `@kiskolabs/pray-core`
 * for resolve, lock, render, verify, and publish. Library imports use that package,
 * not this one.
 *
 * @example
 * ```ts
 * import { runCli } from "@kiskolabs/pray-cli";
 *
 * const code = await runCli(["version"]);
 * ```
 *
 * @module
 */

import { rmSync } from "node:fs";
import { PrayError } from "pray-core/errors.js";
import {
  configureOutput,
  quiet as isQuiet,
  verbose as isVerbose,
} from "pray-core/output.js";
import {
  activeInvocationContext,
  setActiveInvocationContext,
} from "pray-core/project-context/runtime.js";
import { withResolutionSession } from "pray-core/resolve/session.js";
import { checkProject, runTransaction } from "pray-core/transaction/index.js";
import { prepareEphemeralHome } from "pray-core/trust/home.js";
import { dispatchCommand } from "./dispatch.js";
import { extractGlobalFlags } from "./global-flags.js";
import { conciseHelpText, maybePrintHelp } from "./help.js";
import { initializeInvocation, projectRoot } from "./invocation.js";
import { unknownCommandMessage } from "./suggest.js";

let lastInvocation: Promise<unknown> = Promise.resolve();

/** Run the `pray` CLI with the given argv-style argument list; returns the process exit code. */
export function runCli(argumentsList: string[]): Promise<number> {
  // Invocation context and environment are shared by commands in this process.
  const argumentsCopy = [...argumentsList];
  const invocation = lastInvocation.then(() => run(argumentsCopy));
  lastInvocation = invocation.catch(() => undefined);
  return invocation;
}

async function run(argumentsList: string[]): Promise<number> {
  try {
    return await runWithInvocation(argumentsList);
  } catch (error) {
    if (error instanceof PrayError) {
      process.stderr.write(`${error.toString()}\n`);
      return error.exitCode();
    }
    const message = error instanceof Error ? error.message : String(error);
    process.stderr.write(`${message}\n`);
    return 1;
  }
}

async function runWithInvocation(argumentsList: string[]): Promise<number> {
  const previousContext = activeInvocationContext();
  const previousEnvironment = new Map<string, string | undefined>();
  let ephemeralHome: string | undefined;
  try {
    const {
      remaining: globalArguments,
      environment,
      ephemeral,
      quiet,
      verbose,
    } = extractGlobalFlags(argumentsList);
    for (const [name, value] of Object.entries(environment)) {
      previousEnvironment.set(name, process.env[name]);
      process.env[name] = value;
    }
    for (const key of ["PRAY_QUIET", "PRAY_VERBOSE"])
      previousEnvironment.set(key, process.env[key]);
    configureOutput(quiet, verbose);

    const filteredArguments = initializeInvocation(globalArguments);
    const helpResult = maybePrintHelp(filteredArguments);
    if (helpResult === "printed") {
      return 0;
    }
    if (helpResult === "not_help" && filteredArguments[0] === "help") {
      throw PrayError.usage(unknownCommandMessage(filteredArguments[1] ?? ""));
    }
    if (
      helpResult === "not_help" &&
      filteredArguments.some(
        (argument) => argument === "--help" || argument === "-h",
      )
    ) {
      throw PrayError.usage(`unknown command: ${filteredArguments[0] ?? ""}`);
    }

    if (filteredArguments.length === 0) {
      process.stdout.write(conciseHelpText());
      return 0;
    }

    const [command, ...rest] = filteredArguments;
    if (ephemeral) {
      ephemeralHome = prepareEphemeralHome();
      previousEnvironment.set("PRAY_HOME", process.env.PRAY_HOME);
      process.env.PRAY_HOME = ephemeralHome;
    }
    const dispatch = () => dispatchCommand(command, rest);
    const visible =
      !rest.includes("--json") &&
      !isQuiet() &&
      (isVerbose() || process.stderr.isTTY);
    const progress = visible
      ? (message: string) => process.stderr.write(`${message}\n`)
      : undefined;
    const execute = () =>
      [
        "update",
        "plan",
        "install",
        "apply",
        "add",
        "remove",
        "unlock",
        "render",
        "outdated",
      ].includes(command ?? "")
        ? withResolutionSession(progress, dispatch)
        : dispatch();
    if (
      command === "verify" ||
      command === "drift" ||
      command === "analyze" ||
      (command === "render" && rest.includes("--check"))
    )
      return await checkProject(projectRoot(), execute);
    return await (["unlock", "add", "remove", "render", "plan"].includes(
      command ?? "",
    )
      ? runTransaction(projectRoot(), execute)
      : execute());
  } finally {
    setActiveInvocationContext(previousContext);
    for (const [name, value] of previousEnvironment) {
      if (value === undefined) delete process.env[name];
      else process.env[name] = value;
    }
    if (ephemeralHome) rmSync(ephemeralHome, { recursive: true, force: true });
  }
}
