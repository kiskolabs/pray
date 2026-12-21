# frozen_string_literal: true

require_relative "property_support"

generators = Polyrun::Property
name = generators.text(alphabet: [*("a".."z")], min: 1, max: 8)
spaces = generators.integer(min: 1, max: 4)
body = generators.text(alphabet: ["a", "b", "\r", "\n", " "], min: 0, max: 24)
hex = generators.text(alphabet: [*("0".."9"), *("a".."f")], min: 8, max: 16)
mask = generators.array(of: generators.boolean, min: 9, max: 9)
noise = generators.text(alphabet: [*("a".."z"), " ", "\n", "#", "\"", "/", "."], min: 0, max: 40)
relative = generators.text(alphabet: [*("a".."z"), "/", "."], min: 1, max: 16)

generators.check(:trivia_preserves_hash, input: generators.tuple(name, spaces),
  examples: [["base", 1], ["skill", 4]]) do |pair, check|
  package, indent_size = pair
  indent = " " * indent_size
  entry = %(pray "sample/#{package}", path: "packages/#{package}")
  parse = lambda do |line|
    Pray.parse_manifest("prayfile \"1\"\ncompose \"A.md\" do\n#{line}\nend\n")
  end
  plain = pray_value(check, :hash) { parse.call(entry) }
  decorated = pray_value(check, :hash) { parse.call("#{indent}#{entry} # ignored") }
  check.assert(:parsed, pray_ok?(plain) && pray_ok?(decorated) && !plain.nil? && !decorated.nil?)
  if pray_ok?(plain) && pray_ok?(decorated) && plain && decorated
    check.assert(:hash, plain.manifest_hash == decorated.manifest_hash)
    check.assert(:digest, decorated.manifest_hash.to_s.match?(/\Asha256:[0-9a-f]{64}\z/))
    check.assert(:name, decorated.packages.first.name == "sample/#{package}")
  end
end

generators.check(:parser_errors_are_pray_errors, input: noise, examples: ["", "prayfile\n"]) do |text, check|
  Pray.parse_manifest(text)
  Pray.parse_package_spec(text)
  check.assert(:accepted, true)
rescue Pray::Error
  check.assert(:rejected, true)
end

generators.check(:managed_span_checksum, input: body,
  examples: ["", "\r\n", "a\rb\n", "ab\n\n"]) do |text, check|
  lines = text.lines(chomp: true)
  normalized = text.gsub("\r\n", "\n").tr("\r", "\n").sub(/\n+\z/, "")
  expected = "sha256:#{Digest::SHA256.hexdigest(normalized)}"
  kept = lines.dup
  kept.pop while kept.last == ""
  payload = kept.map { |line| line.include?("\r") ? line.gsub("\r\n", "\n").tr("\r", "\n") : line }.join("\n")
  body_actual = pray_value(check, :body) { Pray::Hashing.checksum_managed_span_content(text) }
  line_actual = pray_value(check, :lines) { Pray::Hashing.checksum_managed_body_line_refs(lines) }
  check.assert(:body, body_actual == expected) if pray_ok?(body_actual)
  check.assert(:lines, line_actual == "sha256:#{Digest::SHA256.hexdigest(payload)}") if pray_ok?(line_actual)
  unless text.match?(/\r(?!\n)/)
    check.assert(:agree, line_actual == expected) if pray_ok?(line_actual)
  end
end

generators.check(:lockfile_roundtrip, input: hex, examples: ["abcd1234", "ffffffffffffffff"]) do |digest, check|
  lockfile = Pray::Lockfile.new(manifest_hash: "sha256:#{digest}", environment: "ci")
  serialized = pray_value(check, :bytes) { Pray.serialize_lockfile(lockfile) }
  text = (pray_ok?(serialized) && serialized.is_a?(String)) ? serialized : nil
  restored = pray_value(check, :hash) { Pray.parse_lockfile(text) } if text
  parsed = pray_ok?(restored) && !restored.nil?
  check.assert(:serialized, !text.nil? && text.end_with?("\n") && !text.end_with?("\n\n") && text.include?(lockfile.manifest_hash) && text.include?("generated_by") && text.include?("environment"))
  check.assert(:parsed, parsed)
  check.assert(:hash, restored.manifest_hash == lockfile.manifest_hash) if parsed
  check.assert(:environment, restored.environment == "ci") if parsed
  check.assert(:bytes, Pray.serialize_lockfile(restored) == text) if parsed && text
  check.assert(:digest, Pray.lockfile_hash(lockfile) == Pray::Hashing.sha256_prefixed(text)) if text
