# frozen_string_literal: true

require "json"

module PressureBench
  STAGES = %w[parse resolve render lock].freeze
  SAMPLE_KEYS = [
    "wall_ms", "cpu_ms", "peak_rss_bytes", "input_bytes", "output_bytes",
    *STAGES.map { |stage| "#{stage}_p95_us" }
  ].freeze
  DEFAULT_IMPLS = %w[rust ruby npm].freeze

  module_function

  def parse_fields(line)
    fields = {}
    line.to_s.scan(/(\w+)=([0-9.]+|sha256:[0-9a-f]+)/) do |key, value|
      fields[key] = if value.start_with?("sha256:")
        value
      elsif value.include?(".")
        Float(value)
      else
        Integer(value)
      end
    end
    fields
  end

  def parse_ship_output(output)
    output.each_line(chomp: true).filter_map do |line|
      match = line.match(/\A(\w+) (?:bytes|count)=(\d+) budget=(\d+) status=(\w+)\z/)
      next unless match

      [match[1], {"value" => Integer(match[2]), "budget" => Integer(match[3]), "status" => match[4]}]
    end.to_h
  end

  def parse_compat_output(text)
    # Ruby /m makes "." match newlines; keep each series on one physical line.
    resources = parse_fields(text[/^resources ([^\n]+)/m, 1])
    fixture = parse_fields(text[/^fixture ([^\n]+)/m, 1])
    raise "missing resources line" if resources.empty?

    stages = STAGES.to_h do |stage|
      fields = parse_fields(text[/^#{stage} ([^\n]+)/, 1])
      ["#{stage}_p95_us", fields.fetch("p95_us")]
    end
    resources.slice("wall_ms", "cpu_ms", "peak_rss_bytes", "iterations", "warmup")
      .merge(fixture.slice("packages", "input_bytes", "output_bytes", "output_sha256"), stages)
  end

  def verify_workload!(sample, packages:, iterations:, warmup:)
    {"packages" => packages, "iterations" => iterations, "warmup" => warmup}.each do |key, expected|
      actual = sample[key]
      raise ArgumentError, "expected #{key}=#{expected}, got #{actual.inspect}" unless actual == expected
    end
  end

  def median(values)
    ordered = values.sort
    middle = ordered.length / 2
    return ordered[middle] if ordered.length.odd?

    (ordered[middle - 1] + ordered[middle]) / 2.0
  end

  def summarize(samples)
    SAMPLE_KEYS.to_h do |key|
      values = samples.map { |sample| sample.fetch(key) }
      [key, {"n" => values.length, "median" => median(values), "raw" => values}]
    end
  end

  def compare(before, after)
    %w[implementations loads samples_per_load benchmark_iterations benchmark_warmup network output_sha256_by_load].each do |field|
      raise ArgumentError, "different #{field}" unless before.fetch(field) == after.fetch(field)
    end
    count = before.fetch("samples_per_load")
    raise ArgumentError, "need at least three samples" if count < 3

    before.fetch("implementations").to_h do |implementation|
      loads = before.fetch("loads").map(&:to_s).to_h do |load|
        before.fetch("output_sha256_by_load").fetch(load)
        differences = SAMPLE_KEYS.to_h do |key|
          samples = [before, after].map do |report|
            values = report.fetch("summaries").fetch(implementation).fetch(load).fetch(key).fetch("raw")
            raise ArgumentError, "incomplete #{implementation} #{load} #{key}" unless values.size == count
            values
          end
          if %w[input_bytes output_bytes].include?(key) && samples.flatten.uniq.size != 1
            raise ArgumentError, "different #{key} for #{implementation} #{load}"
          end
          [key, (median(samples.last) - median(samples.first)).round(6)]
        end
        [load, differences]
      end
      [implementation, loads]
    end
  end

  def propose_ceilings(summaries, headroom:, previous: nil)
    loads = summaries.to_h do |load, summary|
      ceilings = SAMPLE_KEYS.to_h do |key|
        basis = if key == "peak_rss_bytes"
          summary.fetch(key).fetch("median")
        else
          summary.fetch(key).fetch("raw").max
        end
        proposed = (basis * headroom).ceil
        if previous && previous.dig("loads", load.to_s, key)
          prior = previous["loads"][load.to_s][key]
          proposed = [proposed, prior].min
        end
        [key, proposed]
      end
      [load.to_s, (previous&.dig("loads", load.to_s) || {}).merge(ceilings)]
    end
    {"version" => 1, "headroom" => headroom, "loads" => (previous&.dig("loads") || {}).merge(loads)}
  end

  def propose_multi(impl_summaries, headroom:, previous: nil)
    implementations = if previous&.key?("loads")
      {"rust" => previous}
    else
      (previous&.fetch("implementations") || {}).dup
    end
    impl_summaries.each do |impl, summaries|
      implementations[impl] = propose_ceilings(summaries, headroom: headroom, previous: implementations[impl])
    end
    result = {"version" => 2, "headroom" => headroom, "implementations" => implementations}
    result["workload"] = previous.fetch("workload") if previous&.key?("workload")
    result
  end

  def verify_budget_workload!(limits, workload)
    return unless limits&.key?("workload")

    expected = limits.fetch("workload")
    workload.each do |key, actual|
      next if expected.fetch(key) == actual

      raise ArgumentError, "pressure budget requires #{key}=#{expected.fetch(key)}, got #{actual}"
    end
  end

  def write_ceilings(path, proposed, failures)
    return false unless failures.empty?

    File.write(path, JSON.pretty_generate(proposed) + "\n")
    true
  end

  def gate_failures(summaries, ceilings)
    failures = []
    ceilings.fetch("loads").each do |load, limits|
      summary = summaries[load] || summaries[load.to_i] || summaries[load.to_s]
      raise "no samples for load #{load}" unless summary

      limits.each do |key, limit|
        measured = summary.fetch(key).fetch("median")
        next if measured <= limit

        failures << {
          "load" => load,
          "series" => key,
          "measured" => measured,
          "ceiling" => limit
        }
      end
    end
    failures
  end

  def gate_multi(impl_summaries, ceilings)
    failures = []
    impl_ceilings = ceilings["implementations"]
    raise "ceilings missing implementations" unless impl_ceilings

    impl_summaries.each do |impl, summaries|
      limits = impl_ceilings.fetch(impl)
      gate_failures(summaries, limits).each do |failure|
        failures << failure.merge("implementation" => impl)
      end
    end
    failures
  end

  def assert_digest_parity!(impl_samples_by_load)
    impl_samples_by_load.each do |load, by_impl|
      reference = by_impl.values.first.first.fetch("output_sha256")
      by_impl.each do |impl, samples|
        samples.each_with_index do |sample, index|
          digest = sample["output_sha256"]
          next if digest == reference

          raise ArgumentError, "digest mismatch at load=#{load} impl=#{impl} sample=#{index + 1}: #{digest.inspect} != #{reference}"
        end
      end
    end
  end
end
