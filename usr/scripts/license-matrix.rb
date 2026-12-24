# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "tmpdir"

TOOLS = {
  "rust" => [File.absolute_path(ENV.fetch("PRAY_RUST_BIN", "target/debug/pray"))],
  "ruby" => ["ruby", File.absolute_path(ENV.fetch("PRAY_RUBY_BIN", "rubygems/pray-cli/bin/pray"))],
  "npm" => ["node", File.absolute_path(ENV.fetch("PRAY_NODE_BIN", "npmjs/pray-cli/bin/pray.js"))]
}.freeze

def check(tool, root, *args, success: true, includes: [], excludes: [])
  out, err, status = Open3.capture3({"PRAY_NO_VERSION_CHECK" => "1"}, *tool, *args, chdir: root)
  return if status.success? == success && includes.all? { |s| out.include?(s) } && excludes.none? { |s| out.include?(s) }

  raise "#{args.inspect} exited #{status.exitstatus}\n#{out}#{err}"
end

def offline_check(tool, dir, catalog)
  consumer = "#{dir}/consumer"
  Dir.mkdir(consumer)
  File.write("#{consumer}/Prayfile", <<~PRAY)
    prayfile "1"
    source "dist", "git+file://#{catalog}"
    compose "GUIDE.md" do
      pray "sample/base", source: "dist"
    end
  PRAY
  check(tool, consumer, "install", includes: ["license: MIT"])
  check(tool, consumer, "verify")
  receipt = Dir["#{consumer}/.pray/cache/registry/**/.pray-artifact-hash"].fetch(0)
  terms = File.join(File.dirname(receipt), "LICENSE-MIT")
  raise "wrong license bytes" unless File.binread(terms) == "Terms\n"

  raise "rendered notice" if File.read("#{consumer}/GUIDE.md").include?("Credit")
  raise "embedded terms" if File.read("#{consumer}/Prayfile.lock").include?("Terms")

  File.unlink(terms)
  check(tool, consumer, "verify", success: false)
  check(tool, consumer, "license", success: false)
  File.write(terms, "Terms\n")
  File.rename(catalog, "#{dir}/offline")
  check(tool, consumer, "license", includes: %w[LICENSE-MIT NOTICE Apache-2.0])
  File.write(receipt, "changed")
  check(tool, consumer, "license", success: false)
  raise "report repaired cache" unless File.read(receipt) == "changed"
end

def selection_check(tool, root, bare)
  FileUtils.cp_r("#{root}/packages/base", "#{root}/other")
  File.write("#{root}/other/base.prayspec", bare.sub("sample/base", "sample/other"))
  File.open("#{root}/Prayfile", "a") do |file|
    file.puts <<~PRAY
      pray "sample/other", path: "other"
      publish "first", path: "first" do
        pray "sample/base"
      end
      publish "last", path: "last" do
        pray "sample/other"
      end
    PRAY
  end
  check(tool, root, "package", success: false)
  check(tool, root, "publish", success: false)
  check(tool, root, "publish", "--dry-run", success: false)
  raise "partial release" if File.exist?("#{root}/first") || Dir["#{root}/{,.pray/packages/}*.praypkg"].any?

  check(tool, File.dirname(root), "--path", root, "publish", "--to", "first")
  raise "wrong remote root" unless File.exist?("#{root}/first/v1/index.json")

  check(tool, File.dirname(root), "--path", root, "yank", "sample/base", "1.0.0", "--to", "first")
end

def export_check(tool, root, spec, listed)
  File.write(spec, listed.sub("spec.exports = {", 'spec.exports = { "terms" => { type: "file", path: "LICENSE-MIT" },'))
  File.write("#{root}/Prayfile", <<~PRAY)
    prayfile "1"
    pray "sample/base", path: "packages/base", export: "terms", file: ".pray/licenses/base/LICENSE"
  PRAY
  check(tool, root, "install")
  raise "wrong export bytes" unless File.binread("#{root}/.pray/licenses/base/LICENSE") == "Terms\n"

  check(tool, root, "verify")
end

