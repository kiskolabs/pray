import { appendFileSync, mkdirSync } from "node:fs";
import { join } from "node:path";
import type { Readable } from "node:stream";
import { PrayError } from "../errors.js";
import { rejectSourceSymlinks } from "../source-path.js";

export async function appendFeedback(
  root: string,
  request: Readable,
  read: (request: Readable) => Promise<Buffer>,
): Promise<number> {
  try {
    const data = JSON.parse((await read(request)).toString("utf8"));
    if (
      !data ||
      !["accepted", "rejected"].includes(data.status) ||
      !Object.values(data).every((v) => v === null || typeof v === "string") ||
      !data.package?.trim() ||
      !data.version?.trim() ||
      data.span_id?.trim() === ""
    )
      return 400;
    const path = "v1/confessions.jsonl";
    rejectSourceSymlinks(root, path, "feedback");
    mkdirSync(join(root, "v1"), { recursive: true });
    appendFileSync(join(root, path), `${JSON.stringify(data)}\n`, {
      mode: 0o600,
    });
    return 201;
  } catch (error) {
    if (error instanceof SyntaxError) return 400;
    if (error instanceof PrayError)
      return error.kind === "integrity" ? 403 : 413;
    throw error;
  }
}
