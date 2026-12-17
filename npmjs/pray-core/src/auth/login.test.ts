import assert from "node:assert/strict";
import { mkdtempSync, rmSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, it } from "node:test";
import { PrayError } from "../errors.js";
import { parseLoginArguments } from "./login.js";
import { loadSessions, persistSession, sessionFilePath } from "./session.js";

describe("login parsing", () => {
  it("requires server email and exactly one auth mode", () => {
    assert.throws(
      () => parseLoginArguments(["--email", "a@pray-fixture.7c3e9a1b"]),
      (error: unknown) =>
        error instanceof PrayError &&
        error.message.includes("at least one --server"),
    );
    assert.throws(
      () =>
        parseLoginArguments([
          "--server",
          "http://127.0.0.1:9",
          "--email",
          "a@pray-fixture.7c3e9a1b",
        ]),
      (error: unknown) =>
        error instanceof PrayError &&
        error.message.includes("exactly one authentication mode"),
    );
  });

  it("accepts passkey mode", () => {
    const options = parseLoginArguments([
      "--server",
      "http://127.0.0.1:9",
      "--email",
      "a@pray-fixture.7c3e9a1b",
      "--passkey-key",
      "/tmp/key",
      "--credential-id",
      "cred-1",
    ]);
    assert.equal(options.passkeyKey, "/tmp/key");
    assert.equal(options.credentialId, "cred-1");
    assert.equal(options.sshAgent, false);
  });

  it("reports unknown flags as usage errors", () => {
    assert.throws(
      () => parseLoginArguments(["--unknown"]),
      (error: unknown) => error instanceof PrayError && error.exitCode() === 2,
    );
  });
});

describe("session persistence", () => {
  it("stores and replaces sessions by server url", () => {
    const root = mkdtempSync(join(tmpdir(), "pray-session-"));
    const previousHome = process.env.PRAY_HOME;
    process.env.PRAY_HOME = join(root, "user-home");
    try {
      persistSession(root, {
        server_url: "http://a",
        email: "a@pray-fixture.7c3e9a1b",
        token: "t1",
        kind: "passkey",
      });
      persistSession(root, {
        server_url: "http://b",
        email: "b@pray-fixture.7c3e9a1b",
        token: "t2",
        kind: "ssh_key",
      });
      persistSession(root, {
        server_url: "http://a",
        email: "a2@pray-fixture.7c3e9a1b",
        token: "t3",
        kind: "passkey",
      });
      const sessions = loadSessions(sessionFilePath(root));
      assert.equal(sessions?.length, 2);
      assert.equal(
        sessions?.find((entry) => entry.server_url === "http://a")?.email,
        "a2@pray-fixture.7c3e9a1b",
      );
      if (process.platform !== "win32") {
        assert.equal(statSync(sessionFilePath(root)).mode & 0o777, 0o600);
      }
    } finally {
      if (previousHome === undefined) delete process.env.PRAY_HOME;
      else process.env.PRAY_HOME = previousHome;
      rmSync(root, { recursive: true, force: true });
    }
  });
});
