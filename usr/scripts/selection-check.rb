# frozen_string_literal: true

ENV["BUNDLE_GEMFILE"] = File.expand_path("../../rubygems/pray-cli/Gemfile", __dir__)
require "bundler/setup"
require "open3"
require "perfect_toml"
require "tmpdir"
require_relative "selection-model"
require_relative "selection-transitions"

TOOLS = {rust: ["target/debug/pray"], ruby: %w[ruby rubygems/pray-cli/bin/pray],
         npm: %w[node npmjs/pray-cli/bin/pray.js]}.freeze

def check_selection(model, command)
  expected = model.selection
  Dir.mktmpdir do |root|
    model.write(root)
    env = {"PRAY_CACHE" => File.join(root, "cache"), "PRAY_NO_VERSION_CHECK" => "1"}
    diagnostic, status = Open3.capture2e(env, *command, "--path", root, "install", "--offline")
    lock = File.join(root, "Prayfile.lock")
    destination = File.join(root, "A.md")
    code = expected ? 0 : 3
    raise "expected #{code}, got #{status.exitstatus} #{diagnostic.strip}" unless status.exitstatus == code
    unless expected
      raise "refusal wrote project files" if File.exist?(lock) || File.exist?(destination)
      next
    end
    data = PerfectTOML.load_file(lock)
    actual = data.fetch("package").map { |entry| entry.values_at("name", "version") }.sort
    raise "expected #{expected.inspect}, got #{actual.inspect}" unless expected == actual
    spans = data.fetch("managed_span").sort_by { |span| span.fetch("open_line") }
    owners = spans.map { |span| span.fetch("package") }
    raise "wrong rendered owners #{owners.inspect}" unless owners == model.roots.map { |key| "sample/#{key}" }
    lines = File.readlines(destination, chomp: true)
    spans.zip(model.roots).each do |span, key|
      body = lines[span.fetch("open_line")...span.fetch("close_line") - 1]
      raise "wrong managed text for #{key}" unless body.join.strip == "Text #{key}"
    end
  end
end

cases = SelectionModel.cases
transitions_only = ARGV.delete("--transitions")
tools = ARGV.empty? ? TOOLS.keys : ARGV.map(&:to_sym)
failures = 0
tools.each do |tool|
  break if transitions_only
  command = TOOLS.fetch(tool)
  cases.each do |model|
    check_selection(model, command)
  rescue RuntimeError => error
    warn "#{tool} #{model.name} #{error.message}"
    failures += 1
  end
end
transitions = cases.select { |model| ["chain", "diamond", "shared-10", "ba-required-~> 1.0"].include?(model.name) }
transitions.each do |model|
  check_transitions(model, TOOLS.slice(*tools))
rescue RuntimeError => error
  warn "#{model.name} #{error.message}"
  failures += 1
end
puts "#{transitions_only ? 0 : cases.size * tools.size} selections, #{transitions.size} transition groups, #{failures} failures"
exit 1 unless failures.zero?
