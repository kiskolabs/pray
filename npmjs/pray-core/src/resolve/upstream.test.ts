import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { describe, it } from "node:test";
import { PrayError } from "../errors.js";
import { ensureLockedUpstreamMatches } from "./upstream.js";
import {
  mergeContentFiles,
  nextUpstreamConstraint,
  overlayDriftLine,
  overlayFileChanges,
  tryMergeContentFiles,
  upstreamMergeConflictMessage,
} from "./upstream-merge.js";

describe("package upstream", () => {
  const fixtures = JSON.parse(
    readFileSync(
      new URL("../../../../fixtures/fork-line-merge.json", import.meta.url),
      "utf8",
    ),
  ) as Array<
    { label: string; base: string; upstream: string; local: string } & (
      | { merged: string }
      | { conflict: string }
    )
  >;
  for (const fixture of fixtures) {
    it(fixture.label, () => {
      const tree = (content: string) =>
        new Map([["SKILL.md", Buffer.from(content)]]);
      const merge = () =>
        mergeContentFiles(
          tree(fixture.base),
          tree(fixture.upstream),
          tree(fixture.local),
        );
      if ("merged" in fixture) {
        assert.deepEqual(merge(), tree(fixture.merged));
      } else {
        assert.throws(
          merge,
          (error: Error) =>
            error.message.includes("SKILL.md") &&
            error.message.includes(fixture.conflict),
        );
      }
    });
  }

  it("rejects content that no longer matches the locked upstream", () => {
    assert.throws(
      () =>
        ensureLockedUpstreamMatches(
          {
            name: "sample/base",
            version: "1.4.3",
            source: "sample",
            tree_hash: "sha256:old",
            artifact_hash: "sha256:artifact",
          },
          {
            name: "sample/base",
            version: "1.4.3",
            source: "sample",
            tree_hash: "sha256:changed",
            artifact_hash: "sha256:artifact",
          },
        ),
      /locked upstream tree hash mismatch/,
    );
  });

  it("takes the new tree for a clean replica", () => {
    const oldContent = new Map([["exports/a.md", Buffer.from("old")]]);
    const newContent = new Map([["exports/a.md", Buffer.from("new")]]);
    const merged = mergeContentFiles(oldContent, newContent, oldContent);
    assert.equal(merged.get("exports/a.md")?.toString(), "new");
  });

  it("conflicts when a local edit overlaps an upstream change", () => {
    const oldContent = new Map([["exports/a.md", Buffer.from("old")]]);
    const newContent = new Map([["exports/a.md", Buffer.from("new")]]);
    const localContent = new Map([["exports/a.md", Buffer.from("edit")]]);
    assert.throws(
      () => mergeContentFiles(oldContent, newContent, localContent),
      (error: unknown) =>
        error instanceof PrayError && error.message.includes("exports/a.md"),
    );
  });

  it("bounds text from many conflicting files and escapes terminal controls", () => {
    const tree = (side: string) => {
      const line = Buffer.from(`${side} escape=\u001b${"é".repeat(8192)}end`);
      return new Map(
        Array.from({ length: 25 }, (_, index) => [
          `file-${String(index).padStart(2, "0")}.md`,
          line,
        ]),
      );
    };
    assert.throws(
      () => mergeContentFiles(tree("base"), tree("upstream"), tree("local")),
      (error: Error) =>
        Buffer.byteLength(error.message) < 8 * 1024 + 128 &&
        error.message.includes("file-00.md") &&
        error.message.includes("conflicts omitted") &&
        error.message.includes("escape=\\u001b") &&
        !error.message.includes("\u001b") &&
        !error.message.includes("éend"),
    );
  });

  it("names the fork and every conflicting path", () => {
    const oldContent = new Map([
      ["README.md", Buffer.from("old readme")],
      ["exports/a.md", Buffer.from("old")],
    ]);
    const newContent = new Map([
      ["README.md", Buffer.from("new readme")],
      ["exports/a.md", Buffer.from("new")],
    ]);
    const localContent = new Map([
      ["README.md", Buffer.from("local readme")],
      ["exports/a.md", Buffer.from("edit")],
    ]);
    const paths = tryMergeContentFiles(oldContent, newContent, localContent);
    assert.ok(Array.isArray(paths));
    assert.ok(paths.includes("README.md"));
    assert.ok(paths.includes("exports/a.md"));
    const message = upstreamMergeConflictMessage(
      "fork/base",
      "sample/base",
      "1.4.3",
      "1.4.4",
      paths,
    );
    assert.match(message, /fork\/base/);
    assert.match(message, /sample\/base 1.4.3 to 1.4.4/);
    assert.match(message, /README.md/);
    assert.match(message, /exports\/a.md/);
  });

  it("keeps a local edit when upstream is unchanged", () => {
    const oldContent = new Map([["exports/a.md", Buffer.from("old")]]);
    const localContent = new Map([["exports/a.md", Buffer.from("edit")]]);
    const merged = mergeContentFiles(oldContent, oldContent, localContent);
    assert.equal(merged.get("exports/a.md")?.toString(), "edit");
  });

  it("rewrites an exact upstream pin to the new version", () => {
    assert.equal(nextUpstreamConstraint("= 1.4.3", "1.4.4"), "= 1.4.4");
    assert.equal(nextUpstreamConstraint("1.4.3", "1.4.4"), "= 1.4.4");
    assert.equal(nextUpstreamConstraint("~> 1.4", "1.4.4"), "~> 1.4");
  });

  it("omits a file removed from upstream when local still matches old", () => {
    const oldContent = new Map([["gone.md", Buffer.from("old")]]);
    const newContent = new Map();
    const localContent = new Map([["gone.md", Buffer.from("old")]]);
    const merged = mergeContentFiles(oldContent, newContent, localContent);
    assert.equal(merged.has("gone.md"), false);
  });

  it("conflicts when the fork deleted a file upstream then changed", () => {
    const oldContent = new Map([["exports/drop.md", Buffer.from("old")]]);
    const newContent = new Map([["exports/drop.md", Buffer.from("new")]]);
    const paths = tryMergeContentFiles(oldContent, newContent, new Map());
    assert.ok(Array.isArray(paths));
    assert.ok((paths as string[]).includes("exports/drop.md"));
  });

  it("omits a path both sides deleted", () => {
    const oldContent = new Map([["exports/drop.md", Buffer.from("old")]]);
    const merged = mergeContentFiles(oldContent, new Map(), new Map());
    assert.equal(merged.has("exports/drop.md"), false);
  });

  it("keeps a fork deletion when upstream is unchanged", () => {
    const oldContent = new Map([["exports/drop.md", Buffer.from("old")]]);
    const merged = mergeContentFiles(oldContent, oldContent, new Map());
    assert.equal(merged.has("exports/drop.md"), false);
  });

  it("names overlay drift for changed local-only and missing paths", () => {
    const localContent = new Map([
      ["README.md", Buffer.from("edit")],
      ["extra.md", Buffer.from("local")],
    ]);
    const upstreamContent = new Map([
      ["README.md", Buffer.from("base")],
      ["gone.md", Buffer.from("upstream")],
    ]);
    const changes = overlayFileChanges(localContent, upstreamContent);
    assert.deepEqual(changes, [
      ["README.md", "changed"],
      ["extra.md", "local_only"],
      ["gone.md", "missing"],
    ]);
    assert.match(
      overlayDriftLine(
        "fork/base",
        "sample/base",
        "1.4.3",
        "README.md",
        "changed",
      ),
      /differs/,
    );
  });
});
