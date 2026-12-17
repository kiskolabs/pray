# frozen_string_literal: true

require "spec_helper"
require "open3"
require "tmpdir"

RSpec.describe "Git path forks" do
  let(:fixture) { File.expand_path("../../../../fixtures/resolver/git-path-fork", __dir__) }
  let(:history) { JSON.parse(File.read(File.join(fixture, "history.json"))) }

  around do |example|
    Dir.mktmpdir("pray-git-fork-") do |workspace|
      @origin = File.join(workspace, "origin")
      @project = File.join(workspace, "project")
      @cache = File.join(workspace, "cache")
      @home = File.join(workspace, "home")
      FileUtils.mkdir_p([@origin, @project, @home])
      FileUtils.cp_r(File.join(fixture, "fork"), @project)
      FileUtils.cp(File.join(fixture, "Prayfile"), @project)
      path = File.join(@project, "fork/fork.prayspec")
      File.write(path, File.read(path).sub(%r{https://[^"]+}, "file://#{@origin}"))
      git(@origin, "init", "-b", "main")
      git(@origin, "config", "user.name", "Pray Test")
      git(@origin, "config", "user.email", "pray@example.com")
      git(@origin, "config", "commit.gpgsign", "false")
      commit("base")
      example.run
    end
  end

  def git(directory, *arguments)
    output, status = Open3.capture2e("git", "-C", directory, *arguments)
    raise output unless status.success?

    output.strip
  end

  def commit(stage)
    directory = File.join(@origin, "skills/review")
    FileUtils.mkdir_p(directory)
    history.fetch(stage).each { |name, bytes| File.write(File.join(directory, name), bytes) }
    git(@origin, "add", ".")
    git(@origin, "commit", "-m", stage)
    git(@origin, "rev-parse", "HEAD")
  end

  def cli(*arguments, success: true)
    executable = File.expand_path("../../bin/pray", __dir__)
    output, status = Open3.capture2e(
      {"PRAY_CACHE" => @cache, "PRAY_HOME" => @home},
      RbConfig.ruby, executable, *arguments, chdir: @project
    )
    expect(status.success?).to eq(success), output
    output
  end

  def locked
    Pray.read_lockfile(File.join(@project, "Prayfile.lock")).package.first.git_upstream
  end

  it "imports and updates the mapped files while preserving local edits" do
    cli("plan")
    mapped = File.join(@project, "fork/vendor/review/SKILL.md")
    expect(File.exist?(mapped)).to be false
    cli("install")
    expect(File.read(mapped)).to eq(history.fetch("base").fetch("SKILL.md"))
    lock_document = PerfectTOML.parse(File.read(File.join(@project, "Prayfile.lock")))
    expect(lock_document.fetch("source")).to eq([])
    base = locked.commit
    git(@origin, "commit", "--allow-empty", "-m", "same tree")
    expect(cli("outdated", "--remote")).to include("All packages up to date")
    cli("update")
    expect(locked.commit).to eq(base)
    next_commit = commit("upstream")
    File.write(mapped, history.fetch("independent_local_edit"))
    cli("install")
    expect(locked.commit).to eq(base)
    expect(cli("outdated", "--remote")).to include("sample/fork", next_commit)
    cli("update", "sample/fork", "--dry-run")
    expect(locked.commit).to eq(base)
    cli("update", "sample/fork")
    expect(File.read(mapped)).to eq(history.fetch("merged"))
    expect(locked.commit).to eq(next_commit)
  end

  it "previews a mapped file export and publishes its bytes without the Git declaration" do
    File.write(File.join(@project, "Prayfile"), <<~PRAY)
      prayfile "1"
      pray "sample/fork", path: "fork", file: "REVIEW.md"
    PRAY
    spec = File.join(@project, "fork/fork.prayspec")
    File.write(spec, File.read(spec).sub('"fragment"', '"file"'))
    expect(cli("plan")).to include("REVIEW.md")
    expect(cli("render", success: false)).to include("pray install")
    expect(File.exist?(File.join(@project, "REVIEW.md"))).to be false
    cli("install")
    expect(File.binread(File.join(@project, "REVIEW.md"))).to eq(history.fetch("base").fetch("SKILL.md"))
    cli("package")
    archive = Dir[File.join(@project, ".pray/packages/*.praypkg")].fetch(0)
    unpacked = File.join(@project, "unpacked")
    FileUtils.mkdir_p(unpacked)
    Pray::Archive.unpack_praypkg(File.binread(archive), unpacked)
    expect(Pray.parse_package_spec(File.read(File.join(unpacked, "fork.prayspec"))).git_upstream).to be_nil
  end

  it "rejects an overlapping update and rechecks trust on a warm cache" do
    cli("install")
    commit("upstream")
    mapped = File.join(@project, "fork/vendor/review/SKILL.md")
    lock_path = File.join(@project, "Prayfile.lock")
    File.write(mapped, history.fetch("conflicting_local_edit"))
    before = [File.binread(mapped), File.binread(lock_path)]
    expect(cli("outdated", "--remote")).to include("sample/fork Git upstream")
    expect(cli("update", success: false)).to include("upstream merge conflict", "SKILL.md")
    expect([File.binread(mapped), File.binread(lock_path)]).to eq(before)
    File.write(File.join(@home, "trust.toml"), "[default]\nrequire_signed_commit = true\n")
    expect(cli("install", "--offline", success: false)).to include("signature")
    expect([File.binread(mapped), File.binread(lock_path)]).to eq(before)
  end

  it "imports into an origin cache that has commits but omits their blobs" do
    git(@origin, "config", "uploadpack.allowFilter", "true")
    url = "file://#{@origin}"
    repository = File.join(@cache, "git", Digest::SHA256.hexdigest(url)[0, 16])
    FileUtils.mkdir_p(File.dirname(repository))
    git(@project, "clone", "--bare", "--filter=blob:none", url, repository)
    cli("install")
    FileUtils.rm_rf(@origin)
    cli("install", "--offline", "--frozen")
  end

  it "peels tags and rejects unrelated tag updates until the fork selects a full commit" do
    spec = File.join(@project, "fork/fork.prayspec")
    File.write(spec, File.read(spec).sub('branch: "main"', 'tag: "review"'))
    git(@origin, "-c", "tag.gpgSign=false", "tag", "-a", "review", "-m", "base")
    cli("install")
    base = locked.commit
    git(@origin, "checkout", "--orphan", "replacement")
    next_commit = commit("upstream")
    git(@origin, "-c", "tag.gpgSign=false", "tag", "-f", "-a", "review", "-m", "replacement")
    expect(cli("update", success: false)).to include("does not descend from locked commit")
    expect(locked.commit).to eq(base)

    File.write(spec, File.read(spec).sub('tag: "review"', "rev: \"#{next_commit}\""))
    cli("update")
    expect(locked.commit).to eq(next_commit)
  end

  it "recovers the exact base from a bundle and preserves project bytes" do
    cli("install")
    base = locked.commit
    bundle = File.join(File.dirname(@project), "backup.bundle")
    git(@origin, "bundle", "create", bundle, "main")
    wrong_bundle = File.join(File.dirname(@project), "wrong.bundle")
    git(@origin, "checkout", "--orphan", "replacement")
    commit("upstream")
    git(@origin, "bundle", "create", wrong_bundle, "replacement")
    paths = %w[Prayfile.lock fork/fork.prayspec fork/vendor/review/SKILL.md AGENTS.md]
    before = paths.map { |path| File.binread(File.join(@project, path)) }
    cli("upstream", "recover", "sample/fork", "--from", "../wrong.bundle", success: false)
    FileUtils.rm_rf(@cache)
    cli("upstream", "recover", "sample/fork")
    cli("clean")
    repository = Dir[File.join(@cache, "git/*")].fetch(0)
    git(repository, "gc", "--prune=now")
    FileUtils.mv(@origin, File.join(File.dirname(@project), "backup-repo"))
    cli("install", "--offline", "--frozen")
    FileUtils.rm_rf(@cache)
    cli("upstream", "recover", "sample/fork", "--from", "../backup-repo")
    FileUtils.rm_rf(@cache)
    expect(cli("install", "--offline", success: false)).to include(base, "pray upstream recover sample/fork")
    cli("upstream", "recover", "sample/fork", "--from", "../backup.bundle")
    cli("install", "--offline", "--frozen")
    expect(paths.map { |path| File.binread(File.join(@project, path)) }).to eq(before)
  end
end
