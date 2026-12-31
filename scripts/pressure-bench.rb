#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "open3"
require "time"
require_relative "lib/pressure_bench"

ROOT = File.expand_path("..", __dir__)
CEILINGS_PATH = ENV.fetch(
  "PRAY_PRESSURE_CEILINGS",
  File.join(ROOT, "scripts/pressure-ceilings.json")
)
LOADS = ENV.fetch("PRAY_PRESSURE_LOADS", "1,10,100").split(",").map { |part| Integer(part) }
SAMPLES = Integer(ENV.fetch("PRAY_PRESSURE_SAMPLES", "1"))
HEADROOM = Float(ENV.fetch("PRAY_PRESSURE_HEADROOM", "1.15"))
ITERATIONS = Integer(ENV.fetch("PRAY_BENCH_ITERATIONS", "50"))
WARMUP = Integer(ENV.fetch("PRAY_BENCH_WARMUP", "5"))
IMPLS = ENV.fetch("PRAY_PRESSURE_IMPLS", PressureBench::DEFAULT_IMPLS.join(",")).split(",").map(&:strip)

gate = ARGV.include?("--gate")
propose = ARGV.include?("--propose")
write = ARGV.include?("--write")
include_ship = ARGV.include?("--include-ship")
self_test = ARGV.include?("--self-test")
report_only = ARGV.include?("--json")

if self_test
  sample = <<~TEXT
    parse p50_us=9.0 p95_us=9.5 ops_s=1
    resolve p50_us=100000.0 p95_us=100584.04 ops_s=1
    render p50_us=10.0 p95_us=20.0 ops_s=1
    lock p50_us=4000.0 p95_us=4714.04 ops_s=1
    fixture packages=1 input_bytes=1 output_bytes=1 output_sha256=sha256:abc
    resources wall_ms=3.5 cpu_ms=2.25 peak_rss_bytes=4096000 iterations=50 warmup=5
  TEXT
  ship = PressureBench.parse_ship_output(<<~TEXT)
    rust_binary bytes=90 budget=100 status=ok
    Successfully built RubyGem
    npm_cli_entries count=10 budget=12 status=ok
  TEXT
  abort("self-test ship metrics failed") unless ship == {
    "rust_binary" => {"value" => 90, "budget" => 100, "status" => "ok"},
    "npm_cli_entries" => {"value" => 10, "budget" => 12, "status" => "ok"}
  }
  parsed = PressureBench.parse_compat_output(sample)
  expected_stages = {
    "parse_p95_us" => 9.5, "resolve_p95_us" => 100_584.04,
    "render_p95_us" => 20.0, "lock_p95_us" => 4714.04
  }
  abort("self-test stage separation failed") unless parsed.slice(*expected_stages.keys) == expected_stages
  abort("self-test digest failed") unless parsed["output_sha256"] == "sha256:abc"
  PressureBench.verify_workload!(parsed, packages: 1, iterations: 50, warmup: 5)
  begin
    PressureBench.verify_workload!(parsed, packages: 1, iterations: 15, warmup: 5)
  rescue ArgumentError => error
    abort("self-test workload error failed") unless error.message.include?("iterations")
  else
    abort("self-test accepted a sample with different iteration counts")
  end
  begin
    PressureBench.assert_digest_parity!(1 => {"rust" => [parsed, parsed.merge("output_sha256" => "sha256:def")]})
  rescue ArgumentError => error
    abort("self-test parity error failed") unless error.message.include?("digest mismatch")
  else
    abort("self-test accepted a mismatched digest after the first sample")
  end
  summary = PressureBench.summarize([parsed, parsed.merge("wall_ms" => 4.5)])
  abort("self-test median failed") unless summary["wall_ms"]["median"] == 4.0
  proposed = PressureBench.propose_ceilings(
    {"1" => summary},
    headroom: 1.15,
    previous: nil
  )
  abort("self-test propose failed") unless proposed.dig("loads", "1", "wall_ms") == 6
  limits = {"loads" => {"1" => {"wall_ms" => 1}, "10" => {"wall_ms" => 8}}}
  previous = {"version" => 2, "implementations" => {"rust" => limits, "ruby" => limits}}
  workload = {"benchmark_iterations" => 50, "benchmark_warmup" => 5, "fixture" => "legacy"}
  previous["workload"] = workload
  subset = {"ruby" => {"1" => summary}}
  partial = PressureBench.propose_multi(subset, headroom: 1.15, previous: previous)
  abort("self-test lost workload binding") unless partial["workload"] == workload
  PressureBench.verify_budget_workload!(partial, workload)
  {"benchmark_iterations" => 15, "benchmark_warmup" => 0, "fixture" => "inputs"}.each do |key, value|
    begin
      PressureBench.verify_budget_workload!(partial, workload.merge(key => value))
      abort("self-test accepted unlike #{key}")
    rescue ArgumentError => error
      raise unless error.message.include?(key)
    end
  end
  kept = partial.fetch("implementations")
  abort("self-test lost an unmeasured implementation") unless kept["rust"] == limits
  abort("self-test lost an unmeasured load") unless kept.dig("ruby", "loads", "10", "wall_ms") == 8
  abort("self-test relaxed a limit") unless kept.dig("ruby", "loads", "1", "wall_ms") == 1
  require "tmpdir"
  Dir.mktmpdir do |dir|
    path = File.join(dir, "limits.json")
    File.write(path, JSON.generate(previous))
    failures = PressureBench.gate_multi({"ruby" => {"1" => summary, "10" => summary}}, previous)
    PressureBench.write_ceilings(path, partial, failures)
    abort("self-test changed limits on a failed gate") unless JSON.parse(File.read(path)) == previous
    PressureBench.write_ceilings(path, partial, [])
    abort("self-test failed to save limits") unless JSON.parse(File.read(path)) == partial
  end
  report = {
    "implementations" => ["ruby"], "loads" => [1], "benchmark_iterations" => 50,
    "benchmark_warmup" => 5, "samples_per_load" => 3, "network" => "not_in_scope",
    "output_sha256_by_load" => {"1" => parsed.fetch("output_sha256")},
    "summaries" => {"ruby" => {"1" => PressureBench.summarize([parsed] * 3)}}
  }
  faster = PressureBench.summarize([parsed.merge("parse_p95_us" => 8.0)] * 3)
  changed = report.merge("summaries" => {"ruby" => {"1" => faster}})
  delta = PressureBench.compare(report, changed)
  abort("self-test comparison failed") unless delta.dig("ruby", "1", "parse_p95_us") == -1.5
  {"benchmark_iterations" => 15, "output_sha256_by_load" => {"1" => "sha256:def"}}.each do |key, value|
    begin
      PressureBench.compare(report, changed.merge(key => value))
      abort("self-test compared different #{key}")
    rescue ArgumentError => error
      abort("self-test missed #{key}") unless error.message.include?(key)
    end
  end
  puts "pressure-bench self-test ok"
  exit 0