end

generators.check(:dependency_cycles, input: mask, examples: [Array.new(9, false), [true, false, false, false, true, false, false, false, true]]) do |bits, check|
  edges = Hash.new { |hash, key| hash[key] = [] }
  reach = Array.new(3) { Array.new(3, false) }
  bits.each_with_index do |connected, index|
    next unless connected

    from, to = index.divmod(3)
    edges[from.to_s] << to.to_s
    reach[from][to] = true
  end
  3.times do |via|
    3.times do |from|
      3.times { |to| reach[from][to] ||= reach[from][via] && reach[via][to] }
    end
  end
  cycle = pray_value(check, :present) { Pray::DependencyGraph.find_dependency_cycle(edges) }
  expected = (0..2).any? { |index| reach[index][index] }
  if pray_ok?(cycle)
    check.assert(:present, cycle.nil? != expected)
    check.assert(:closed, cycle.nil? || (cycle.first == cycle.last && cycle.length >= 2))
    check.assert(:edges, cycle.nil? || cycle.each_cons(2).all? { |left, right| edges[left].include?(right) })
  end
end

generators.check(:project_paths, input: relative, examples: ["packages/base", "docs/note.md"]) do |path, check|
  cleaned = path.split("/").reject(&:empty?)
  check.assume(!cleaned.empty? && cleaned.none? { |part| part == "." || part == ".." })
  accepted = pray_value(check, :accepted) { Pray::PathSafety.validate_project_relative_path!(cleaned.join("/")) }
  check.assert(:accepted, accepted == cleaned.join("/")) if pray_ok?(accepted)
end

generators.check(:escaped_project_paths, input: name, examples: ["secret"]) do |segment, check|
  check.assert(:rejected, pray_rejected_path?("../#{segment}"))
end

generators.check(:backslash_escape_paths, input: name, examples: ["secret"]) do |segment, check|
  check.assert(:rejected, pray_rejected_path?("foo\\..\\#{segment}"))
end

generators.check(:dot_project_paths, input: name, examples: ["pkg"]) do |_segment, check|
  check.assert(:rejected, pray_rejected_path?("."))
end

generators.check(:prayer_inputs, input: generators.tuple(name, spaces), examples: [["alpha", 1]]) do |pair, check|
  value, number = pair
  root = File.expand_path("../../../fixtures/render/inputs", __dir__)
  text = File.read("#{root}/Prayfile").sub("winner", value).sub("-7", number.to_s)
  schema = File.read("#{root}/packages/base/base.prayspec").sub('"name" => {}', '"name" => {default: "fallback"}')
  spec = Pray.parse_package_spec(schema)
  manifest = Pray.parse_manifest(Pray::FormatManifest.format_recommended(Pray.parse_manifest(text), {}))
  render = ->(source) { Pray::InputRender.substitute(source, manifest, spec, "note", "out") }
  [value, "prayer", "project", "fallback"].each_with_index do |expected, index|
    check.assert(:precedence, render.call("((pray:name))") == expected)
    [manifest.export_binds, manifest.prayer_binds, manifest.symbols][index]&.delete((index == 2) ? "name" : "sample/base")
  end
  result = render.call("((pray:count)) ((pray:items)) ((pray:level))")
  check.assert(:scalar_and_list, result == "#{number} [1,2] low")
  check.assert(:stable, render.call(result) == result)
  check.assert(:literal, render.call("((literal:pray:name))") == "((pray:name))")
  manifest.symbols["count"] = number.to_s
  %w[legacy declared strict].each do |policy|
    manifest.symbols_policy = policy
    render.call("((pray:count))")
    check.assert(:reject_string_number, false)
  rescue Pray::Error => error
    check.assert(:reject_string_number, error.exit_code == 5)
  end
end
