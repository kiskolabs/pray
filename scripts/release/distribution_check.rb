# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "tmpdir"

binary, key, *roots = ARGV
root = Dir.pwd
name = "kiskolabs/prayer-publisher"
sign = key.empty? ? [] : ["--signing-key", File.expand_path(key)]
Dir.mktmpdir("pray-release-") do |stage|
  run = lambda do |path, *args|
    out, err, status = Open3.capture3({"PRAY_NO_VERSION_CHECK" => "1"}, binary, "--path", path, *args, chdir: stage)
    abort "#{args.first} failed. #{err}" unless status.success?
    out
  end
  run.call(root, "package", "--strict")
  catalog = File.join(stage, "catalog")
  run.call(root, "publish", "--strict", "--root", catalog, *sign)
  index = JSON.parse(File.read("#{catalog}/v1/index.json")).fetch("packages")
  abort "unexpected distribution selection" unless index == [name]
  roots.each do |destination|
    file = File.join(destination, "v1/index.json")
    next unless File.exist?(file)

    run.call(root, "search", "prayer-publisher", "--root", File.expand_path(destination))
  end
  consumer = File.join(stage, "consumer")
  Dir.mkdir(consumer)
  File.write("#{consumer}/Prayfile", <<~MANIFEST)
    prayfile "1"
    source "dist", #{catalog.dump}
    tree ".agents/skills" do
      pray #{name.dump}, source: "dist"
    end
  MANIFEST
  abort "missing search result" unless run.call(consumer, "search", "prayer-publisher", "--root", catalog).include?(name)
  run.call(consumer, "plan")
  run.call(consumer, "install", "--strict")
  abort "missing package license" unless run.call(consumer, "license").include?("MIT")
  run.call(consumer, "verify", "--strict")
  skill = "skills/prayer-publisher/SKILL.md"
  abort "different installed skill" unless FileUtils.compare_file("#{root}/prayers/prayer-publisher/#{skill}", "#{consumer}/.agents/#{skill}")
  puts "Disposable distribution verified for #{name}"
end