end

abort("gate, propose, and write require at least three samples per load") if (gate || propose || write) && SAMPLES < 3
abort("samples and iterations must be positive, and warmup must not be negative") unless SAMPLES.positive? && ITERATIONS.positive? && WARMUP >= 0
abort("select one or more distinct implementations: #{PressureBench::DEFAULT_IMPLS.join(', ')}") if
  IMPLS.empty? || IMPLS.uniq != IMPLS || (IMPLS - PressureBench::DEFAULT_IMPLS).any?
abort("select one or more distinct positive package counts") if LOADS.empty? || LOADS.uniq != LOADS || !LOADS.all?(&:positive?)

workload = {
  "benchmark_iterations" => ITERATIONS,
  "benchmark_warmup" => WARMUP,
  "fixture" => ENV["PRAY_BENCH_INPUTS"] == "1" ? "inputs" : "legacy"
}
previous = File.file?(CEILINGS_PATH) ? JSON.parse(File.read(CEILINGS_PATH)) : nil
if gate || propose || write
  begin
    PressureBench.verify_budget_workload!(previous, workload)
  rescue ArgumentError => error
    abort(error.message)
  end
end

def compat_command(implementation)
  case implementation
  when "rust"
    output, error, status = Open3.capture3(
      "cargo", "build", "--locked", "--release", "-q", "-p", "pray-bench", "--example", "compat_bench",
      "--message-format=json-render-diagnostics", chdir: ROOT
    )
    warn(error) unless error.empty?
    executable = output.each_line.filter_map do |line|
      message = JSON.parse(line)
      message["executable"] if message.dig("target", "name") == "compat_bench"
    end.last
    abort("building the Rust compatibility probe failed") unless status.success? && executable
    [executable]
  when "ruby"
    ["ruby", "rubygems/pray-cli/benchmarks/compat_bench.rb"]
  when "npm"
    abort("building pray-core failed") unless system("npm", "run", "--silent", "build", "--prefix", "npmjs/pray-core", chdir: ROOT, out: $stderr)
    ["node", "npmjs/pray-cli/scripts/compat-bench.mjs"]
  end
