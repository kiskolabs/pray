# frozen_string_literal: true

require "tmpdir"
require "fileutils"
require "open3"
require "digest"
require "json"
require "./usr/scripts/selection-model"
require_relative "release-fixture"

def project(name = nil)
  Dir.mktmpdir do |root|
    FileUtils.cp_r("fixtures/resolver/#{name}/.", root) if name
    yield root
  end
end

def invoke(tool, root, *args)
  env = {"PRAY_NO_VERSION_CHECK" => "1", "PRAY_CACHE" => File.join(root, "cache")}
  out, _, status = Open3.capture3(env, *tool, "--path", root, *args)
  raise "terminated" unless status.exited?
  [status.exitstatus, out]
end

def success(*args)
  code, out = invoke(*args)
  raise "#{args.first.first} #{args[2]} failed with #{code}" unless code.zero?
  out
end

def version(root, number, constraint, prerelease: false)
  spec = "#{root}/packages/base/base.prayspec"
  manifest = "#{root}/Prayfile"
  File.write(spec, File.read(spec).sub(/spec.version = .+/, "spec.version = #{number.dump}"))
  flag = prerelease ? "prerelease: true, " : ""
  File.write(manifest, File.read(manifest).sub("~> 1.0", constraint).sub("path:", flag + "path:"))
end

