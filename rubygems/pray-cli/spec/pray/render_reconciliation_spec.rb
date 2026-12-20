# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require "open3"

RSpec.describe "render reconciliation" do
  let(:pray_executable) { File.expand_path("../../bin/pray", __dir__) }
  let(:workspace) { Dir.mktmpdir("pray-render-reconciliation-") }

  after { FileUtils.rm_rf(workspace) }

  it "checks the bytes that render would write" do
    source = File.expand_path("../../../../examples/simple-project", __dir__)
    Dir.children(source).each { |entry| FileUtils.cp_r(File.join(source, entry), workspace) }
    _stdout, stderr, status = run_pray("install")
    expect(status).to be_success, stderr
    destination = File.join(workspace, "INSTRUCTIONS.md")
    expect(run_pray("render", "--check")[2]).to be_success

    File.write(destination, File.read(destination).delete_suffix("\n"))
    expect(run_pray("render", "--check")[2]).not_to be_success
    _stdout, stderr, status = run_pray("render")
    expect(status).to be_success, stderr
    expect(run_pray("render", "--check")[2]).to be_success

    File.write(destination, "#{File.read(destination)}\n")
    before = File.binread(destination)

    _stdout, stderr, status = run_pray("render", "--check")
    expect(status).to be_success, stderr
    expect(File.binread(destination)).to eq(before)

    stdout, stderr, status = run_pray("plan")
    expect(status).to be_success, stderr
    expect(stdout).to include("Target INSTRUCTIONS.md: unchanged")
    expect(run_pray("drift")[2]).to be_success

    _stdout, stderr, status = run_pray("install", "--frozen")
    expect(status).to be_success, stderr
    expect(File.binread(destination)).to eq(before)
  end

  it "reports repeated blocks without rewriting the destination or lock" do
    write_two_package_project
    expect(run_pray("install")[2]).to be_success
    destination = File.join(workspace, "AGENTS.md")
    File.binwrite(destination, File.binread(destination) * 2)
    paths = [destination, File.join(workspace, "Prayfile.lock")]
    before = paths.map { |path| File.binread(path) }

    {["render", "--check"] => 5, ["drift"] => 6}.each do |args, code|
      _stdout, stderr, status = run_pray(*args)
      expect(status.exitstatus).to eq(code), stderr
      expect(paths.map { |path| File.binread(path) }).to eq(before)
    end
  end

  it "removes only an unchanged span retired by the previous lock" do
    write_two_package_project
    _stdout, stderr, status = run_pray("install")
    expect(status).to be_success, stderr
    previous = Pray.read_lockfile(File.join(workspace, "Prayfile.lock"))
    retired_id = previous.managed_span.find { |span| span.package == "sample/one" }.id

    _stdout, stderr, status = run_pray("remove", "sample/one")
    expect(status).to be_success, stderr
    destination = File.read(File.join(workspace, "AGENTS.md"))
    expect(destination).not_to include("pray:#{retired_id}")
    expect(destination).to include("Two body")
    expect(run_pray("verify", "--strict")[2]).to be_success
  end

  it "keeps drift clean for a current target without managed spans" do
    File.write(File.join(workspace, "Prayfile"), <<~PRAYFILE)
      prayfile "1"
      compose "AGENTS.md" do
      end
    PRAYFILE

    _stdout, stderr, status = run_pray("install")
    expect(status).to be_success, stderr
    expect(run_pray("plan")[2]).to be_success
    expect(run_pray("drift")[2]).to be_success
  end

  it "accepts the installed compose layout in frozen and locked mode" do
    write_two_package_project
    FileUtils.mkdir_p(File.join(workspace, ".agents"))
    File.write(File.join(workspace, ".agents/project.md"), "Local guidance\n")
    manifest = File.join(workspace, "Prayfile")
    File.write(manifest, File.read(manifest).sub('compose "AGENTS.md" do', "compose \"AGENTS.md\" do\n  pray \".agents/project.md\""))
    destination = File.join(workspace, "AGENTS.md")
    expect(run_pray("install")[2]).to be_success
    File.write(destination, "# Existing project notes\n#{File.read(destination)}")
    expect(run_pray("install")[2]).to be_success
    paths = [destination, File.join(workspace, "Prayfile.lock")]
    before = paths.map { |path| File.binread(path) }
    %w[--frozen --locked].each do |flag|
      _stdout, stderr, status = run_pray("install", flag)
      expect(status).to be_success, stderr
      expect(paths.map { |path| File.binread(path) }).to eq(before)
    end
  end

  it "rejects a missing provisioned file under frozen install without repairing it" do
    write_package("rules", "Rule body")
    spec = File.join(workspace, "packages/rules/sample-rules.prayspec")
    File.write(spec, File.read(spec).sub('type: "fragment"', 'type: "file"'))
    File.write(File.join(workspace, "Prayfile"), <<~PRAYFILE)
      prayfile "1"
      pray "sample/rules", path: "packages/rules", file: "RULES.md"
    PRAYFILE
    _stdout, stderr, status = run_pray("install")
    expect(status).to be_success, stderr
    destination = File.join(workspace, "RULES.md")
    File.delete(destination)
    expect(run_pray("install", "--frozen")[2]).not_to be_success
    expect(File.exist?(destination)).to be false
  end

  it "refuses to overwrite an edited active managed span" do
    write_two_package_project
    _stdout, stderr, status = run_pray("install")
    expect(status).to be_success, stderr
    destination = File.join(workspace, "AGENTS.md")
    edited = File.read(destination).sub("One body", "Manual one body")
    File.write(destination, edited)

    _stdout, stderr, status = run_pray("render")
    expect(status).not_to be_success
    expect(stderr).to include("differs from lock and from fresh render")
    expect(stderr).to include("Restore the managed block")
    expect(stderr).not_to include("rerun `pray install`")
    expect(stderr).not_to include("--force")
    expect(File.read(destination)).to eq(edited)
  end

  it "adopts when dest matches fresh despite a stale lock" do
    write_local_compose_project
    _stdout, stderr, status = run_pray("install")
    expect(status).to be_success, stderr
    lock_path = File.join(workspace, "Prayfile.lock")
    stale_lock = File.read(lock_path)
    destination = File.join(workspace, "AGENTS.md")

    File.write(File.join(workspace, ".agents/project.md"), "Local guidance\nAdopted local guidance\n")
    File.write(
      destination,
      File.read(destination).sub("Local guidance\n", "Local guidance\nAdopted local guidance\n")
    )
    File.write(lock_path, stale_lock)

    _stdout, stderr, status = run_pray("install")
    expect(status).to be_success, stderr
    expect(File.read(lock_path)).not_to eq(stale_lock)
    expect(File.read(destination)).to include("Adopted local guidance")
  end

  it "preserves an edited span retired by the previous lock" do
    write_two_package_project
    _stdout, stderr, status = run_pray("install")
    expect(status).to be_success, stderr
    destination = File.join(workspace, "AGENTS.md")
    File.write(destination, File.read(destination).sub("One body", "Edited one body"))

    _stdout, stderr, status = run_pray("remove", "sample/one")
    expect(status).to be_success, stderr
    expect(File.read(destination)).to include("Edited one body")
    _stdout, stderr, status = run_pray("verify", "--strict")
    expect(status).not_to be_success
    expect(stderr).to include("Inspect and remove the block explicitly")
  end

  it "makes render agree with render check when a span is retired" do
    write_two_package_project
    _stdout, stderr, status = run_pray("install")
    expect(status).to be_success, stderr
    previous = Pray.read_lockfile(File.join(workspace, "Prayfile.lock"))
    retired_id = previous.managed_span.find { |span| span.package == "sample/one" }.id
    manifest = File.read(File.join(workspace, "Prayfile"))
    File.write(File.join(workspace, "Prayfile"), manifest.lines.reject { |line| line.include?("sample/one") }.join)

    expect(run_pray("render", "--check")[2]).not_to be_success
    _stdout, stderr, status = run_pray("render")
    expect(status).to be_success, stderr
    expect(File.read(File.join(workspace, "AGENTS.md"))).not_to include("pray:#{retired_id}")
    expect(run_pray("render", "--check")[2]).to be_success
  end

  it "preserves an unknown span and gives manual removal guidance" do
    write_two_package_project
    _stdout, stderr, status = run_pray("install")
    expect(status).to be_success, stderr
    destination = File.join(workspace, "AGENTS.md")
    File.write(destination, "#{File.read(destination)}<!-- pray:unknown1 -->\nUnknown\n<!-- pray:unknown1 -->\n")

    expect(run_pray("install")[2]).to be_success
    expect(File.read(destination)).to include("pray:unknown1")
    _stdout, stderr, status = run_pray("verify", "--strict")
    expect(status).not_to be_success
    expect(stderr).to include("Inspect and remove the block explicitly")
    expect(stderr).not_to include("run `pray install` to reconcile")
  end

  def write_two_package_project
    File.write(File.join(workspace, "Prayfile"), <<~PRAYFILE)
      prayfile "1"
      compose "AGENTS.md" do
        pray "sample/one", path: "packages/one"
        pray "sample/two", path: "packages/two"
      end
    PRAYFILE
    write_package("one", "One body")
    write_package("two", "Two body")
  end

  def write_local_compose_project
    FileUtils.mkdir_p(File.join(workspace, ".agents"))
    File.write(File.join(workspace, "Prayfile"), <<~PRAYFILE)
      prayfile "1"
      compose "AGENTS.md" do
        pray ".agents/project.md"
      end
    PRAYFILE
    File.write(File.join(workspace, ".agents/project.md"), "Local guidance\n")
  end

  def write_package(name, body)
    root = File.join(workspace, "packages", name)
    FileUtils.mkdir_p(File.join(root, "exports"))
    File.write(File.join(root, "exports", "rules.md"), "#{body}\n")
    File.write(File.join(root, "sample-#{name}.prayspec"), <<~SPEC)
      Package::Specification.new do |spec|
        spec.name = "sample/#{name}"
        spec.version = "1.0.0"
        spec.files = ["exports/rules.md"]
        spec.exports = {"rules" => {type: "fragment", path: "exports/rules.md"}}
      end
    SPEC
  end

  def run_pray(*arguments)
    Open3.capture3("ruby", pray_executable, "--path", workspace, *arguments)
  end
end
