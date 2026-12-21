import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { it } from "node:test";
import { syncDistributionRoot } from "./index.js";

it("does not follow a peer's redirect during sync", async () => {
  const root = mkdtempSync(join(tmpdir(), "pray-sync-"));
  const visits: string[] = [];
  const server = createServer((request, response) => {
    visits.push(request.url ?? "");
    if (request.url === "/other") response.end('{"packages":[]}');
    else response.writeHead(302, { location: "/other" }).end();
  });
  try {
    await new Promise<void>((ready, reject) => {
      server.once("error", reject);
      server.listen(0, "127.0.0.1", ready);
    });
    const address = server.address();
    assert.ok(address && typeof address !== "string");
    await assert.rejects(
      syncDistributionRoot(root, [`http://127.0.0.1:${address.port}`]),
    );
    assert.deepEqual(visits, ["/v1/index.json"]);
  } finally {
    server.close();
    rmSync(root, { recursive: true, force: true });
  }
});

it("keeps artifact downloads on the approved origin", async () => {
  const root = mkdtempSync(join(tmpdir(), "pray-sync-"));
  const visits: string[] = [];
  const server = createServer((request, response) => {
    visits.push(request.url ?? "");
    if (request.url === "/v1/index.json") {
      response.end(JSON.stringify({ packages: ["sample/base"] }));
    } else {
      response.end(
        JSON.stringify({
          name: "sample/base",
          versions: [
            {
              version: "1.0.0",
              artifact: "///127.0.0.1:0/other",
              artifact_hash: "hash",
              tree_hash: "tree",
            },
          ],
        }),
      );
    }
  });
  try {
    await new Promise<void>((ready, reject) => {
      server.once("error", reject);
      server.listen(0, "127.0.0.1", ready);
    });
    const address = server.address();
    assert.ok(address && typeof address !== "string");
    await assert.rejects(
      syncDistributionRoot(root, [`http://127.0.0.1:${address.port}`]),
      /artifact path must be relative/,
    );
    assert.deepEqual(visits, [
      "/v1/index.json",
      "/v1/packages/sample/base.json",
    ]);
  } finally {
    server.close();
    rmSync(root, { recursive: true, force: true });
  }
});
