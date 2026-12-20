# frozen_string_literal: true

require "spec_helper"

RSpec.describe "destination recovery" do
  let(:root) { Dir.mktmpdir("pray-destination-recovery-") }
  let(:manifest_path) { File.join(root, "Prayfile") }

  before do
    FileUtils.mkdir_p(File.join(root, "package/files"))
    File.write(manifest_path, <<~PRAYFILE)
      prayfile "1"
      tree "skills" do
        pray "sample/files", "~> 1.0", path: "package"
      end
      compose "INSTRUCTIONS.md" do
        pray "local.md"
      end
    PRAYFILE
    File.write(File.join(root, "local.md"), "old rules\n")
    File.write(File.join(root, "package/files.prayspec"), <<~SPEC)
      Package::Specification.new do |spec|
        spec.name = "sample/files"
        spec.version = "1.0.0"
        spec.files = ["files/a.md", "files/b.md"]
        spec.exports = { "files" => { type: "folder", path: "files" } }
      end
    SPEC
    %w[a.md b.md].each { |name| File.write(File.join(root, "package/files", name), "old content") }
    Pray::CLI.run(["--path", root, "install"])
  end

  after do
    FileUtils.rm_rf(root)
  end

  it "keeps both interrupted writes until the operator resolves the conflict" do
    lock = File.join(root, "Prayfile.lock")
    original = File.binread(lock)
    paths = %w[a.md b.md].map { |name| File.join(root, "skills/files", name) }
    %w[a.md b.md].each { |name| File.write(File.join(root, "package/files", name), "candidate") }
    pid = fork do
      allow(Pray::Transaction).to receive(:replace).and_wrap_original do |replace, file, *args|
        exit!(91) if File.basename(file) == "Prayfile.lock"
        replace.call(file, *args)
      end
      Pray::CLI.run(["--path", root, "install"])
      exit!(1)
    end
    expect(Process.wait2(pid).last.exitstatus).to eq(91)
    expect(paths.map { |path| File.read(path) }).to eq(%w[candidate candidate])
    expect(File.binread(lock)).to eq(original)
    File.write(paths.first, "operator")
    %w[plan install].each do |command|
      expect { Pray::CLI.run(["--path", root, command]) }.to raise_error(Pray::Error, /changed/)
      expect(paths.map { |path| File.read(path) }).to eq(%w[operator candidate])
      expect(File.binread(lock)).to eq(original)
    end
    saved = File.join(root, "saved")
    File.rename(paths.first, saved)
    Pray::CLI.run(["--path", root, "plan"])
    expect(paths.map { |path| File.read(path) }).to eq(["old content"] * 2)
    expect(File.binread(lock)).to eq(original)
    expect { Pray::CLI.run(["--path", root, "install", "--locked"]) }.to raise_error(Pray::Error)
    expect(paths.map { |path| File.read(path) }).to eq(["old content"] * 2)
    expect(File.binread(lock)).to eq(original)
    Pray::CLI.run(["--path", root, "install"])
    expect(paths.map { |path| File.read(path) }).to eq(%w[candidate candidate])
    expect(File.binread(lock)).not_to eq(original)
    Pray::CLI.run(["--path", root, "verify"])
    expect(File.read(saved)).to eq("operator")
  end

  it "checks the locked source after recreating a missing leaf" do
    missing = File.join(root, "skills/files/b.md")
    File.unlink(missing)
    lock = File.join(root, "Prayfile.lock")
    original = File.binread(lock)
    source = File.join(root, "package/files/a.md")
    allow(Pray::Render).to receive(:write_rendered_targets).and_wrap_original do |write, *args|
      write.call(*args)
      File.write(source, "edit")
    end
    expect { Pray::CLI.run(["--path", root, "install", "--locked"]) }.to raise_error(Pray::Error, /changed/)
    expect(File.exist?(missing)).to be(false)
    expect(File.read(source)).to eq("edit")
    expect(File.binread(lock)).to eq(original)
  end

  it "reports every collision before changing compose output" do
    lock_path = File.join(root, "Prayfile.lock")
    lockfile = Pray.read_lockfile(lock_path)
    destinations = lockfile.provisioned.map(&:path)
    lockfile.provisioned = []
    Pray.write_lockfile(lock_path, lockfile)
    previous_lock = File.read(lock_path)
    compose = File.read(File.join(root, "INSTRUCTIONS.md"))
    File.write(File.join(root, "local.md"), "new rules\n")
    %w[a.md b.md].each { |name| File.write(File.join(root, "package/files", name), "new content") }

    expect { Pray::CLI.run(["--path", root, "install"]) }.to raise_error(Pray::Error) { |error|
      destinations.each { |path| expect(error.message).to include(path) }
      expect(error.message).to include("sample/files", "move")
    }
    expect(File.read(lock_path)).to eq(previous_lock)
    expect(File.read(File.join(root, "INSTRUCTIONS.md"))).to eq(compose)
  end

  it "suggests a recovery that keeps an operator's edits" do
    lockfile = Pray.read_lockfile(File.join(root, "Prayfile.lock"))
    destination = File.join(root, lockfile.provisioned.first.path)
    File.write(destination, "operator changes")
    expect { Pray::CLI.run(["--path", root, "verify"]) }.to raise_error(Pray::Error, /move/)
    FileUtils.mv(destination, "#{destination}.saved")
    Pray::CLI.run(["--path", root, "install"])
    Pray::CLI.run(["--path", root, "verify"])
    expect(File.read("#{destination}.saved")).to eq("operator changes")
  end

  it "rejects unavailable update options before changing the project" do
    manifest = File.read(manifest_path)
    lockfile = File.read(File.join(root, "Prayfile.lock"))
    %w[--major --json --diff --expect].each do |option|
      expect { Pray::CLI.run(["--path", root, "update", option]) }
        .to raise_error(Pray::Error)
      expect(File.read(manifest_path)).to eq(manifest)
      expect(File.read(File.join(root, "Prayfile.lock"))).to eq(lockfile)
    end
    expect { Pray::CLI.run(["--path", root, "update", "--dry-run"]) }
      .to output(/plan: [0-9a-f]{24}\n\z/).to_stdout
    expect(File.read(manifest_path)).to eq(manifest)
    expect(File.read(File.join(root, "Prayfile.lock"))).to eq(lockfile)
  end

  %w[replace prune].each do |operation|
    it "keeps the edit when #{operation} races with the last filesystem operation" do
      lock = File.join(root, "Prayfile.lock")
      original = File.binread(lock)
      if operation == "prune"
        File.write(manifest_path, "prayfile \"1\"\n")
      else
        File.write(File.join(root, "package/files/a.md"), "candidate")
      end
      edited = File.join(root, "skills/files/a.md")
      injected = false
      %i[rename unlink].each do |method|
        allow(File).to receive(method).and_wrap_original do |call, *paths|
          if !injected && paths.any? { |path| File.identical?(path, edited) }
            injected = true
            File.write(edited, "operator")
          end
          call.call(*paths)
        end
      end
      expect { Pray::CLI.run(["--path", root, "install"]) }.to raise_error(Pray::Error, /changed/)
      expect(File.binread(lock)).to eq(original)
      expect(File.read(edited)).to eq("operator")
    end

    it "refuses to #{operation} an export edited after the ownership check" do
      lock = File.join(root, "Prayfile.lock")
      original = File.binread(lock)
      if operation == "prune"
        File.write(manifest_path, "prayfile \"1\"\n")
      else
        %w[a.md b.md].each { |name| File.write(File.join(root, "package/files", name), "candidate") }
      end
      edited = File.join(root, "skills/files/b.md")
      allow(Pray::Transaction).to receive(:replace).and_wrap_original do |replace, path, *args|
        File.write(path, "operator") if File.identical?(path, edited)
        replace.call(path, *args)
      end
      expect { Pray::CLI.run(["--path", root, "install"]) }.to raise_error(Pray::Error, /changed/)
      expect(File.binread(lock)).to eq(original)
      expect(File.read(edited)).to eq("operator")
      expect(File.read(File.join(root, "skills/files/a.md"))).to eq("old content")
    end
  end

  %w[Prayfile Prayfile.lock package/files/a.md].product(%w[install update]).each do |target, command|
    it "#{command} keeps concurrent changes to #{target} and rolls back rendered updates" do
      path = File.join(root, target)
      edited = File.binread(path) + "\n# concurrent edit\n"
      output = File.join(root, "INSTRUCTIONS.md")
      original = File.binread(output)
      File.write(File.join(root, "local.md"), "new rules\n")
      allow(Pray::Render).to receive(:write_rendered_targets).and_wrap_original do |write, *args|
        write.call(*args)
        File.binwrite(path, edited)
      end

      expect { Pray::CLI.run(["--path", root, command]) }.to raise_error(Pray::Error, /changed/)
      expect(File.binread(path)).to eq(edited)
      expect(File.binread(output)).to eq(original)
    end
  end

  it "rejects oversized destinations before changing output" do
    lock_path = File.join(root, "Prayfile.lock")
    destination = File.join(root, Pray.read_lockfile(lock_path).provisioned.first.path)
    File.truncate(destination, 32 * 1024 * 1024 + 1)
    previous_lock = File.read(lock_path)
    compose_path = File.join(root, "INSTRUCTIONS.md")
    previous_compose = File.read(compose_path)
    File.write(File.join(root, "local.md"), "new rules\n")
    expect { Pray::CLI.run(["--path", root, "install"]) }
      .to raise_error(Pray::Error, /32 MiB/)
    expect(File.size(destination)).to eq(32 * 1024 * 1024 + 1)
    expect(File.read(lock_path)).to eq(previous_lock)
    expect(File.read(compose_path)).to eq(previous_compose)
  end

  it "bounds collision reports and counts omitted paths" do
    files = Array.new(105) { |index| "files/#{index.to_s.rjust(3, "0")}.txt" }
    spec_path = File.join(root, "package/files.prayspec")
    File.write(spec_path, File.read(spec_path).sub('["files/a.md", "files/b.md"]', files.inspect))
    files.each do |file|
      File.write(File.join(root, "package", file), "package")
      File.write(File.join(root, "skills", file), "operator")
    end
    expect { Pray::CLI.run(["--path", root, "plan"]) }.to raise_error(Pray::Error) { |error|
      expect(error.message).to include("5 additional destination conflicts")
      expect(error.message.bytesize).to be < 65_536
    }
  end

  it "restores compose, exclusive outputs and pruning after a late lock failure" do
    lock_path = File.join(root, "Prayfile.lock")
    lockfile = Pray.read_lockfile(lock_path)
    File.write(File.join(root, "dropped.txt"), "old export")
    lockfile.provisioned << Pray::ProvisionedFileRecord.new(path: "dropped.txt",
      content_hash: Pray::Hashing.sha256_prefixed("old export"), package: "sample/files", export: "files")
    Pray.write_lockfile(lock_path, lockfile)
    paths = ["Prayfile", "Prayfile.lock", "INSTRUCTIONS.md", *lockfile.provisioned.map(&:path)]
    original = paths.to_h { |path| [path, File.binread(File.join(root, path))] }
    allow(Pray::Render).to receive(:write_rendered_targets).and_wrap_original do |write, *args|
      write.call(*args)
      expect(File.exist?(File.join(root, "dropped.txt"))).to be(false)
      expect(File.read(File.join(root, "skills/files/a.md"))).to eq("new content")
      File.rename(lock_path, File.join(root, "original.lock"))
      File.symlink("original.lock", lock_path)
    end
    File.write(File.join(root, "local.md"), "new rules\n")
    %w[a.md b.md].each { |name| File.write(File.join(root, "package/files", name), "new content") }
    expect { Pray::CLI.run(["--path", root, "install"]) }.to raise_error(Pray::Error, /symbolic link/)
    original.each { |path, bytes| expect(File.binread(File.join(root, path))).to eq(bytes) }
  end
end
