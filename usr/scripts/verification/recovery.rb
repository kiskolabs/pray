# frozen_string_literal: true

require "base64"
require "digest"
require_relative "transitions"

WRITES = [
  ["Prayfile", "original", "intermediate"],
  ["Prayfile", "intermediate", "candidate"],
  ["output", nil, "created"]
].freeze

def disk(root)
  %w[Prayfile output].to_h do |name|
    path = File.join(root, name)
    [name, File.exist?(path) ? File.binread(path) : nil]
  end
end

def read_prefix(journal, writes)
  records = File.readlines(journal).map { |line| JSON.parse(line) }
  raise "journal start" unless records.shift == {"type" => "start", "version" => 1}
  raise "journal length" unless records.size == writes.size
  records.zip(writes).map do |record, (name, before, after)|
    row = record.fetch("entry")
    bytes = row.fetch("before") && Base64.strict_decode64(row["before"])
    raise "journal preimage" unless record["type"] == "write" && row.fetch("path") == name && bytes == before
    raise "journal postimage" unless row.fetch("after_hash") == "sha256:#{Digest::SHA256.hexdigest(after)}"
    raise "journal permissions" if name == "Prayfile" && row.fetch("mode") != 0o640
    [name, bytes, after]
  end
end

# The process exits at a real write boundary. Model the additional cut
# between restoring a file and appending its undo record independently.
def cut(root, journal, rows, phase)
  name, before, = rows.last
  path = File.join(root, name)
  case phase
  when :restored, :undone
    before ? File.binwrite(path, before) : File.unlink(path)
    if phase == :undone
      File.open(journal, "a") { |f| f.puts JSON.generate(type: "undone", index: rows.size - 1) }
      rows.pop
    end
  when :commit
    File.open(journal, "a") { |f| f.puts JSON.generate(type: "commit") }
    rows.clear
  when :torn
    File.open(journal, "a") { |f| f.write('{"type":"commit"') }
  when :edit
    File.binwrite(path, "manual edit")
  end
end

def check_recovery(tools, invoke)
  trace = TraceCheck.new
  phases = %i[written restored undone commit torn edit]
  tools.product(tools, %w[first second crash], phases).each do |writer, reader, action, phase|
    Dir.mktmpdir do |root|
      tag = [writer, reader, action, phase].join("/")
      path = File.join(root, "Prayfile")
      File.binwrite(path, "original")
      File.chmod(0o640, path)
      initial = disk(root)
      code, output = invoke.call(writer, root, action)
      raise "#{tag} writer #{code}: #{output}" unless code == 91
      writes = WRITES.take({"first" => 1, "second" => 2, "crash" => 3}.fetch(action))
      expected = initial.dup
      writes.each { |name, _, after| expected[name] = after }
      raise "#{tag} prefix" unless disk(root) == expected
      journal = File.join(root, ".pray/write-state/journal")
      rows = read_prefix(journal, writes)
      cut(root, journal, rows, phase)
      snapshot = disk(root)
      predicted = snapshot.transform_values { |value| trace.id(value) }
      guards = ["true"]
      rows.reverse_each do |name, before, after|
        args = "#{trace.id(before)} #{trace.id(after)} #{predicted.fetch(name)}"
        guards << "(undo-safe #{args})"
        predicted[name] = "(undo #{args})"
      end
      code, output = invoke.call(reader, root, "recover")
      raise "#{tag} reader terminated" unless code
      clean = !File.exist?(journal)
      equalities = disk(root).map do |name, bytes|
        "(= #{trace.id(bytes)} (ite safe #{predicted.fetch(name)} #{trace.id(snapshot.fetch(name))}))"
      end
      trace.expect(tag, "(let ((safe (and #{guards.join(" ")}))) (and (= safe #{code.zero?}) (= safe #{clean}) #{equalities.join(" ")}))")
      if phase == :edit
        File.rename(File.join(root, writes.last.first), File.join(root, "saved"))
        status, = invoke.call(reader, root, "recover")
        raise "#{tag} retry" unless status == 0 && disk(root) == initial && !File.exist?(journal)
        raise "#{tag} saved edit" unless File.binread(File.join(root, "saved")) == "manual edit"
      end
      raise "#{tag} permissions" unless File.stat(path).mode & 0o777 == 0o640
    end
  end
  trace.verify!
end