end

def run_compat!(implementation, command, package_count)
  env = {
    "PRAY_BENCH_PACKAGES" => package_count.to_s,
    "PRAY_BENCH_ITERATIONS" => ITERATIONS.to_s,
    "PRAY_BENCH_WARMUP" => WARMUP.to_s
  }
  output, error, status = Open3.capture3(env, *command, chdir: ROOT)
  warn(error) unless error.empty?
  abort("#{implementation} compat_bench failed at packages=#{package_count}") unless status.success?

  sample = PressureBench.parse_compat_output(output)
  PressureBench.verify_workload!(sample, packages: package_count, iterations: ITERATIONS, warmup: WARMUP)
  sample
end

def run_size_check!
  output, error, status = Open3.capture3("ruby", "scripts/check-package-sizes.rb", chdir: ROOT)
  warn(error) unless error.empty?
  abort("size-check failed") unless status.success?

  metrics = PressureBench.parse_ship_output(output)
  abort("size-check returned no metrics") if metrics.empty?

  metrics
end

commands = IMPLS.to_h { |implementation| [implementation, compat_command(implementation)] }
samples_by_load = LOADS.to_h { |load| [load, IMPLS.to_h { |implementation| [implementation, []] }] }
started_at = Time.now.utc.iso8601
SAMPLES.times do |round|
  LOADS.each_with_index do |load, load_index|
    IMPLS.rotate(round + load_index).each do |implementation|
      samples_by_load[load][implementation] << run_compat!(implementation, commands.fetch(implementation), load)
    end
  end
end
PressureBench.assert_digest_parity!(samples_by_load)

progress = report_only ? $stderr : $stdout
impl_summaries = IMPLS.to_h do |implementation|
  summaries = samples_by_load.to_h do |load, by_impl|
    median = PressureBench.summarize(by_impl.fetch(implementation))
    progress.puts(
      "impl=#{implementation} load=#{load} wall_ms=#{median['wall_ms']['median']} " \
      "cpu_ms=#{median['cpu_ms']['median']} " \
      "peak_rss_bytes=#{median['peak_rss_bytes']['median']} " \
      "resolve_p95_us=#{median['resolve_p95_us']['median']} " \
      "network=not_in_scope n=#{SAMPLES}"
    )
    [load, median]
  end
  [implementation, summaries]
end

ship = include_ship ? run_size_check! : nil
proposed = propose ? PressureBench.propose_multi(impl_summaries, headroom: HEADROOM, previous: previous) : nil

proposed["workload"] = workload if proposed && !previous

failures = []
if gate
  abort("--gate requires #{CEILINGS_PATH}") unless previous
  if previous["implementations"]
    failures = PressureBench.gate_multi(impl_summaries, previous)
  elsif IMPLS == ["rust"] && previous["loads"]
    failures = PressureBench.gate_failures(impl_summaries.fetch("rust"), previous)
  else
    abort("--gate requires version-2 ceilings with implementations for #{IMPLS.join(",")}")
  end
  failures.each do |failure|
    warn(
      "over ceiling impl=#{failure['implementation'] || 'rust'} " \
      "load=#{failure['load']} series=#{failure['series']} " \
      "measured=#{failure['measured']} ceiling=#{failure['ceiling']}"
    )
  end
end

if write
  abort("--write requires --propose") unless proposed
  progress.puts "wrote #{CEILINGS_PATH}" if PressureBench.write_ceilings(CEILINGS_PATH, proposed, failures)
end

report = {
  **workload,
  "samples" => samples_by_load,
  "started_at" => started_at,
  "finished_at" => Time.now.utc.iso8601,
  "implementations" => IMPLS,
  "loads" => LOADS,
  "samples_per_load" => SAMPLES,
  "output_sha256_by_load" => samples_by_load.transform_values { |by_impl| by_impl.values.first.first.fetch("output_sha256") },
  "headroom" => HEADROOM,
  "network" => "not_in_scope",
  "summaries" => impl_summaries.transform_values { |summaries| summaries.transform_keys(&:to_s) },
  "ship" => ship,
  "proposed_ceilings" => proposed,
  "gate_failures" => failures
}
puts JSON.pretty_generate(report)
exit(failures.empty? ? 0 : 1)
