import { PrayError } from "../errors.js";
import { readBoundedHttpBody } from "./body.js";

function redactedUrl(url: string): string {
  try {
    const parsed = new URL(url);
    if (parsed.username.length === 0 && parsed.password.length === 0) {
      return url;
    }
    parsed.username = "***";
    parsed.password = "";
    return parsed.toString();
  } catch {
    return url;
  }
}

export async function httpGet(
  url: string,
  redirect: "follow" | "manual" = "follow",
): Promise<Buffer> {
  const response = await fetch(url, { redirect });
  if (!response.ok) {
    throw PrayError.resolution(
      `HTTP request failed for ${redactedUrl(url)}: ${response.status}`,
    );
  }
  return readBoundedHttpBody(response);
}

export async function httpGetText(url: string): Promise<string> {
  return (await httpGet(url)).toString("utf8");
}

export async function httpPut(
  url: string,
  contentType: string,
  body: Buffer | string,
): Promise<void> {
  const response = await fetch(url, {
    method: "PUT",
    headers: { "Content-Type": contentType },
    body: typeof body === "string" ? body : new Uint8Array(body),
  });
  if (!response.ok) {
    throw PrayError.resolution(
      `HTTP upload failed for ${redactedUrl(url)}: ${response.status}`,
    );
  }
}

export async function httpPost(
  url: string,
  contentType: string,
  body: Buffer | string,
): Promise<void> {
  await httpPostJson(url, contentType, body);
}

export async function httpPostJson(
  url: string,
  contentType: string,
  body: Buffer | string,
): Promise<Buffer> {
  const response = await fetch(url, {
    method: "POST",
    redirect: "manual",
    headers: { "Content-Type": contentType },
    body: typeof body === "string" ? body : new Uint8Array(body),
  });
  const responseBody = await readBoundedHttpBody(response);
  if (!response.ok) {
    throw PrayError.resolution(
      `HTTP request failed for ${redactedUrl(url)}: ${response.status}: ${responseBody.toString("utf8")}`,
    );
  }
  return responseBody;
}

export function joinUrl(base: string, path: string): string {
  const normalizedBase = base.endsWith("/") ? base : `${base}/`;
  const normalizedPath = path.startsWith("/") ? path.slice(1) : path;
  return new URL(normalizedPath, normalizedBase).toString();
}

export function isRemoteUrl(sourceUrl: string): boolean {
  return (
    sourceUrl.startsWith("http://") ||
    sourceUrl.startsWith("https://") ||
    sourceUrl.startsWith("pray+ssh://") ||
    sourceUrl.startsWith("ssh+pray://")
  );
}

export function isLocalSourceUrl(sourceUrl: string): boolean {
  return !isRemoteUrl(sourceUrl);
}
