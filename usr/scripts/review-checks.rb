# frozen_string_literal: true

require "tmpdir"
require "fileutils"
require "open3"
require "json"
require "digest"

def reject_special_file(command)
  child = Process.spawn({"PRAY_NO_VERSION_CHECK" => "1", "PRAY_OFFLINE" => "1"}, *command, out: File::NULL, err: File::NULL)
  waiter = Process.detach(child)
  unless waiter.join(5)
    Process.kill("TERM", child)
    raise "blocked on non-file input"
  end
  raise "accepted non-file input" if waiter.value.success?
end

def report(root, *args, success: true)
  output, error, status = Open3.capture3("ruby", "usr/reports/destination-plan.rb", root, *args)
  raise "unexpected report status #{error}" unless status.success? == success
  raise "private excerpt" if args.empty? && output.include?("Private heading")
  JSON.parse(output)
end

Dir.mktmpdir do |root|
  FileUtils.cp_r("fixtures/render/compose-fragment/.", root)
  manifest = File.join(root, "Prayfile")
  lock = File.join(root, "Prayfile.lock")
  first = File.join(root, "INSTRUCTIONS.md")
  second = File.join(root, "SECOND.md")
  File.write(File.join(root, "local.md"), "Private heading\n")
  File.open(manifest, "a") { |file| file.puts "compose \"SECOND.md\" do\n  pray \"local.md\"\nend" }
  env = {"PRAY_NO_VERSION_CHECK" => "1", "PRAY_OFFLINE" => "1", "PRAY_CACHE" => File.join(root, "cache")}
  cli = [env, "target/debug/pray", "--path", root]
  run = lambda do |*args|
    out, err, status = Open3.capture3(*cli, *args)
    raise err unless status.success?
    out
  end
  preview = -> { JSON.parse(run.call("update", "--dry-run", "--json")).fetch("plan_id") }
  proposed = report(root).fetch("destinations")
  raise "missing changes" unless proposed.size == 2 && proposed.all? { |file| file["action"] == "create" }
  raise "missing diff" unless report(root, "--diff").fetch("destinations").last.fetch("diff").include?("Private heading")
  raise "preview wrote" if [first, second, lock].any? { |path| File.exist?(path) }
  File.write(second, "Private heading\n")
  raise "ownership conflict" unless report(root, success: false).fetch("findings").include?("render")
  raise "partial adoption" if File.exist?(first) || File.exist?(lock)
  File.write(second, "")
  run.call("install")
  proposed.each do |file|
    path = File.join(root, file.fetch("path"))
    raise "wrong destination hash" unless file["after"] == Digest::SHA256.file(path).hexdigest
  end
  id = preview.call
  original = File.binread(lock)
  content = File.read(second)
  File.write(second, "Local notes\n" + content)
  raise "expanded v1 identity" unless id == preview.call
  raise "mutation" unless File.binread(lock) == original
  raise "wrong selection" unless report(root).fetch("destinations").last.fetch("spans").first["package"] == "local"
  File.write(second, content.sub("Private heading", "Private edited"))
  raise "accepted an edit" if system(*cli, "update", "--expect", id, out: File::NULL, err: File::NULL)
  raise "lost local work" unless File.read(second).include?("Private edited") && original == File.binread(lock)
  File.write(second, content)
  FileUtils.mv(File.join(root, "local.md"), File.join(root, "absent"))
  report(root, success: false)
  raise "missing input changed output" unless File.read(second) == content
end
Dir.mktmpdir do |root|
  FileUtils.cp_r("fixtures/lockfile/span-matching/.", root)
  lock = File.join(root, "Prayfile.lock")
  original = File.read(lock)
  command = ["ruby", "usr/reports/locked-span.rb", root, "INSTRUCTIONS.md", "current:2"]
  invalid = %w[open_line source_checksum].map { |field| original.lines.reject { |line| line.start_with?(field) }.join }
  invalid << original.sub("source = []", "source = [false]")
  invalid.each do |text|
    File.write(lock, text)
    output, _, status = Open3.capture3(*command)
    raise "incomplete lock attributed" if status.success? || JSON.parse(output).key?("package")
  end
  File.write(lock, original)
  if File.respond_to?(:mkfifo)
    dest = File.join(root, "INSTRUCTIONS.md")
    File.unlink(dest)
    File.mkfifo(dest)
    reject_special_file(command)
  end
end

if File.respond_to?(:mkfifo)
  Dir.mktmpdir do |root|
    FileUtils.cp_r("fixtures/render/compose-fragment/.", root)
    export = File.join(root, "packages/base/exports/note.md")
    File.unlink(export)
    File.mkfifo(export)
    [["target/debug/pray"], ["ruby", "rubygems/pray-cli/bin/pray"], ["node", "npmjs/pray-cli/bin/pray.js"]].each do |tool|
      reject_special_file([*tool, "--path", root, "plan"])
    end
  end
end
puts "destination review OK"
