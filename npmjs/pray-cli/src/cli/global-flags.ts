import { PrayError } from "pray-core/errors.js";

export function extractGlobalFlags(argumentsList: string[]) {
  const remaining: string[] = [];
  const environment: Record<string, string> = {};
  const command: string[] = [];
  let optionValue = false;
  let ephemeral = false;
  let quiet = false;
  let verbose = 0;
  let global = false;

  for (const argument of argumentsList) {
    if (optionValue) {
      remaining.push(argument);
      optionValue = false;
      continue;
    }
    switch (argument) {
      case "--rm":
        ephemeral = true;
        break;
      case "--trust":
        environment.PRAY_TRUST_IMPORT = "1";
        break;
      case "--global":
        if (command[0] === "trust" && command[1] === "list") {
          remaining.push(argument);
        } else {
          global = true;
        }
        break;
      case "--no-input":
        environment.PRAY_NO_INPUT = "1";
        break;
      case "--quiet":
      case "-q":
        quiet = true;
        break;
      case "--verbose":
      case "-v":
        verbose += 1;
        break;
      default:
        remaining.push(argument);
        if (
          command.length === 0 &&
          ["--path", "--file-path", "--env", "--environment"].includes(argument)
        ) {
          optionValue = true;
        } else if (command.length < 2) {
          command.push(argument);
        }
    }
  }
  if (global) {
    if (environment.PRAY_TRUST_IMPORT !== "1") {
      throw PrayError.unsupported(
        "--global requires --trust on install or update",
      );
    }
    environment.PRAY_TRUST_GLOBAL = "1";
  }
  return { remaining, environment, ephemeral, quiet, verbose };
}
