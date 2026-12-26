# frozen_string_literal: true

# Run after building the release CLI and both npm packages. Only use cached
# dependencies. A missing dependency is a failed check, never a remote lookup.
require "digest"
require "fileutils"
require "json"
require "open3"
require "tmpdir"

def run(*command, env: {}, directory: Dir.pwd)
  out, err, status = Open3.capture3({"PRAY_NO_VERSION_CHECK" => "1"}.merge(env), *command, chdir: directory)
  abort "#{command.first} failed. #{err}" unless status.success?
  out
end

version = File.read("Cargo.toml")[/^version = "([^"]+)"/, 1] or abort "no workspace version"
output = File.expand_path(ARGV.fetch(0))
Dir.mkdir(output)
binary = "#{output}/pray"
FileUtils.cp("target/release/pray", binary)
gem_file = "#{output}/pray-cli-#{version}.gem"
require File.expand_path("rubygems/pray-cli/usr/lib/release_artifacts")
Dir.chdir("rubygems/pray-cli") { ReleaseArtifacts.build(output, version) }
abort "missing gem license" unless Gem::Package.new(gem_file).contents.any? { |file| file.start_with?("LICENSE") }
packages = %w[pray-core pray-cli].map do |name|
  package = JSON.parse(run("npm", "pack", "--offline", "--json", "--ignore-scripts", "--pack-destination", output,
    directory: "npmjs/#{name}")).fetch(0)
  abort "wrong npm version" unless package.fetch("version") == version
  files = package.fetch("files").map { |file| file.fetch("path") }
  abort "missing npm license" unless files.any? { |file| file.start_with?("LICENSE") }
  File.join(output, package.fetch("filename"))
end

Dir.mktmpdir("pray-installed-") do |dir|
  gems = "#{dir}/gems"
  libraries = %w[base64 perfect_toml].map do |name|
    lock = File.read("rubygems/pray-cli/Gemfile.lock")
    pinned = lock[/^    #{name} \(([\d.]+)\)/, 1] or abort "missing gem pin"
    file = Gem::Specification.find_by_name(name, pinned).cache_file
    hash = Digest::SHA256.file(file).hexdigest
    abort "gem checksum mismatch" unless lock.include?("#{name} (#{pinned}) sha256=#{hash}")
    file
  end
  env = {"GEM_HOME" => gems, "GEM_PATH" => gems}
  run("gem", "install", "--no-document", "--local", *libraries, env: env)
  run("gem", "install", "--no-document", "--local", gem_file, env: env)
  dependencies = JSON.parse(File.read("npmjs/pray-core/package.json")).fetch("dependencies")
  locked = JSON.parse(File.read("npmjs/package-lock.json")).fetch("packages")
  project = {name: "consumer", version: "0.0.0", private: true, dependencies: dependencies}
  entries = {"" => project}
  dependencies.each_key do |name|
    path = "node_modules/#{name}"
    entries[path] = locked.fetch(path)
  end
  File.write("#{dir}/package.json", JSON.generate(project))
  File.write("#{dir}/package-lock.json", JSON.generate({lockfileVersion: 3, packages: entries}))
  flags = %w[--offline --ignore-scripts --no-fund --no-audit]
  run("npm", "ci", *flags, directory: dir)
  run("npm", "install", *flags, *packages, directory: dir)
  clients = [[binary], ["#{gems}/bin/pray"], ["node", "#{dir}/node_modules/pray-cli/bin/pray.js"]]
  reports = clients.map do |client|
    label = client.first == "node" ? "pray #{version} (typescript)" : "pray #{version}"
    abort "wrong CLI version" unless run(*client, "version", env: env).strip == label
    JSON.parse(run(*client, "analyze", "--prayspec", "fixtures/render/inputs/packages/base/base.prayspec",
      "--config", "testdata/shared/analysis/cases.json", "--format", "counts", env: env))
  end
  abort "different installed reports" unless reports.uniq.size == 1
  puts "Installed #{version} reports agree"
end

files = [binary, gem_file, *packages]
File.write("#{output}/SHA256SUMS", files.map { |file| "#{Digest::SHA256.file(file)}  #{File.basename(file)}\n" }.join)