def exercise(tool, dir)
  FileUtils.cp_r("fixtures/resolver/path-package", dir)
  root = "#{dir}/path-package"
  pkg = "#{root}/packages/base"
  spec = "#{pkg}/base.prayspec"
  catalog = "#{dir}/catalog"
  publish = ["publish", "--root", catalog]
  run = ->(*args, **opts) { check(tool, root, *args, **opts) }
  run.call("package", "--strict", success: false)
  run.call(*publish, "--dry-run", success: false)
  bare = File.read(spec).sub("  spec.files", <<~SPEC.strip)
    spec.license = "MIT"
    spec.copyright = "Sample team"
    spec.modified = "Reformatted"
    spec.upstream_uri = "https://upstream.5ce91e"
    spec.upstream_license = "Apache-2.0"
    spec.source_code_uri = "https://src.5ce91e"
    spec.files
  SPEC
  File.write(spec, bare)
  run.call("package", success: false)
  run.call(*publish, success: false)
  run.call(*publish, "--metadata-only", "--dry-run")
  run.call(*publish, "--metadata-only", "--strict", success: false)
  run.call("package", "--metadata-only")
  Dir["#{root}/{,.pray/packages/}*.praypkg"].each { |path| File.unlink(path) }
  run.call("package", "--metadata-only", "--strict", success: false)
  raise "preflight wrote catalog" if File.exist?(catalog)

  run.call("publish", "--metadata-only", "--root", "#{dir}/labels")
  run.call("search", "base", "--root", "#{dir}/labels", includes: ["sample/base [MIT]"])

  File.write("#{pkg}/NOTICE", "Credit\n")
  terms = "#{pkg}/LICENSE-MIT"
  File.write(terms, "Terms\n")
  listed = bare.sub('["exports', '["LICENSE-MIT", "exports')
  File.write(spec, listed)
  run.call("package", "--strict", success: false)
  listed = listed.sub('["LICENSE', '["NOTICE", "LICENSE')
  [
    listed.sub("https://src", "https://user@src"),
    listed.sub("Sample team", " "),
    listed.sub(/spec\.source_code_uri = .+/, ""),
    listed.sub('license = "MIT"', 'license = " "'),
    listed.sub("spec.files", "spec.notice = \"other\"\n  spec.files")
  ].each do |invalid|
    File.write(spec, invalid)
    run.call(*publish, "--dry-run", success: false)
  end
  File.write(spec, listed)
  ["\x00", "\xff", " \t\n"].each do |bad|
    File.binwrite(terms, bad)
    run.call("package", "--metadata-only", success: false)
  end
  File.write(terms, "Terms\n")
  run.call("package", "--strict")
  run.call(*publish, "--strict")
  run.call("plan", includes: ["sample/base license: MIT"])
  run.call("install", includes: ["sample/base license: MIT"])
  run.call("install", "--quiet", excludes: ["license: MIT"])
  run.call("license", includes: %w[MIT NOTICE LICENSE-MIT Reformatted Apache-2.0 https://src.5ce91e])
  File.write(terms, "Changed\n")
  run.call("license", success: false)
  File.write(terms, "Terms\n")
  search = ["search", "base", "--root", catalog]
  yank = ["yank", "sample/base", "1.0.0", "--root", catalog]
  run.call(*search, includes: ["sample/base [MIT]"])
  run.call(*yank)
  run.call(*publish, "--strict")
  run.call(*search, excludes: ["[MIT]"])
  run.call(*yank, "extra", success: false)
  run.call(*yank, "--undo")
  run.call(*search, includes: ["sample/base [MIT]"])
  lock = "#{root}/Prayfile.lock"
  original = File.read(lock)
  FileUtils.cp_r(pkg, "#{dir}/outside")
  File.write(lock, original.sub(%r{(?:\./)?packages/base"}, '../outside"'))
  run.call("license", success: false)
  File.write(lock, original)
  File.rename(pkg, "#{root}/real")
  File.symlink("#{root}/real", pkg)
  run.call("license", success: false)
  File.unlink(pkg)
  File.rename("#{root}/real", pkg)
  archives = Dir["#{root}/{,.pray/packages/}*.praypkg"]
  raise "missing package" unless archives.size == 1

  File.unlink(archives.first)
  selection_check(tool, root, bare)
  offline_check(tool, dir, catalog)
  export_check(tool, root, spec, listed)
end

(ARGV.empty? ? TOOLS.keys : ARGV).each do |name|
  Dir.mktmpdir { |dir| exercise(TOOLS.fetch(name), dir) }
  puts "#{name} license matrix passed"
end
