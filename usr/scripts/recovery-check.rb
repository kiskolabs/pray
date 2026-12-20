# frozen_string_literal: true

require "base64"

# Materialize each prefix of a two-file transaction, then let the actual CLI recover it.
def recovery_prefixes(tool)
  writes = [["first.md", "old", "new"], ["second.md", nil, "created"]]
  before = writes.map { |_, old, _| old }
  after = writes.map(&:last)
  start = {"type" => "start", "version" => 1}
  commit = {"type" => "commit"}
  records = writes.map do |path, old, fresh|
    entry = {"path" => path, "before" => old && Base64.strict_encode64(old),
             "after_hash" => "sha256:#{Digest::SHA256.hexdigest(fresh)}", "mode" => 0o644}
    {"type" => "write", "entry" => entry}
  end
  undo = writes.each_index.map { |index| {"type" => "undone", "index" => index} }
  check_displaced(tool, [start, records.first])
  check_pending_reads(tool, [start, records.first])
  journal = [start]
  disk = before.dup
  replay_prefix(tool, writes, journal, disk, before)
  writes.each_index do |index|
    journal << records[index]
    replay_prefix(tool, writes, journal, disk, before)
    disk[index] = after[index]
    replay_prefix(tool, writes, journal, disk, before)
  end
  replay_prefix(tool, writes, journal + [commit], disk, after)
  replay_prefix(tool, writes, journal, disk, before, partial: true)
  replay_prefix(tool, writes, journal, ["human edit", "created"], :refuse)
  # A second write to one path must continue from its predecessor, even across a restart.
  replacement = lambda do |prior|
    {"type" => "write", "entry" => {"path" => "first.md", "mode" => 0o644,
      "before" => prior && Base64.strict_encode64(prior), "after_hash" => "sha256:#{Digest::SHA256.hexdigest("final")}"}}
  end
  twice = journal + [replacement.call("new")]
  replay_prefix(tool, writes, twice, ["final", "created"], before)
  replay_prefix(tool, writes, twice + [{"type" => "undone", "index" => 2}], after, before)
  removed = records.first.merge("entry" => records.first.fetch("entry").merge("after_hash" => nil))
  replay_prefix(tool, writes, [start, removed, replacement.call(nil)], ["final", nil], before)
  replay_prefix(tool, writes, journal + [replacement.call("intervening edit")], ["final", "created"], :refuse)
  replay_prefix(tool, writes, journal + [replacement.call(nil)], ["final", "created"], :refuse)
  # Absence is an explicit null. A truncated entry must never authorize removal.
  %w[before after_hash].each do |missing|
    invalid = records.first.merge("entry" => records.first.fetch("entry").except(missing))
    replay_prefix(tool, writes, [start, invalid], ["new", nil], :refuse)
  end
  replay_prefix(tool, writes, [start, nil], before, :refuse)
  complete = journal.dup
  writes.each_index.reverse_each do |index|
    disk[index] = before[index]
    replay_prefix(tool, writes, journal, disk, before)
    journal << undo[index]
    replay_prefix(tool, writes, journal, disk, before)
  end
  replay_prefix(tool, writes, journal + [undo.first], before, :refuse)
  replay_prefix(tool, writes, complete + [undo.first], after, :refuse)
  replay_prefix(tool, writes, complete + [undo.last, undo.last], ["new", nil], :refuse)
end

def check_displaced(tool, records)
  %w[old new operator competing].each do |state|
    fixture("compose-fragment") do |root, _, _|
      directory = File.join(root, ".pray/write-state")
      FileUtils.mkdir_p(directory, mode: 0o700)
      journal = File.join(directory, "journal")
      log = records.map { |record| JSON.generate(record) + "\n" }.join
      File.binwrite(journal, log)
      leaf = File.join(root, "first.md")
      held = File.join(directory, "#{Digest::SHA256.hexdigest("first.md")}.held")
      File.write(held, state == "competing" ? "operator" : state)
      File.write(leaf, "second edit") if state == "competing"
      conflict = %w[operator competing].include?(state)
      run(tool, root, "plan", success: !conflict, exit_code: conflict ? 5 : 0)
      if state == "competing"
        raise "lost one of two edits" unless File.read(held) == "operator" && File.read(leaf) == "second edit"
        File.rename(leaf, File.join(root, "second.saved"))
        run(tool, root, "plan", success: false, exit_code: 5)
      end
      if conflict
        raise "lost interrupted edit" unless File.read(leaf) == "operator" && File.binread(journal) == log
        File.rename(leaf, File.join(root, "operator.saved"))
        run(tool, root, "plan")
      end
      raise "incomplete recovery" unless File.read(leaf) == "old" && !File.exist?(held) && !File.exist?(journal)
    end
  end
end

def check_pending_reads(tool, records)
  failures = []
  [%w[render --check], %w[update --dry-run], %w[verify], %w[drift], %w[install --frozen]].each do |command|
    fixture("compose-fragment") do |root, lock, dest|
      run(tool, root, "install", "--offline")
      path = File.join(root, "first.md")
      directory = File.join(root, ".pray/write-state")
      Dir.rmdir(directory)
      run(tool, root, *command)
      raise "check created write-state" if File.exist?(directory)

      Dir.mkdir(directory, 0o700)
      journal = File.join(directory, "journal")
      File.binwrite(path, "new")
      File.binwrite(journal, records.map { |entry| JSON.generate(entry) + "\n" }.join)
      snapshot = -> { [path, journal, lock, dest].map { |file| File.binread(file) if File.file?(file) } }
      before = snapshot.call
      begin
        run(tool, root, *command, success: false, exit_code: 5)
        if command.first == "update"
          output = run(tool, root, *command, "--json", success: false, exit_code: 5)
          expected = {"version" => 1, "plan" => nil, "plan_id" => nil, "error" => 5, "conflicts" => false}
          raise "missing or unsafe preview failure" if output.empty? || JSON.parse(output) != expected
        end
      ensure
        raise "changed project during #{command.join(" ")}" unless snapshot.call == before
      end
      run(tool, root, "plan")
      raise "plan did not restore the pending write" unless File.read(path) == "old" && !File.exist?(journal)
      run(tool, root, *command)
    end
  rescue RuntimeError => error
    failures << error.message.lines.first
  end
  raise failures.join("\n") unless failures.empty?
end

def replay_prefix(tool, writes, records, disk, expected, partial: false)
  fixture("compose-fragment") do |root, _, _|
    paths = writes.map { |path, _, _| File.join(root, path) }
    paths.zip(disk).each { |path, bytes| File.binwrite(path, bytes) if bytes }
    directory = File.join(root, ".pray/write-state")
    FileUtils.mkdir_p(directory)
    journal = File.join(directory, "journal")
    bytes = records.map { |record| JSON.generate(record) + "\n" }.join
    bytes << '{"type":"com' if partial
    File.binwrite(journal, bytes)
    refused = expected == :refuse
    run(tool, root, "install", "--offline", success: !refused, exit_code: refused ? 5 : 0)
    actual = paths.map { |path| File.binread(path) if File.exist?(path) }
    raise "unexpected recovery #{actual.inspect}" unless actual == (refused ? disk : expected)
    raise "refusal advanced journal" if refused && File.binread(journal) != bytes
    raise "wrong journal lifetime" unless File.exist?(journal) == refused
  rescue RuntimeError => error
    trace = records.map { |record| record && (record["index"] || record["type"]) }
    raise "trace #{trace.inspect} disk #{disk.inspect} #{error.message}"
  end
end
