# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "fileutils"

RSpec.describe "distribution release preflight" do
  around do |example|
    Dir.mktmpdir do |root|
      @root = root
      FileUtils.mkdir_p("#{root}/scripts/release")
      FileUtils.cp(Dir["#{release_dir}/*.{sh,rb}"], "#{root}/scripts/release")
      File.write("#{root}/Cargo.toml", "[workspace.package]\nversion = \"2.0.0\"\n")
      FileUtils.mkdir_p("#{root}/target/release")
      @env = {"PATH" => "#{root}:#{ENV.fetch("PATH")}", "PRAY" => nil, "PRAY_RELEASE_YES" => "1"}
      executable("cargo", "exit 0")
      executable("pray", "echo stale-path >> steps; echo 'pray 1.27.0'")
      executable("scripts/release/crates.sh", "echo external >> steps")
      executable("target/release/pray", 'echo "$*" >> steps; echo "pray 2.0.0"; exit 1')
      example.run
    end
  end

  def executable(path, commands)
    File.write("#{@root}/#{path}", "#!/bin/sh\n#{commands}\n")
    File.chmod(0o755, "#{@root}/#{path}")
  end

  def preview
    Open3.capture2e(@env, "bash", "scripts/release/distribution.sh", "--dry-run", "--root", "unused", chdir: @root)
  end

  it "fails closed on a stale or absent reviewed binary without using PATH or creating the destination" do
    executable("target/release/pray", "echo 'pray 1.27.0'")
    expect(preview.last).not_to be_success
    File.unlink("#{@root}/target/release/pray")
    expect(preview.last).not_to be_success
    expect(File.exist?("#{@root}/steps")).to be(false)
    expect(File.directory?("#{@root}/unused")).to be(false)
  end

  it "executes strict validation and catches a failed destination before registry scripts" do
    executable("target/release/pray", <<~SH)
      echo "$*" >> steps
      case "$*" in
        --version) echo "pray 2.0.0" ;;
        *publish*) exit 4 ;;
      esac
    SH
    %w[npm jsr rubygems tag github].each { |name| executable("scripts/release/#{name}.sh", "echo external >> steps") }
    _, status = Open3.capture2e(@env, "bash", "scripts/release/all.sh", "--publish",
      "--root", "unused", "--root", "later", chdir: @root)
    expect(status).not_to be_success
    steps = File.read("#{@root}/steps")
    expect(steps).to include("publish --strict --dry-run", "later")
    expect(steps).not_to include("external", "stale-path")
  end
end
