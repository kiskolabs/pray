# frozen_string_literal: true

require "digest"
require_relative "clients"

# RFC 0040 §50, including the alias and both two-word commands.
COMMANDS = %w[init add install update plan apply render format fmt verify drift analyze package publish yank
  confess serve vendor clean remove unlock tree list outdated explain manifest search login token trust sync
  upgrade completion version] + ["prayer init", "repo init"]

def check_help(tool)
  Dir.mktmpdir do |root|
    failures = COMMANDS.reject do |cmd|
      code, out = invoke(tool, root, "help", *cmd.split, with_path: false)
      code.zero? && out.match?(/^(?:Usage: | +)pray #{Regexp.escape(cmd)}(?:\s|$)/) && !out.include?("unknown command")
    end
    code, _, error = invoke(tool, root, "no-such-command", with_path: false)
    failures << "unknown" unless code == 2 && error.include?("--help")
    code, out = invoke(tool, root, "help", "publish")
    failures << "--path help publish" unless code.zero? && out.include?("Usage: pray publish")
    code, out = invoke(tool, root, "publish", "--help")
    failures << "--path publish --help" unless code.zero? && out.include?("Usage: pray publish")
    if tool != "rust"
      (tool == "ruby" ? %w[token completion upgrade] : %w[token completion]).each do |verb|
        code, _, error = invoke(tool, root, verb)
        failures << verb unless code == 8 && error.include?("Rust CLI")
      end
    end
    puts "#{tool} help=#{COMMANDS.length} plus unknown and --path, review=#{failures.inspect}"
    failures.length
  end
end

def tree_hash(files)
  digest = Digest::SHA256.new
  files.sort_by { |name, _| name.b }.each do |name, bytes|
    digest << "file\0regular\0#{name}\0sha256:#{Digest::SHA256.hexdigest(bytes)}\n"
  end
  "sha256:#{digest.hexdigest}"
end

def exercise(tool, count, files_count, selector, compose)
  Dir.mktmpdir do |root|
    exports = count.times.map { |i| ["f#{i}", "fragment"] } + files_count.times.map { |i| ["d#{i}", "file"] }
    fragments = exports.take(count)
    data = {"\u{10000}.txt" => "A\r\n", "\uE000.txt" => "B\n"}
    rows = exports.map do |key, type|
      data["#{key}.md"] = "Payload #{key}\n"
      %("#{key}" => { type: "#{type}", path: "#{key}.md" })
    end
    Dir.mkdir("#{root}/base")
    data.each { |name, bytes| File.binwrite("#{root}/base/#{name}", bytes) }
    File.write("#{root}/base/base.prayspec", <<~SPEC)
      Package::Specification.new do |spec|
        spec.name = "sample/base"
        spec.version = "1.0.0"
        spec.files = #{data.keys.to_s}
        spec.exports = { #{rows.join(", ")} }
      end
    SPEC
    decl = 'pray "sample/base", path: "base"'
    decl += %(, export: "#{selector}") if selector
    line = compose ? "compose \"A.md\" do\n  #{decl}\nend" : "#{decl}, file: \"A.md\""
    File.write("#{root}/Prayfile", "prayfile \"1\"\n#{line}\n")
    candidates = if selector
      exports.select { |key, kind| key == selector && (compose || kind == "file") }
    elsif compose && fragments.any?
      fragments
    else
      exports.drop(count)
    end
    code, _, err = invoke(tool, root, "install", "--offline")
    target = "#{root}/A.md"
    lock = "#{root}/Prayfile.lock"
    if candidates.length != 1
      return "unexpected output" if code.zero? || File.exist?(target) || File.exist?(lock)
      return
    end
    return "exit #{code}: #{err.lines.last}" unless code.zero?

    selected = candidates.first.first
    bytes = File.binread(target)
    body = data.fetch("#{selected}.md")
    unless compose ? bytes.lines == [bytes.lines.first, body, bytes.lines.first] && bytes.start_with?("<!-- pray:") : bytes == body
      return "body differs"
    end
    return "tree differs" unless File.read(lock)[/^tree_hash = "(.*?)"/, 1] == tree_hash(data)

    nil
  end
end

failures = 0
TOOLS.each_key do |tool|
  failures += check_help(tool)
  cases = [0, 1, 2].repeated_permutation(2).reject { |a, b| a + b == 0 }
  vectors = cases.product([nil, "f0", "d0"], [true, false])
  errors = []
  vectors.each do |(a, b), selector, compose|
    message = exercise(tool, a, b, selector, compose)
    errors << [a, b, selector, compose, message] if message
  end
  puts "#{tool} exports=#{vectors.size} disagreements=#{errors.length}"
  errors.first(4).each { |e| warn e.inspect }
  failures += errors.size
end
abort "#{failures} surface disagreements" unless failures.zero?
