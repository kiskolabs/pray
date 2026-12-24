import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { readLockfile, writeLockfile } from "pray-core/lockfile/index.js";

export class UpdateFixture {
  readonly root = mkdtempSync(join(tmpdir(), "pray-update-"));
  readonly consumer = join(this.root, "consumer");
  readonly source = join(this.root, "source");
  readonly distribution = join(this.root, "distribution");
  readonly environment = {
    ...process.env,
    PRAY_PATH: undefined,
    PRAY_FILE_PATH: undefined,
    PRAY_ENV: undefined,
    PRAY_HOME: join(this.root, "home"),
    PRAY_CACHE: join(this.root, "cache"),
    PRAY_TRUST_ASSUME_YES: "1",
  };

  constructor(
    constraint: string,
    readonly subdir?: string,
  ) {
    for (const directory of [
      "source/package/exports",
      "consumer/rules",
      "distribution",
    ])
      mkdirSync(join(this.root, directory), { recursive: true });
    writeFileSync(
      join(this.source, "Prayfile"),
      'prayfile "1"\npray "sample/files", ">= 1.0", path: "package"\n',
    );
    this.git(["init", "-b", "main"]);
    this.git(["config", "user.name", "Pray Test"]);
    this.git(["config", "user.email", "pray@pray-git.f1a7c92e"]);
    this.publish("1.0.0");
    writeFileSync(
      join(this.consumer, "rules/rules.prayspec"),
      `Package::Specification.new do |spec|
  spec.name = "sample/rules"
  spec.version = "1.0.0"
  spec.files = ["rules.md"]
  spec.exports = { "rules" => { type: "fragment", path: "rules.md" } }
end
`,
    );
    writeFileSync(join(this.consumer, "rules/rules.md"), "old rules\n");
    writeFileSync(
      join(this.consumer, "Prayfile"),
      `prayfile "1"
source "dist", ${this.subdir ? `git: "file://${this.distribution}", subdir: "${this.subdir}"` : `"git+file://${this.distribution}"`}
tree "skills" do
  pray "sample/files", "${constraint}", source: "dist"
end
compose "INSTRUCTIONS.md" do
  pray "sample/rules", "~> 1.0", path: "rules"
end
`,
    );
    this.success(["install"]);
  }

  publish(version: string): void {
    writeFileSync(join(this.source, "package/LICENSE"), "Fixture terms\n");
    writeFileSync(
      join(this.source, "package/files.prayspec"),
      `Package::Specification.new do |spec|
  spec.name = "sample/files"
  spec.version = "${version}"
  spec.license = "MIT"
  spec.authors = ["Fixture team"]
  spec.files = ["LICENSE", "exports/a.md", "exports/b.md"]
  spec.exports = { "files" => { type: "folder", path: "exports" } }
end
`,
    );
    for (const name of ["a.md", "b.md"])
      writeFileSync(join(this.source, "package/exports", name), version);
    const output = this.run(
      ["publish", "--root", join(this.distribution, this.subdir ?? "prayers")],
      this.source,
    );
    assert.equal(output.status, 0, output.stderr);
    this.git(["add", "-A"]);
    this.git(["commit", "-m", version]);
  }

  omitLedger(): void {
    const path = join(this.consumer, "Prayfile.lock");
    const lockfile = readLockfile(path);
    lockfile.provisioned = [];
    lockfile.generated_by = "pray 1.9.1";
    writeLockfile(path, lockfile);
  }

  run(
    argumentsList: string[],
    directory = this.consumer,
    trace?: { file: string; fd: number },
  ) {
    return spawnSync(
      process.execPath,
      [
        fileURLToPath(new URL("../bin/pray.js", import.meta.url)),
        ...argumentsList,
      ],
      {
        cwd: directory,
        env: trace
          ? { ...this.environment, GIT_TRACE2_EVENT: trace.file }
          : this.environment,
        stdio: ["ignore", "pipe", trace?.fd ?? "pipe"],
        encoding: "utf8",
      },
    );
  }

  success(argumentsList: string[]) {
    const output = this.run(argumentsList);
    assert.equal(output.status, 0, output.stderr);
    return output;
  }

  private git(argumentsList: string[]): void {
    const output = spawnSync(
      "git",
      [
        "-c",
        "commit.gpgsign=false",
        "-c",
        "core.hooksPath=/dev/null",
        ...argumentsList,
      ],
      {
        cwd: this.distribution,
        encoding: "utf8",
      },
    );
    assert.equal(output.status, 0, output.stderr);
  }
}
