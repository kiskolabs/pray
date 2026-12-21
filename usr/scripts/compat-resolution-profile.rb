# frozen_string_literal: true

require "open3"
require "time"
require "tmpdir"
require_relative "../../scripts/lib/pressure_bench"
require_relative "compat-resolution-probes"

RUST = "target/release/examples/compat_bench"
TOOLS = {
  "rust" => [RUST],
  "ruby" => ["ruby", "rubygems/pray-cli/benchmarks/compat_bench.rb"],
  "npm" => ["node", "npmjs/pray-cli/scripts/compat-bench.mjs"]
}.freeze
INTERVALS = %w[manifest manifest_hash root discover read parse files scan hash bodies].freeze
CONTROLS = %w[plain corefoundation security startup compat_bench original].freeze

def capture(env, command, stage)
  out, err, status = Open3.capture3(env, *command, "--profile-stage=#{stage}")
  abort err unless status.success?
  out
end

def fields(out, name)
  lines = out.lines.select { |line| line.start_with?("#{name} ") }
  abort "expected one #{name}" unless lines.one?
  PressureBench.parse_fields(lines.first)
end

def check_fixture(out, reference)
  data = fields(out, "resources").merge(fields(out, "fixture"))
  %w[iterations warmup packages input_bytes output_bytes output_sha256].each do |key|
    abort "mismatch in #{key}" unless data.fetch(key) == reference.fetch(key)
  end
  data
end

def intervals(out, data)
  rows = out.lines.grep(/^interval /)
  abort "unexpected intervals" unless rows.map { |line| line.split[1] }.sort == INTERVALS.sort
  INTERVALS.to_h do |name|
    sample = fields(out, "interval #{name}")
    expected = data.fetch("iterations") + data.fetch("warmup")
    expected *= data.fetch("packages") unless name.start_with?("manifest")
    abort "unexpected #{name} calls" unless sample.fetch("calls") == expected && sample.fetch("ns").positive?
    [name, sample]
  end
end

def resolve(env, command, reference, instrumented)
  out = capture(env, command, "resolve")
  data = check_fixture(out, reference)
  abort "unexpected measurement" unless out.lines.grep(/p95_us=/).map(&:split).map(&:first) == ["resolve"]
  sample = data.slice("wall_ms", "cpu_ms").merge("p95_us" => fields(out, "resolve").fetch("p95_us"))
  sample["intervals"] = intervals(out, data) if instrumented
  if instrumented && command.length == 1
    calls = out.lines.grep(/^call /).map { |line| PressureBench.parse_fields(line) }
    abort "missing Rust samples" unless calls.length == data.fetch("iterations")
    calls.each do |call|
      elapsed = INTERVALS.sum { |key| call.fetch(key) }
      abort "overlapping Rust intervals" unless elapsed.positive? && elapsed <= call.fetch("duration")
    end
    sample["calls_ns"] = calls
  end
  sample
end

def startup(env, directory, name, reference)
  original = name == "original"
  executable = original ? RUST : File.join(directory, File.dirname(RUST), name)
  out = capture(env, [executable], "setup")
  result = original ? {} : fields(out, "startup")
  abort "bad startup" unless original || result.fetch("argv") >= result.fetch("entry") && result.fetch("entry").positive?
  if original || name == "compat_bench"
    check_fixture(out, reference)
    result["start"] = fields(out, "peaks").fetch("start")
    abort "changed pre-fixture sample" unless original || result["start"] == result["argv"]
  end
  result
end

def run(directory, gate)
  samples = []
  controls = []
  gate.fetch("samples_per_load").times do |round|
    gate.fetch("loads").rotate(round).each do |load|
      env = {
        "PRAY_BENCH_ITERATIONS" => gate.fetch("benchmark_iterations").to_s,
        "PRAY_BENCH_WARMUP" => gate.fetch("benchmark_warmup").to_s,
        "PRAY_BENCH_PACKAGES" => load.to_s, "PRAY_BENCH_INPUTS" => "0"
      }
      references = gate.fetch("samples").fetch(load.to_s)
      TOOLS.keys.rotate(round).each_with_index do |tool, index|
        reference = references.fetch(tool).first
        PressureBench.verify_workload!(reference, packages: load, iterations: gate.fetch("benchmark_iterations"),
          warmup: gate.fetch("benchmark_warmup"))
        [false, true].rotate(round + index).each do |instrumented|
          command = TOOLS.fetch(tool).dup
          command[-1] = File.join(directory, command.last) if instrumented
          data = resolve(env, command, reference, instrumented)
          samples << data.merge(tool: tool, load: load, round: round + 1, instrumented: instrumented)
        end
      end
      CONTROLS.rotate(round).each do |name|
        data = startup(env, directory, name, references.fetch("rust").first)
        controls << data.merge(name: name, load: load, round: round + 1)
      end
    end
  end
  {samples: samples, startup: controls}
end

abort "usage: ruby usr/scripts/compat-resolution-profile.rb GATE.json" unless ARGV.length == 1
abort "Darwin startup controls required" unless RUBY_PLATFORM.include?("darwin")
gate = JSON.parse(File.read(ARGV.first))
abort "expected legacy workload" unless gate.fetch("fixture") == "legacy" &&
  gate.fetch("loads") == [1, 10, 100] && gate.fetch("implementations").sort == TOOLS.keys.sort &&
  gate.fetch("samples_per_load") >= 3 && gate.fetch("benchmark_iterations") == 50 && gate.fetch("benchmark_warmup") == 5
Dir.mktmpdir("pray-resolution-") do |directory|
  ResolutionProbe.new(directory).prepare
  delayed = {}
  binaries = CONTROLS.to_h do |name|
    binary = name == "original" ? RUST : File.join(directory, File.dirname(RUST), name)
    links, status = Open3.capture2("otool", "-L", binary)
    abort "cannot verify linkage" unless status.success?
    commands, status = Open3.capture2("otool", "-l", binary)
    abort "cannot verify initialization" unless status.success?
    delayed[name] = commands.split(/^Load command /).filter_map do |command|
      File.basename(command[/^\s*name (\S+)/, 1]) if command.include?("delay-init")
    end.sort
    [name, links.lines.drop(1).map { |line| File.basename(line.split.first) }.sort]
  end
  abort "unmatched linkage" unless binaries.fetch("startup") == binaries.fetch("original") &&
    binaries.fetch("compat_bench") == binaries.fetch("original")
  abort "unmatched initialization" unless %w[compat_bench startup].all? { |key| delayed[key] == delayed["original"] }
  abort "delayed control" unless %w[plain corefoundation security].all? { |key| delayed[key].empty? }
  %w[corefoundation security].each do |control|
    added = binaries.fetch(control) - binaries.fetch("plain")
    abort "unmatched framework control" unless added.map(&:downcase) == [control] &&
      (binaries.fetch("plain") - binaries.fetch(control)).empty?
  end
  started = Time.now.utc.iso8601
  data = run(directory, gate)
  puts JSON.generate(data.merge(started_at: started, finished_at: Time.now.utc.iso8601,
    linkage: binaries, delayed: delayed, gate_failures: gate.fetch("gate_failures")))
end
