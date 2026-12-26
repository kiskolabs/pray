# frozen_string_literal: true

require "json"
require "open3"
require "tmpdir"
require_relative "domains"

tools = {
  "rust" => ["cargo", "run", "--quiet", "--locked", "-p", "pray-bench", "--example", "contracts"],
  "ruby" => ["ruby", "#{__dir__}/ruby.rb"],
  "typescript" => ["node", "#{__dir__}/node.mjs"]
}
failures = 0
Dir.mktmpdir("pray-verification") do |root|
  cases = {"ranges" => Domains.ranges, "catalogs" => Domains.catalogs, "packages" => Domains.packages(root)}
  expected_counts = {"ranges" => 8397, "catalogs" => 15_825, "packages" => 864}
  raise "domain changed" unless cases.transform_values(&:size) == expected_counts

  input = JSON.generate(cases.transform_values(&:keys))
  tools.each do |name, argv|
    stdout, stderr, status = Open3.capture3(*argv, stdin_data: input)
    unless status.success?
      warn "#{name} adapter failed (#{status}): #{stderr.lines.last(12).join}"
      failures += 1
      next
    end
    actual = JSON.parse(stdout)
    cases.each do |domain, table|
      results = actual.fetch(domain)
      raise "wrong row count for #{domain}" unless results.size == table.size

      misses = 0
      table.each_with_index do |(vector, expected), i|
        next if results[i] == expected
        warn "#{name} #{domain} #{vector.inspect}: expected #{expected.inspect}, got #{results[i].inspect}" if misses < 3
        misses += 1
      end
      puts "#{name} #{domain} rows=#{table.size} disagreements=#{misses}"
      failures += misses
    end
  end
end
abort "#{failures} verification failures" unless failures.zero?