failures = []
check = ->(key, pass) { failures << key unless pass }
tools = [%w[target/debug/pray], %w[ruby rubygems/pray-cli/bin/pray], %w[node npmjs/pray-cli/bin/pray.js]]
project("path-package") do |publisher|
  ReleaseFixture.add_terms("#{publisher}/packages/base/base.prayspec")
  %w[1.0.0 2.0.0-beta.1].each do |v|
    FileUtils.cp("fixtures/resolver/path-package/Prayfile", publisher)
    version(publisher, v, v)
    success(tools.first, publisher, "publish", "--root", "#{publisher}/distribution")
  end
  tools.each do |tool|
    label = tool.first
    project do |d|
      FileUtils.cp_r("#{publisher}/distribution", d)
      FileUtils.cp("fixtures/resolver/registry-distribution/Prayfile", d)
      success(tool, d, "install")
      check.call("#{label} stable default", File.read("#{d}/Prayfile.lock").include?('version = "1.0.0"'))
    end
    project("registry-distribution") do |d|
      v = JSON.parse(File.read("#{d}/distribution/v1/packages/sample/base.json"))["versions"].first
      archive = "sha256:" + Digest::SHA256.file("#{d}/distribution/" + v["artifact"]).hexdigest
      raise unless archive == v["artifact_hash"] && archive != v["tree_hash"]
      success(tool, d, "install")
      lock = File.read("#{d}/Prayfile.lock")
      plan = JSON.parse(success(tool, d, "update", "--dry-run", "--json")).fetch("plan")
      entry = plan.fetch("packages").first
      check.call("#{label} archive", lock.include?(%(artifact_hash = "#{archive}")))
      check.call("#{label} preview", %w[from to].all? { |k| entry[k]["artifact"] == archive.delete_prefix("sha256:") })
      success(tool, d, "install", "--frozen", "--offline")
      path = "#{d}/Prayfile.lock"
      legacy_lock = lock.sub(archive, v.fetch("tree_hash"))
      raise if legacy_lock == lock
      File.write(path, legacy_lock)
      check.call("#{label} frozen legacy lock", !invoke(tool, d, "install", "--frozen").first.zero?)
      check.call("#{label} legacy lock unchanged", File.read(path) == legacy_lock)
      success(tool, d, "install")
      check.call("#{label} repair lock", File.read(path) == lock)
      metadata = "#{d}/distribution/v1/packages/sample/base.json"
      original = File.read(metadata)
      File.write(metadata, original.sub(archive, "sha256:#{"0" * 64}"))
      check.call("#{label} changed metadata", !invoke(tool, d, "install").first.zero? && File.read(path) == lock)
      File.write(metadata, original)
      success(tool, d, "install", "--offline", "--frozen")
      File.write("#{d}/Prayfile.lock", lock.sub(/^artifact_hash = ".+"$/, 'artifact_hash = "sha256:' + "0" * 64 + '"'))
      check.call("#{label} changed archive", invoke(tool, d, "verify", "--strict").first != 0)
    end
    project("tarball-package") do |d|
      archive = Digest::SHA256.file(Dir["#{d}/packages/*.praypkg"].fetch(0)).hexdigest
      success(tool, d, "install")
      check.call("#{label} tarball", File.read("#{d}/Prayfile.lock").include?(%(artifact_hash = "sha256:#{archive}")))
      success(tool, d, "install", "--frozen")
      locked = File.read("#{d}/Prayfile.lock")
      cached = Dir["#{d}/.pray/cache/tarball/*/exports/note.md"].fetch(0)
      expected = File.read(cached)
      File.write(cached, "stale cached data")
      code, = invoke(tool, d, "install", "--frozen")
      check.call("#{label} tarball repair", code.zero? && File.read(cached) == expected && File.read("#{d}/Prayfile.lock") == locked)
    end
    [false, true].each do |legacy|
      project do |d|
        SelectionModel.new("name" => "order", "roots" => %w[a b], "legacy" => legacy).write(d)
        success(tool, d, "install")
        state = -> { [File.read("#{d}/Prayfile.lock")[/^manifest_hash = .+$/], File.read("#{d}/A.md").scan(/Text [ab]/)] }
        old = state.call
        lines = File.readlines("#{d}/Prayfile")
        entries = lines.grep(/sample\//)
        File.write("#{d}/Prayfile", lines.map { |l| l.include?("sample/") ? entries.pop : l }.join)
        codes = [%w[verify --strict], %w[drift], %w[install --frozen]].map { |a| invoke(tool, d, *a).first }
        success(tool, d, "install")
        check.call("#{label} order #{legacy}", codes.none?(&:zero?) && old.first != state.call.first && old.last.reverse == state.call.last)
      end
    end
    [
      ["1.2.1", "> 1.2", false],
      ["1.2.1", "<= 1.2", true],
      ["2.0.0-beta.1", "*", false],
      ["2.0.0-beta.1", "2.0.0-beta.1", true],
      ["2.0.0-beta.1", "~> 2.0.beta", false],
      ["2.0.0-beta.1", "~> 2.0.beta", true, true],
      ["2.0.0-alpha", "~> 2.0.beta", false, true],
      ["3.0.0-beta", "~> 2.0.beta", false, true],
      ["9007199254740991.2.0", "~> 9007199254740991.1", true]
    ].each do |v, c, expected, prerelease|
      project("path-package") do |d|
        version(d, v, c, prerelease: prerelease)
        accepted = invoke(tool, d, "install").first.zero?
        check.call("#{label} #{v} #{c} opt-in #{!!prerelease}", accepted == expected && File.exist?("#{d}/Prayfile.lock") == expected)
      end
    end
    %w[0 253402300799 253402300800 1.5 1.00000000000000001 "2000-02-29T00:00:00Z" "2100-02-29T00:00:00Z" "2020-02-30T00:00:00Z"].each do |raw|
      project("registry-distribution") do |d|
        path = "#{d}/distribution/v1/packages/sample/base.json"
        data = JSON.parse(File.read(path))
        data["versions"].first["published_at"] = "VALUE"
        File.write(path, JSON.generate(data).sub('"VALUE"', raw))
        expected = %w[0 253402300799 "2000-02-29T00:00:00Z"].include?(raw)
        check.call("#{label} time #{raw}", invoke(tool, d, "install").first.zero? == expected)
      end
    end
    project("path-package") do |d|
      success(tool, d, "install")
      path = "#{d}/Prayfile.lock"
      dest = "#{d}/INSTRUCTIONS.md"
      lock, text = File.read(path), File.read(dest)
      id = lock[/^id = "(\w+)"/, 1]
      ["x", "a" * 17, "P7f3k9m2", "p7f3k9m2", "a" * 16].each do |name|
        File.write(path, lock.gsub(id, name))
        File.write(dest, text.gsub(id, name))
        check.call("#{label} marker #{name}", invoke(tool, d, "verify", "--strict").first.zero? == ["p7f3k9m2", "a" * 16].include?(name))
      end
      File.write(dest, text)
      span = lock.split("[[managed_span]]").last.sub('package = "sample/base"', 'package = "sample/other"')
      raise unless span.include?("sample/other")
      invalid = {
        owner: lock + "\n[[managed_span]]" + span,
        hash: lock.sub(/^artifact_hash = ".+"$/, %(artifact_hash = "sha256:#{"0" * 64}"))
      }
      invalid.each do |reason, changed|
        raise if changed == lock
        File.write(path, changed)
        check.call("#{label} lock #{reason}", !invoke(tool, d, "verify", "--strict").first.zero?)
      end
    end
  end
end

tools.each do |tool|
  project("path-package") do |d|
    args = [tool, d, "analyze", "--prayspec", "packages/base/base.prayspec", "--config", "config.json"]
    tokens = %w[a b a b a b a] + ["b"] * 123
    [[3, tokens], [3, tokens.reverse], [2, %w[a b a] + ["b"] * 318]].each do |width, words|
      File.write("#{d}/config.json", JSON.generate(window: width))
      exact = Rational(words.each_cons(width).sum { |w| w.uniq.length }, width * (words.size - width + 1))
      File.write("#{d}/packages/base/exports/note.md", words.join(" "))
      actual = JSON.parse(success(*args)).dig("reports", 0, "total", "diversity", "mattr")
      check.call("#{tool.first} MATTR #{width}", Rational(actual.to_s) == exact.round(6))
    end
    spec = "#{d}/packages/base/base.prayspec"
    File.write(spec, File.read(spec).sub('"exports/note.md"]', '"exports/note.md", "exports/second.md"]')
      .sub("spec.exports = {", 'spec.exports = { "other" => { path: "exports/second.md" },'))
    File.write("#{d}/packages/base/exports/note.md", "a a")
    File.write("#{d}/packages/base/exports/second.md", "b b b")
    File.write("#{d}/config.json", JSON.generate(window: 4))
    total = JSON.parse(success(*args)).dig("reports", 0, "total", "diversity", "mattr")
    check.call("#{tool.first} mixed widths", Rational(total.to_s) == Rational(5, 12).round(6))
    [32, 33].each do |n|
      File.write("#{d}/config.json", JSON.generate(cases: Array.new(n) { |i| {name: "t#{i}"} }))
      code, output = invoke(*args, "--format", "counts")
      check.call("#{tool.first} cases #{n}", (n == 32) ? code.zero? : code == 5 && output.empty?)
    end
  end
end

tools.each do |tool|
  project("path-package") do |d|
    dist = "#{d}/distribution"
    ReleaseFixture.add_terms("#{d}/packages/base/base.prayspec")
    success(tool, d, "publish", "--root", dist)
    path = "#{dist}/v1/packages/sample/base.json"
    data = JSON.parse(File.read(path))
    old = data["versions"].first
    artifact = "#{dist}/#{old.fetch("artifact")}"
    raise unless "sha256:" + Digest::SHA256.file(artifact).hexdigest == old["artifact_hash"]
    raise if File.exist?("#{artifact}.praytorrent.json")
    old["published_at"] = 123
    File.write(path, JSON.generate(data))
    success(tool, d, "publish", "--root", dist)
    raise unless JSON.parse(File.read(path))["versions"].first["published_at"] == 123
    File.write("#{dist}/v1/distribution.json", '{"spec":"pray-distribution-config-1","protocols":["torrent"]}')
    code, = invoke(tool, d, "publish", "--root", dist)
    fresh = JSON.parse(File.read(path))["versions"].first
    raise unless File.file?("#{artifact}.praytorrent.json")
    check.call("#{tool.first} timestamp", code.zero? && fresh["published_at"] == 123 && fresh["tree_hash"] == old["tree_hash"])
  end
end

abort failures.join("\n") unless failures.empty?
puts "resolution contracts OK"
