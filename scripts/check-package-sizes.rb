#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "open3"
require "tmpdir"

ROOT = File.expand_path("..", __dir__)
BUDGETS = {
  rust_binary: 9_400_000,
  ruby_gem: 147_456,
  npm_packed: 163_840,
  npm_unpacked: 512_000,
  npm_entries: 400,
  npm_cli_packed: 35_840,
  npm_cli_unpacked: 106_496,
  npm_cli_entries: 12
}.freeze

def run!(*command, chdir:, env: {})
  output, error, status = Open3.capture3(env, *command, chdir: chdir)
  return output if status.success?

  warn(error)
  abort("package-size command failed: #{command.join(" ")}")
end

def check!(name, value)
  budget = BUDGETS.fetch(name)
  status = value <= budget ? "ok" : "over"
  unit = name.end_with?("_entries") ? "count" : "bytes"
  puts "#{name} #{unit}=#{value} budget=#{budget} status=#{status}"
  abort("package-size budget exceeded: #{name}") unless status == "ok"
end

run!("cargo", "build", "--release", "--locked", "-p", "pray-cli", chdir: ROOT)
check!(:rust_binary, File.size(File.join(ROOT, "target/release/pray")))

Dir.mktmpdir("pray-package-sizes-") do |temporary|
  Dir.chdir(File.join(ROOT, "rubygems/pray-cli")) do
    require_relative "../rubygems/pray-cli/usr/lib/release_artifacts"
    version = ReleaseArtifacts.specification.version.to_s
    gem = ReleaseArtifacts.build(temporary, version).first
    check!(:ruby_gem, File.size(gem.fetch(:path)))
  end

  # The CLI build also builds core. Measure both publish lists from that build.
  run!("npm", "run", "--silent", "build", chdir: File.join(ROOT, "npmjs/pray-cli"))
  {"pray-core" => "npm", "pray-cli" => "npm_cli"}.each do |package, prefix|
    packed = JSON.parse(
      run!(
        "npm", "pack", "--dry-run", "--json", "--ignore-scripts",
        chdir: File.join(ROOT, "npmjs", package),
        env: {"NPM_CONFIG_CACHE" => File.join(temporary, "npm-cache")}
      )
    ).fetch(0)
    check!(:"#{prefix}_packed", packed.fetch("size"))
    check!(:"#{prefix}_unpacked", packed.fetch("unpackedSize"))
    check!(:"#{prefix}_entries", packed.fetch("entryCount"))
  end
end
