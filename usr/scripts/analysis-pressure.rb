# frozen_string_literal: true

require "tmpdir"
require "open3"
require "json"
require "digest"

TOOLS = {
  "rust" => ["target/release/pray"],
  "ruby" => ["ruby", "rubygems/pray-cli/bin/pray"],
  "npm" => ["node", "npmjs/pray-cli/bin/pray.js"]
}.freeze

def resources(stderr)
  user = Float(stderr[/^user\s+([\d.]+)$/, 1])
  system = Float(stderr[/^sys\s+([\d.]+)$/, 1])
  bytes = Integer(stderr[/^\s*(\d+)\s+maximum resident set size$/, 1])
  {cpu_ms: ((user + system) * 1000).round, rss_bytes: bytes}
end

def canonical(value)
  case value
  when Hash then value.sort.to_h.transform_values { |v| canonical(v) }
  when Array then value.map { |v| canonical(v) }
  when Float then value == value.to_i ? value.to_i : value
  else value
  end
end

def fixture(dir, load)
  Dir.mkdir("#{dir}/docs")
  files = Array.new(load) do |index|
    name = "docs/#{index}.md"
    text = Array.new(25) { |line| "Check the change before publishing item#{index} section#{line} now.\n" }.join
    File.write("#{dir}/#{name}", text)
    name
  end
  File.write("#{dir}/sample.prayspec", <<~SPEC)
    Package::Specification.new do |spec|
      spec.name = "sample/analysis"
      spec.version = "1.0.0"
      spec.files = #{JSON.generate(files)}
      spec.exports = {"notes" => { type: "folder", path: "docs" }}
    end
  SPEC
  Dir.glob("#{dir}/**/*").select { |file| File.file?(file) }.sum { |file| File.size(file) }
end

def measure(tool, dir, load)
  args = ["--path", dir, "analyze", "--prayspec", "sample.prayspec", "--json"]
  args << "--frequency" if ARGV == ["--frequency"]
  start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  out, err, status = Open3.capture3({"PRAY_NO_VERSION_CHECK" => "1"}, "/usr/bin/time", "-lp", *TOOLS.fetch(tool), *args)
  elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - start
  abort err unless status.success?
  report = JSON.parse(out)
  if ARGV == ["--frequency"]
    expected = {"words" => 200 * load, "sentences" => 25 * load, "phrases" => 175 * load}
    abort "expected frequency rows" unless report.is_a?(Array)
    actual = Hash.new(0)
    report.each do |row|
      actual[row.fetch("unit")] += row.fetch("locations").size
      abort "lost occurrences" unless row.fetch("locations").size == row.fetch("count")
    end
    abort "incorrect frequencies" unless actual == expected
  else
    abort "incorrect size" unless report.dig("reports", 0, "total", "tokens") == 200 * load
  end
  digest = Digest::SHA256.hexdigest(JSON.generate(canonical(report)))
  resources(err).merge(wall_ms: (elapsed * 1000).round(2), output_bytes: out.bytesize, digest: digest)
end

if ARGV == ["--self-test"]
  sample = resources("real 0.19\nuser 0.07\nsys 0.03\n 12345 maximum resident set size\n")
  abort "invalid probe" unless sample == {cpu_ms: 100, rss_bytes: 12345}
  puts "analysis-pressure self-test ok"
  exit
end

abort "usage: analysis-pressure.rb [--frequency | --self-test]" unless ARGV.empty? || ARGV == ["--frequency"]
abort "analysis-pressure needs macOS /usr/bin/time -lp" unless RUBY_PLATFORM.include?("darwin")
tools = ENV.fetch("PRAY_PRESSURE_IMPLS", "rust,ruby,npm").split(",")
samples = Integer(ENV.fetch("PRAY_PRESSURE_SAMPLES", "3"))
abort "expected positive samples" unless samples.positive?
ENV.fetch("PRAY_PRESSURE_LOADS", "1,10,100").split(",").each do |raw|
  load = Integer(raw)
  abort "expected 1..512 documents" unless (1..512).cover?(load)
  Dir.mktmpdir do |dir|
    bytes = fixture(dir, load)
    digest = nil
    (0..samples).each do |round|
      (round.even? ? tools : tools.reverse).each do |tool|
        data = measure(tool, dir, load)
        digest ||= data[:digest]
        abort "different reports for #{tool} at #{load}" unless data[:digest] == digest
        next if round.zero?

        puts JSON.generate(data.merge(tool: tool, load: load, fixture_bytes: bytes))
      end
    end
  end
end
