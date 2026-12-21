# frozen_string_literal: true

require "open3"
require "time"
require_relative "../../scripts/lib/pressure_bench"

# Use the full gate's workload and fixture digests. Isolated timings have no ceilings.
TOOLS = {
  "rust" => ["target/release/examples/compat_bench"],
  "ruby" => ["ruby", "rubygems/pray-cli/benchmarks/compat_bench.rb"],
  "npm" => ["node", "npmjs/pray-cli/scripts/compat-bench.mjs"]
}.freeze
STAGES = ["setup", *PressureBench::STAGES].freeze

def profile(tool, stage, packages, gate)
  env = {
    "PRAY_BENCH_ITERATIONS" => gate.fetch("benchmark_iterations").to_s,
    "PRAY_BENCH_WARMUP" => gate.fetch("benchmark_warmup").to_s,
    "PRAY_BENCH_PACKAGES" => packages.to_s,
    "PRAY_BENCH_INPUTS" => gate.fetch("fixture") == "inputs" ? "1" : "0"
  }
  out, err, status = Open3.capture3(env, *TOOLS.fetch(tool), "--profile-stage=#{stage}")
  abort err unless status.success?
  measured = out.lines.select { |line| line.include?("p95_us=") }
  expected = stage == "setup" ? [] : [stage]
  abort "expected only #{stage} for #{tool}" unless measured.map { |line| line.split.first } == expected
  fields = lambda do |name|
    line = out.lines.find { |row| row.start_with?("#{name} ") }
    PressureBench.parse_fields(line || abort("missing #{name}"))
  end
  sample = fields.call("resources").merge(fields.call("fixture"))
  PressureBench.verify_workload!(sample, packages: packages, iterations: gate.fetch("benchmark_iterations"),
    warmup: gate.fetch("benchmark_warmup"))
  reference = gate.fetch("samples").fetch(packages.to_s).fetch(tool).first
  %w[input_bytes output_bytes output_sha256].each do |key|
    abort "different #{key}" unless sample.fetch(key) == reference.fetch(key)
  end
  values = %w[wall_ms cpu_ms peak_rss_bytes].to_h { |key| [key, sample.fetch(key)] }
  if tool == "rust" && stage == "setup"
    peaks = fields.call("peaks")
    points = %w[start fixture resolved rendered].map { |key| peaks.fetch(key) }
    abort "invalid peak sequence" unless points == points.sort && points.last <= values.fetch("peak_rss_bytes")
    values["rss_checkpoints"] = peaks
  end
  values["p95_us"] = fields.call(stage).fetch("p95_us") unless stage == "setup"
  values
end

abort "usage: ruby usr/scripts/compat-stage-profile.rb GATE.json" unless ARGV.length == 1
gate = JSON.parse(File.read(ARGV.first))
loads = gate.fetch("gate_failures").map { |failure| Integer(failure.fetch("load")) }.uniq
abort "no failing loads to profile" if loads.empty?
count = gate.fetch("samples_per_load")
abort "need at least three samples" if count < 3
tools = gate.fetch("implementations")
started = Time.now.utc.iso8601
samples = []
count.times do |round|
  loads.rotate(round).each do |packages|
    STAGES.rotate(round).each_with_index do |stage, index|
      tools.rotate(round + index).each do |tool|
        data = profile(tool, stage, packages, gate)
        samples << data.merge(tool: tool, stage: stage, packages: packages, round: round + 1)
      end
    end
  end
end
puts JSON.generate(gate.slice("fixture", "benchmark_iterations", "benchmark_warmup", "samples_per_load",
  "network", "gate_failures", "output_sha256_by_load").merge(started_at: started, finished_at: Time.now.utc.iso8601,
    memory: "process_lifetime", samples: samples))
