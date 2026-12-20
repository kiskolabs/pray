# frozen_string_literal: true

require "digest"
require "json"
require_relative "../lib/pray"
require_relative "../../../usr/scripts/registry-branches"

WARMUP = Integer(ENV.fetch("PRAY_BENCH_WARMUP", "5"))
ITERATIONS = Integer(ENV.fetch("PRAY_BENCH_ITERATIONS", "50"))
raise ArgumentError, "invalid sample count" if WARMUP.negative? || !ITERATIONS.positive?

CATALOG = RegistryBranches::CATALOG.to_h do |name, releases|
  versions = releases.keys.map { |version| Pray::RegistryPackageVersion.new(version: version) }
  [name, Pray::RegistryPackageMetadata.new(name: name, versions: versions)]
end

def resolve_groups(roots, expected)
  calls = 0
  packages = Pray::ResolveDeps.resolve_required(roots, {}) do |entry|
    calls += 1
    raise "lookup budget exceeded" if calls > 14 * roots.size / 3

    name, suffix = entry.name[0], entry.name[1..]
    metadata = CATALOG.fetch(name)
    version = Pray::Registry.select_package_version(metadata, entry.constraint, nil).version
    edges = RegistryBranches::CATALOG.fetch(name).fetch(version).map do |child, pin|
      Pray::PackageDependency.new(child + suffix, pin, false)
    end
    spec = Pray::PackageSpec.new(name: entry.name, version: version, dependencies: edges)
    Pray::ResolvedPackage.new(declaration: entry, spec: spec, registry_latest_version: metadata.versions.last.version)
  end
  actual = packages.to_h { |package| [package.spec.name, package.spec.version] }
  raise "wrong solution" unless packages.size == expected.size && actual == expected
  raise "reordered roots" unless packages.first(roots.size).map(&:declaration) == roots

  calls
end

[1, 10, 20].each do |groups|
  expected = {}
  roots = groups.times.flat_map do |index|
    {"a" => "1.1.0", "b" => "1.0.0", "c" => "2.0.0", "d" => "1.0.0", "e" => "1.0.0"}.each do |name, version|
      expected["#{name}#{index}"] = version
    end
    %w[a b e].map do |name|
      Pray::ManifestPackage.new(name: "#{name}#{index}", source: "dist", constraint: (name == "e") ? "1.0.0" : "*")
    end
  end
  WARMUP.times { resolve_groups(roots, expected) }
  calls = nil
  start = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
  samples = Array.new(ITERATIONS) do
    before = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    calls = resolve_groups(roots, expected)
    (Process.clock_gettime(Process::CLOCK_MONOTONIC) - before) * 1000
  end.sort
  cpu = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - start
  puts JSON.generate(groups: groups, calls: calls, warmup: WARMUP, iterations: ITERATIONS,
    cpu_ms_per_solve: cpu * 1000 / ITERATIONS, p95_ms: samples[(ITERATIONS * 0.95).ceil - 1],
    output_sha256: Digest::SHA256.hexdigest(JSON.generate(expected)))
end
