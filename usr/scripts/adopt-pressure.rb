# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "tmpdir"
require_relative "update-scope"

# One CLI process per cold, local import. The source and project setup are outside the timer.
def sample_adoption(count, tool)
  Dir.mktmpdir("pray-adopt-") do |root|
    fixture = "fixtures/resolver/git-path-fork"
    FileUtils.cp_r("#{fixture}/.", root)
    origin = "#{root}/origin"
    upstream = "#{origin}/skills/review"
    local = "#{root}/fork/vendor/review"
    FileUtils.mkdir_p([upstream, local])
    fixture_git(origin, "init", "-q", "-b", "main")
    paths = Array.new(count) { |i| i.zero? ? "SKILL.md" : "file-#{i}.txt" }
    paths.each_with_index do |path, i|
      File.write("#{upstream}/#{path}", "Original #{i}\n")
      File.write("#{local}/#{path}", "Edit #{i}\n") if i.even?
    end
    commit = commit_catalog(origin, "Pinned source")
    spec = "#{root}/fork/fork.prayspec"
    url = "https://pray-git.f1a7c92e/skills.git"
    text = File.read(spec).sub('branch: "main"', %(commit: "#{commit}"))
    text = text.sub(url, "file://#{origin}") unless tool.first == "target/release/pray"
    File.write(spec, text)
    env = {
      "PRAY_NO_VERSION_CHECK" => "1", "PRAY_CACHE" => "#{root}/cache", "PRAY_HOME" => "#{root}/home",
      "GIT_ALLOW_PROTOCOL" => "file", "GIT_CONFIG_COUNT" => "1",
      "GIT_CONFIG_KEY_0" => "url.file://#{origin}.insteadOf", "GIT_CONFIG_VALUE_0" => url
    }
    clock = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
    started = clock.call
    _, err, status = Open3.capture3(env, "/usr/bin/time", "-l", *tool, "--path", root, "install", "--adopt")
    wall = (clock.call - started) * 1000
    raise err unless status.success?

    times = err.match(/([\d.]+) user\s+([\d.]+) sys/)
    rss = err[/([0-9]+)\s+maximum resident set size/, 1]
    raise "requires macOS time -l" unless times && rss

    locked = File.read("#{root}/Prayfile.lock")
    raise "lost base" unless locked.include?(commit) && File.read("#{root}/AGENTS.md").include?("Edit 0")
    list = File.readlines(spec).find { |line| line.include?("spec.files =") }
    listed = list.scan(%r{"vendor/review/([^"]+)"}).flatten.sort
    raise "wrong files" unless listed == paths.each_slice(2).map(&:first).sort

    paths.each_with_index do |path, i|
      file = "#{local}/#{path}"
      raise "wrong bytes at #{path}" unless i.even? ? File.read(file) == "Edit #{i}\n" : !File.exist?(file)
    end
    cache = Dir.glob("#{root}/cache/**/*").sum { |file| File.file?(file) ? File.size(file) : 0 }
    {files: count, wall_ms: wall.round(2), cpu_ms: ((times[1].to_f + times[2].to_f) * 1000).round,
     peak_rss_bytes: rss.to_i, cache_bytes: cache}
  end
end

tools = {"ruby" => %w[ruby rubygems/pray-cli/bin/pray], "rust" => %w[target/release/pray],
         "npm" => %w[node npmjs/pray-cli/bin/pray.js]}
tool = tools.fetch(ARGV.shift || "ruby")
(ARGV.empty? ? [1, 10, 100] : ARGV.map { |arg| Integer(arg) }).each do |count|
  3.times { puts JSON.generate(sample_adoption(count, tool)) }
end
