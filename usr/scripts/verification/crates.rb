# frozen_string_literal: true

# Check the actual packaged locks in dependency order, without uploading or patching paths.
require "digest"
require "fileutils"
require "json"
require "open3"
require "tmpdir"

def check_missing(cargo, manifest, dependency)
  _, error, status = Open3.capture3(*cargo, "metadata", "--locked", "--format-version", "1", "--manifest-path", manifest)
  abort "expected a missing #{dependency} for #{manifest}: #{error}" unless !status.success? &&
    error.include?("no matching package named `#{dependency}` found")

  puts "#{manifest} refused without #{dependency}"
end

def capture(*args)
  text, status = Open3.capture2(*args)
  abort "#{args.first} failed" unless status.success?
  text
end

def index_path(name)
  case name.size
  when 1, 2 then "#{name.size}/#{name}"
  when 3 then "3/#{name[0]}/#{name}"
  else "#{name[0, 2]}/#{name[2, 2]}/#{name}"
  end
end

def stage(registry, row, archive)
  file = File.join(registry, "index", index_path(row.fetch("name")))
  abort "checksum mismatch for #{File.basename(archive)}" unless Digest::SHA256.file(archive).hexdigest == row.fetch("cksum")

  FileUtils.mkdir_p(File.dirname(file))
  FileUtils.cp(archive, registry)
  File.open(file, "a") { |f| f.puts(JSON.generate(row)) }
end

def stage_external(registry, package)
  name, version = package.values_at("name", "version")
  # The pinned Cargo's sparse cache stores NUL-delimited version/JSON pairs.
  root = File.expand_path("../..", package.fetch("manifest_path"))
  cache = File.basename(root)
  dir = File.expand_path("../..", root)
  records = File.binread(File.join(dir, "index", cache, ".cache", index_path(name))).split("\0")
  offset = records.index(version) or abort "no sparse index entry for #{name} #{version}"
  row = JSON.parse(records.fetch(offset + 1))
  abort "wrong cached record" unless row.values_at("name", "vers") == [name, version]

  stage(registry, row, File.join(dir, "cache", cache, "#{name}-#{version}.crate"))
end

def check_graph(graph, name, version, expected)
  source = "registry+https://github.com/rust-lang/crates.io-index"
  packages = graph.fetch("packages")
  root = packages.find { |p| p.fetch("id") == graph.fetch("resolve").fetch("root") }
  abort "wrong root for #{name}" unless root&.values_at("name", "version") == [name, version]

  direct = root.fetch("dependencies").select { |dep| dep.fetch("name").start_with?("pray-") }
  abort "wrong direct dependencies for #{name}" unless direct.map { |d| d["name"] }.sort == expected.sort &&
    direct.all? { |d| d.values_at("kind", "source", "req") == [nil, source, "^#{version}"] }

  siblings = packages.select { |p| p["name"].start_with?("pray-") && p != root }
  abort "wrong registry resolution for #{name}" unless siblings.map { |p| p["name"] }.sort == expected.sort &&
    siblings.all? { |p| p.values_at("source", "version") == [source, version] }
end

order = %w[pray-core pray-transport pray-cli]
output = File.expand_path(ARGV.fetch(0)) if ARGV.any?
abort "choose a new output directory" if output && File.exist?(output)
metadata = JSON.parse(capture("cargo", "metadata", "--locked", "--offline", "--format-version", "1"))
version = metadata["packages"].find { |p| p["name"] == "pray-cli" }.fetch("version")
Dir.mktmpdir("pray-crates-") do |dir|
  registry = File.join(dir, "registry")
  deps = metadata.fetch("packages").select { |p| p["source"] }
  deps.each { |p| stage_external(registry, p) }
  puts "Staged #{deps.size} locked dependencies"
  capture("cargo", "package", "--target-dir", dir, "--locked", "--offline", "--no-verify", "--allow-dirty",
    *order.flat_map { |name| ["-p", name] })
  input = File.join(dir, "package", "tmp-registry")
  config = File.join(dir, "source.toml")
  File.write(config, <<~TOML)
    [source.crates-io]
    replace-with = "staged"
    [source.staged]
    local-registry = #{registry.dump}
  TOML
  ENV["CARGO_HOME"] = File.join(dir, "home")
  ENV["CARGO_TARGET_DIR"] = File.join(dir, "build")
  cargo = ["cargo", "--config", config, "--offline"]
  Dir.chdir(dir) do
    archives = order.map do |name|
      row = JSON.parse(File.read(File.join(input, "index", index_path(name))))
      abort "wrong candidate" unless row.values_at("name", "vers") == [name, version] && !row["yanked"]
      archive = File.join(input, "#{name}-#{version}.crate")
      capture("tar", "-xzf", archive)
      [row, archive, "#{name}-#{version}/Cargo.toml"]
    end
    archives.each_with_index do |(row, archive, manifest), index|
      name = row.fetch("name")
      check_missing(cargo, archives.fetch(index + 1).last, name) if index + 1 < archives.size
      args = ["--locked", "--manifest-path", manifest]
      graph = JSON.parse(capture(*cargo, "metadata", "--quiet", "--format-version", "1", *args))
      check_graph(graph, name, version, order.take(index))
      capture(*cargo, "build", *args, "--quiet")
      stage(registry, row, archive)
      puts "#{name} #{version} #{row.fetch("cksum")} verified with #{index} staged siblings"
    end
    capture(*cargo, "install", "--locked", "--debug", "--root", dir, "--version", "=#{version}", "pray-cli", "--quiet")
    abort "wrong installed version" unless capture({"PRAY_NO_VERSION_CHECK" => "1"}, "bin/pray", "version").strip == "pray #{version}"

    puts "Installed pray #{version} from the isolated registry"
    if output
      Dir.mkdir(output)
      archives.each { |_, archive, _| FileUtils.cp(archive, output) }
    end
  end
end
